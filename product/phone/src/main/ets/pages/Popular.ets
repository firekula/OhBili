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

import { ApiManager } from '@ohos/common';
import { PopularItem } from '@ohos/common';
import { HomePullToRefresh } from '@ohos/common';
import { HomeQuickActionBridge } from '@ohos/common';
import { DataSourceManager } from '@ohos/common';
import { PopularItemView } from '@ohos/common';
import { SpatialLayout } from '@ohos/common';
import { theme } from '@ohos/common';

/**
 * customList 构建器内 this 不是本组件（同 Moments.ets 先例），
 * 滚动接近底部时的静默预加载经模块级持有者回调到组件方法。
 */
interface PopularPrefetchTarget {
  onNearEnd: (end: number) => void;
}

let popularPrefetchTarget: PopularPrefetchTarget | null = null;

@Component
export struct PopularView {
  private scroller: Scroller = new Scroller();
  @State data: any[] = [];
  @State pn: number = 1;
  /** 预加载互斥：旧请求未返回时不再叠加请求 */
  private isLoadingMore: boolean = false;
  /** 最近一次可见的末尾下标（预加载完成后判断是否仍需补页） */
  private lastVisibleEnd: number = -1;
  /** 接口已无新数据（空页/失败），本次数据会话内不再自动预加载 */
  private noMore: boolean = false;

  aboutToAppear(): void {
    // 登记首页右下角快捷操作：返回顶部 / 首屏刷新（点击时经桥取用）
    HomeQuickActionBridge.get().registerPopular(this.scroller, () => {
      this.refreshFirstPage(() => {
      });
    });
    // customList 构建器内不可用 this，预加载回调改经模块级持有者转交
    popularPrefetchTarget = {
      onNearEnd: (end: number) => {
        this.requestMoreIfNeeded(end);
      }
    };
  }

  build() {
    Column() {
      HomePullToRefresh({
        // 必传项，列表组件所绑定的数据
        data: $data,
        // 必传项，需绑定传入主体布局内的列表或宫格组件
        scroller: this.scroller,
        // 必传项，自定义主体布局，内部有列表或宫格组件
        customList: this.getListView,
        // 关闭库内置上拉加载：改由列表滚动接近底部时静默预加载
        enableBuiltInLoadMore: false,
        // 可选项，下拉刷新回调
        onRefresh: () => {
          return new Promise<string>((resolve, reject) => {
            this.refreshFirstPage(() => {
              resolve('');
            });
          });
        },
        customLoad: null,
        customRefresh: null,
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(theme.surface)
  }

  /** 首屏刷新：热门回到第 1 页，完成后回顶 */
  private refreshFirstPage(done: () => void): void {
    this.pn = 1;
    this.noMore = false;
    ApiManager.getInstance().requestPopular(this.pn).then((resp: boolean) => {
      this.scrollToTopAfterRefresh();
      done();
    }).catch(() => {
      done();
    });
  }

  /** 刷新后列表回到顶部（与手势刷新位置一致） */
  private scrollToTopAfterRefresh(): void {
    setTimeout(() => {
      try {
        this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
      } catch (err) {
        try {
          this.scroller.scrollEdge(Edge.Top);
        } catch (inner) {
        }
      }
    }, 50);
  }

  /**
   * 接近列表尾部（不足 8 条）时静默预加载下一页，正常滚动不会看到加载占位。
   * 空页或请求失败视为已到底，本次数据会话内不再自动补页；刷新后重置。
   */
  private requestMoreIfNeeded(end: number): void {
    this.lastVisibleEnd = end;
    if (this.isLoadingMore || this.noMore) {
      return;
    }
    const total: number = DataSourceManager.getPopularSource().totalCount();
    if (total <= 0 || end < total - 8) {
      return;
    }
    this.isLoadingMore = true;
    this.pn++;
    ApiManager.getInstance().requestPopular(this.pn).then((ok: boolean) => {
      this.isLoadingMore = false;
      const newTotal: number = DataSourceManager.getPopularSource().totalCount();
      if (!ok || newTotal <= total) {
        this.noMore = true;
        return;
      }
      if (this.lastVisibleEnd >= newTotal - 8) {
        setTimeout(() => {
          this.requestMoreIfNeeded(this.lastVisibleEnd);
        }, 50);
      }
    }).catch(() => {
      this.isLoadingMore = false;
      this.noMore = true;
    });
  }

  @Builder
  private getListView(_, onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {
    List({ scroller: this.scroller }) {
      LazyForEach(DataSourceManager.getPopularSource(), (item: PopularItem, index: number) => {
        ListItem() {
          PopularItemView({ item: item })
        }
      }, item => item.bvid)
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 16 })
    .divider({ strokeWidth: 1, color: theme.divider })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    .contentEndOffset(SpatialLayout.TAB_BAR_INSET)
    .onScrollIndex((start, end) => {
      onListStatus(start == 0,
        end == DataSourceManager.getPopularSource().totalCount() - 1)
      popularPrefetchTarget?.onNearEnd(end);
    })
  }
}
