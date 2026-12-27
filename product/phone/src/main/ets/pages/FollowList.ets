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

import router from '@ohos.router';
import { ApiManager, ApiResponse, NavHelper, OhPageTitle,
  RelationListResponse, RelationUser, SpatialLayout, theme } from '@ohos/common';

/** 页面加载状态 */
enum LoadState {
  Loading,
  Error,
  Content
}

/** 粉丝/关注列表页路由参数（router.getParams 单次转型后按类型访问） */
interface FollowListRouteParams {
  mid?: number
  type?: string
}

/**
 * 粉丝/关注列表页：头像/昵称/签名行列表（pn 分页），
 * 点击行进对方用户空间；未登录/请求失败展示错误态可重试。
 * 路由参数 { mid: number, type: string }，type：'fans'=粉丝列表 | 'follows'=关注列表。
 */
@Entry
@Component
struct FollowList {
  private routeParams: FollowListRouteParams = router.getParams() as FollowListRouteParams;
  private mid: number = this.routeParams.mid ?? 0;
  private type: string = this.routeParams.type ?? '';
  private pn: number = 1;
  private scroller: Scroller = new Scroller();
  @State state: LoadState = LoadState.Loading;
  @State items: RelationUser[] = [];
  @State hasMore: boolean = true;
  /** 上拉加载更多锁（防止滚动抖动重复请求） */
  private loadingMoreLock: boolean = false;

  aboutToAppear() {
    if (this.mid == null || this.mid <= 0
      || (this.type !== 'fans' && this.type !== 'follows')) {
      this.state = LoadState.Error;
      return;
    }
    this.loadFirst();
  }

  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
      if (this.state == LoadState.Loading) {
        Column() {
          LoadingProgress()
            .width(36)
            .height(36)
          Text("加载中...")
            .fontSize(14)
            .fontColor(theme.textSecondary)
            .margin({ top: 12 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.state == LoadState.Error) {
        // 未登录/请求失败：错误态可重试，不白屏
        Column() {
          Text("加载失败或需要登录").fontSize(16)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
          Button("重试").width(240).margin({ top: 16 }).onClick(() => {
            this.loadFirst();
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.items.length == 0) {
        // 空态（无粉丝/关注）
        Column() {
          Text(this.emptyText()).fontSize(14).fontColor(theme.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8, scroller: this.scroller }) {
          ForEach(this.items, (item: RelationUser) => {
            ListItem() {
              this.UserRow(item)
            }
          }, (item: RelationUser) => item.mid.toString())
          if (!this.hasMore) {
            ListItem() {
              Text("没有更多了")
                .fontSize(12)
                .fontColor(theme.textTertiary)
                .margin({ top: 4, bottom: 4 })
            }
          }
        }
        .width('100%')
        .height('100%')
        .padding({ top: 8, bottom: 8, left: 12, right: 12 })
        .edgeEffect(EdgeEffect.None)
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          this.loadMore();
        })
      }
    }.width('100%').height('100%').backgroundColor(theme.pageBg)
    }
    .mode(NavigationMode.Stack)
    .hideNavBar(false)
    .hideToolBar(true)
    .hideBackButton(true)
    .title({ builder: this.NavTitleBar, height: SpatialLayout.TITLE_BAR_HEIGHT }, { barStyle: BarStyle.STANDARD })
    .expandSafeArea([], [])
    .ignoreLayoutSafeArea(
      SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? [LayoutSafeAreaType.SYSTEM] : [],
      SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? [LayoutSafeAreaEdge.TOP] : [])
    .background(SpatialLayout.titleFallback(false))
    .width('100%')
    .height('100%')
  }

  @Builder
  NavTitleBar() {
    OhPageTitle({ title: this.navTitle(), isBack: true })
  }

  /**
   * 用户行：头像 40 圆形 + 昵称/签名 + Blank；点击进对方空间
   */
  @Builder
  private UserRow(item: RelationUser) {
    Row() {
      Image(item.face ?? '')
        .width(40)
        .height(40)
        .borderRadius(20)
        .objectFit(ImageFit.Cover)
        .alt($r('app.media.ic_comment_avatar_default'))
      Column() {
        Text(item.uname ?? '')
          .fontSize(14)
          .fontColor(theme.textPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.sign ?? '')
          .fontSize(11)
          .fontColor(theme.textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 2 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 12 })
      Blank()
    }
    .width('100%')
    .padding(10)
    .borderRadius(8)
    .backgroundColor(theme.surface)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      NavHelper.goUserSpace(item.mid);
    })
  }

  /**
   * 首屏加载（第一页）
   */
  private loadFirst(): void {
    this.state = LoadState.Loading;
    this.pn = 1;
    this.hasMore = true;
    ApiManager.getInstance().requestFollowList(this.mid, this.type, 1)
      .then((response: ApiResponse<RelationListResponse>) => {
        if (this.isBizFailed(response)) {
          this.state = LoadState.Error;
          return;
        }
        let data = response.result.data;
        let list: RelationUser[] = data.list == null ? [] : data.list;
        this.items = list;
        this.hasMore = this.items.length > 0 && this.items.length < (data.total ?? 0);
        this.state = LoadState.Content;
      }).catch(() => {
        this.state = LoadState.Error;
      });
  }

  /**
   * 上拉加载更多：pn 分页追加；翻尽后展示"没有更多了"且不再请求
   */
  private async loadMore(): Promise<void> {
    if (this.loadingMoreLock || !this.hasMore || this.state != LoadState.Content) {
      return;
    }
    this.loadingMoreLock = true;
    try {
      let nextPn: number = this.pn + 1;
      let response: ApiResponse<RelationListResponse> =
        await ApiManager.getInstance().requestFollowList(this.mid, this.type, nextPn);
      if (!this.isBizFailed(response)) {
        let data = response.result.data;
        let list: RelationUser[] = data.list == null ? [] : data.list;
        if (list.length > 0) {
          this.pn = nextPn;
          this.items = this.mergeItems(list);
        }
        this.hasMore = this.items.length > 0 && this.items.length < (data.total ?? 0);
      }
    } catch (err) {
      // 网络异常时静默，下次触底重试
    } finally {
      this.loadingMoreLock = false;
    }
  }

  /**
   * 网络失败或业务失败（未登录 -101/风控 -352 等）
   */
  private isBizFailed(response: ApiResponse<RelationListResponse>): boolean {
    if (response.code == -1) {
      return true;
    }
    return response.result == null || response.result.code != 0 || response.result.data == null;
  }

  /**
   * 追加条目（返回新数组以驱动 ForEach 刷新）
   */
  private mergeItems(list: RelationUser[]): RelationUser[] {
    let merged: RelationUser[] = [];
    for (let i = 0; i < this.items.length; i++) {
      merged.push(this.items[i]);
    }
    for (let i = 0; i < list.length; i++) {
      merged.push(list[i]);
    }
    return merged;
  }

  private navTitle(): string {
    return this.type === 'fans' ? '粉丝列表' : '关注列表';
  }

  private emptyText(): string {
    return this.type === 'fans' ? '暂无粉丝' : '暂无关注';
  }
}
