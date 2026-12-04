/**
 * Copyright (c) 2023 Wathinst <wxz@xkzhineng.com>
 * OhBili is licensed under Mulan PSL v2.
 * You can use this software according to the terms and conditions of the Mulan PSL v2.
 * You may obtain a copy of Mulan PSL v2 at:
 * http://license.coscl.org.cn/MulanPSL2
 * THIS SOFTWARE IS PROVIDED ON AN "AS IS" BASIS, WITHOUT WARRANTIES OF ANY KIND,
 * EITHER EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO NON-INFRINGEMENT,
 * MERCHANTABILITY OR FIT FOR A PARTICULAR PURPOSE.
 * See the Mulan PSL v2 for more details.
 */

import { BLog } from '../utils/BLog';
import { ApiManager } from '../network/ApiManager';
import { FavMedia, FavPageData } from '../model/response/FavResourceResponse';
import { FavSort, favSortOrderValue } from './PlaylistTypes';

/**
 * 收藏夹排序感知分页器（FavDetail 列表显示与播放会话共用）：
 * NEWEST_FAV/MOST_VIEW/NEWEST_PUB 正向 pn=1..N（hasMore 用服务端 has_more）；
 * OLDEST_FAV 先经 pn=1 响应 info.media_count 算 lastPn=ceil(total/ps)，
 * 页序 lastPn→1，每页 medias 反转后返回，耗尽条件为已取 pn=1。
 */
export class FavPager {
  private mediaId: number = 0;
  private sort: FavSort = FavSort.NEWEST_FAV;
  private ps: number = 20;
  /** 已加载到的服务端页码（正向递增 / OLDEST_FAV 反向递减） */
  private loadedPn: number = 0;
  /** 是否还有下一页（方向由 sort 语义决定） */
  private hasMorePages: boolean = false;
  /** 收藏夹总数（info.media_count） */
  private favTotalCount: number = 0;

  /** ps 为每页条数（FavDetail 列表与播放会话共用 20） */
  constructor(mediaId: number, sort: FavSort, ps: number) {
    this.mediaId = mediaId;
    this.sort = sort;
    this.ps = ps > 0 ? ps : 20;
  }

  /** 首页：OLDEST_FAV 先经第一页响应 info.media_count 定位末页；请求失败返回 null */
  async firstPage(): Promise<FavPageData | null> {
    if (this.sort === FavSort.OLDEST_FAV) {
      return this.firstPageOldest();
    }
    let page: FavPageData | null = await this.fetchPage(1);
    if (page == null) {
      return null;
    }
    this.loadedPn = 1;
    this.hasMorePages = page.hasMore;
    this.favTotalCount = page.totalCount;
    return page;
  }

  /** 下一页（OLDEST_FAV 反向 pn 递减）；无更多页或请求失败返回 null */
  async nextPage(): Promise<FavPageData | null> {
    if (this.sort === FavSort.OLDEST_FAV) {
      if (!this.hasMorePages || this.loadedPn <= 1) {
        return null;
      }
      let prevPn: number = this.loadedPn - 1;
      let page: FavPageData | null = await this.fetchPage(prevPn);
      if (page == null) {
        return null;
      }
      page.medias = FavPager.reverseMedias(page.medias);
      this.loadedPn = prevPn;
      // 耗尽条件：已取 pn=1
      this.hasMorePages = prevPn > 1;
      return page;
    }
    if (!this.hasMorePages) {
      return null;
    }
    let nextPn: number = this.loadedPn + 1;
    let page: FavPageData | null = await this.fetchPage(nextPn);
    if (page == null) {
      return null;
    }
    this.loadedPn = nextPn;
    this.hasMorePages = page.hasMore;
    this.favTotalCount = page.totalCount;
    return page;
  }

  /** FavDetail 单条点击接管会话时续传已加载状态（方向由 sort 决定） */
  seed(loadedPn: number, hasMore: boolean, totalCount: number): void {
    this.loadedPn = loadedPn;
    this.hasMorePages = hasMore;
    this.favTotalCount = totalCount;
  }

  /** 供会话接管读取：已加载到的页码 */
  lastLoadedPn(): number {
    return this.loadedPn;
  }

  /** 供会话接管读取：是否还有更多页 */
  morePages(): boolean {
    return this.hasMorePages;
  }

  /** 供会话接管读取：总数 */
  totalCount(): number {
    return this.favTotalCount;
  }

  /** OLDEST_FAV 首页：pn=1 探测 info.media_count → lastPn=ceil(total/ps)，页序 lastPn→1 */
  private async firstPageOldest(): Promise<FavPageData | null> {
    let probe: FavPageData | null = await this.fetchPage(1);
    if (probe == null) {
      return null;
    }
    this.favTotalCount = probe.totalCount;
    let total: number = probe.totalCount;
    // 空收藏夹（media_count=0）：与正向 pn=1 空结果一致，返回空页
    if (total <= 0) {
      this.loadedPn = 1;
      this.hasMorePages = false;
      return new FavPageData();
    }
    let lastPn: number = Math.ceil(total / this.ps);
    // 仅一页（lastPn=1）：探测响应即末页内容，反转后直接返回，免二次请求
    if (lastPn <= 1) {
      probe.medias = FavPager.reverseMedias(probe.medias);
      this.loadedPn = 1;
      this.hasMorePages = false;
      return probe;
    }
    let page: FavPageData | null = await this.fetchPage(lastPn);
    if (page == null) {
      return null;
    }
    page.medias = FavPager.reverseMedias(page.medias);
    this.loadedPn = lastPn;
    this.hasMorePages = true;
    return page;
  }

  /** 请求指定页（order 由 sort 映射；OLDEST_FAV 同用 mtime，由页序倒翻实现"最早优先"） */
  private async fetchPage(pn: number): Promise<FavPageData | null> {
    BLog.d('FavPager fetchPage mediaId=' + this.mediaId + ', sort=' + this.sort
      + ', pn=' + pn + ', ps=' + this.ps);
    return ApiManager.getInstance().fetchFavPage(this.mediaId,
      favSortOrderValue(this.sort), pn, this.ps);
  }

  /** 反转拷贝（不原地修改入参数组） */
  private static reverseMedias(medias: FavMedia[]): FavMedia[] {
    let reversed: FavMedia[] = [];
    for (let i: number = medias.length - 1; i >= 0; i--) {
      reversed.push(medias[i]);
    }
    return reversed;
  }
}
