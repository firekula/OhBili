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

import { theme } from '../../theme/ThemeManager';

/**
 * 首页推荐/热门快捷操作桥：Tab 内容页启动时登记各自的滚动控制器与首屏刷新回调，
 * 首页右下角快捷按钮在点击时按当前下标取用（避免把 Scroller/回调穿过多层 props）。
 * 单例仅主线程访问。
 */
export class HomeQuickActionBridge {
  private static instance: HomeQuickActionBridge | null = null;
  private recommendScroller: Scroller | null = null;
  private popularScroller: Scroller | null = null;
  private recommendRefresh: (() => void) | null = null;
  private popularRefresh: (() => void) | null = null;

  static get(): HomeQuickActionBridge {
    if (HomeQuickActionBridge.instance == null) {
      HomeQuickActionBridge.instance = new HomeQuickActionBridge();
    }
    return HomeQuickActionBridge.instance;
  }

  /** 推荐页登记（首页下标 0） */
  registerRecommend(scroller: Scroller, refresh: () => void): void {
    this.recommendScroller = scroller;
    this.recommendRefresh = refresh;
  }

  /** 热门页登记（首页下标 1） */
  registerPopular(scroller: Scroller, refresh: () => void): void {
    this.popularScroller = scroller;
    this.popularRefresh = refresh;
  }

  /** 返回顶部：按首页下标取对应列表控制器，同步恢复搜索栏 */
  scrollToTop(index: number): void {
    let scroller: Scroller | null = index == 1 ? this.popularScroller : this.recommendScroller;
    if (scroller == null) {
      return;
    }
    AppStorage.setOrCreate<number>('searchBarPosY', 0);
    try {
      scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: true });
    } catch (err) {
      try {
        scroller.scrollEdge(Edge.Top);
      } catch (inner) {
      }
    }
  }

  /** 刷新当前列表首屏，同步恢复搜索栏（刷新完成后列表回顶由页面侧处理） */
  refresh(index: number): void {
    AppStorage.setOrCreate<number>('searchBarPosY', 0);
    let action: (() => void) | null = index == 1 ? this.popularRefresh : this.recommendRefresh;
    if (action != null) {
      action();
    }
  }
}

/**
 * 首页推荐/热门右下角快捷操作：
 * 默认只露出一个小角标，点击后向上展开「刷新」「返回顶部」两个按钮，
 * 执行任一操作（或再次点击角标）后收起。
 */
@Component
export struct HomeQuickActions {
  /** 返回顶部回调（宿主按当前下标转发） */
  onScrollTop: () => void = () => {
  };
  /** 刷新回调（宿主页面的首屏刷新逻辑） */
  onRefresh: () => void = () => {
  };
  @State expanded: boolean = false;

  build() {
    Column({ space: 10 }) {
      if (this.expanded) {
        this.ActionButton($r('app.media.ic_home_quick_refresh'), true);
        this.ActionButton($r('app.media.ic_home_quick_top'), false);
      }
      this.HandleBadge();
    }
    .alignItems(HorizontalAlign.End)
  }

  /** 展开后的圆形操作按钮：refresh=true 刷新（带收起），false 返回顶部 */
  @Builder
  private ActionButton(icon: Resource, isRefresh: boolean) {
    Column() {
      Image(icon)
        .width(20)
        .height(20)
    }
    .width(40)
    .height(40)
    .borderRadius(20)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(theme.mask)
    .shadow({ radius: 6, color: theme.mask })
    .onClick(() => {
      if (isRefresh) {
        this.onRefresh();
      } else {
        this.onScrollTop();
      }
      this.expanded = false;
    })
  }

  /** 小角标：收起态竖三点（可拉出），展开态下箭头（点击收起） */
  @Builder
  private HandleBadge() {
    Column() {
      Image(this.expanded ? $r('app.media.ic_home_quick_collapse') : $r('app.media.ic_home_quick_more'))
        .width(16)
        .height(16)
    }
    .width(30)
    .height(30)
    .borderRadius(15)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(theme.mask)
    .onClick(() => {
      this.expanded = !this.expanded;
    })
  }
}
