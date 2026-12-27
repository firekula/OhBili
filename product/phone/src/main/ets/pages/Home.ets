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

import { curves } from '@kit.ArkUI';
import { RecommendView } from './Recommend'
import { PopularView } from './Popular'
import { BingeWatchView } from './BingeWatch';
import { HomeSearchBar, SlideTabBar } from '@ohos/common'
import { HomeQuickActions, HomeQuickActionBridge } from '@ohos/common'
import { ApiManager } from '@ohos/common';
import { SpatialLayout, theme } from '@ohos/common';

@Component
export struct HomeView {
  @State currentIndex: number = 0;
  /** 跟手进度（槽位单位）：Tabs onGestureSwipe 逐帧更新，透传给 SlideTabBar 下划线 */
  @State swipeProgress: number = 0;
  /** 切换动画目标下标：松手吸附/回弹期间透传给 SlideTabBar，-1=无 */
  @State pendingIndex: number = -1;
  /** Tabs 内容区宽度（vp），onAreaChange 缓存，用于归一化跟手进度 */
  @State tabsWidth: number = 0;
  @StorageLink("isShowPage") isShowPage: boolean = true;
  @StorageLink("searchDefault") searchDefault: string = "";
  @StorageLink("searchBarPosY") @Watch('onPosYUpdated') searchBarPosY: number = 0;
  @State offsetY: number = 0;
  /** 首页可视区高度（vp），搜索栏隐藏时用于补足内容区高度 */
  @State homeHeight: number = 0;
  @StorageLink("searchBarHeight") searchBarHeight: number = 0;
  @StorageLink("netIsAvailable") netIsAvailable: boolean = true;
  @StorageLink('ohBiliIsRightHand') @Watch('onHandChanged') isRightHand: boolean = true;
  @State handRight: boolean = true;

  aboutToAppear() {
    this.handRight = this.isRightHand;
    ApiManager.getInstance().requestSearchDefault().then((name) => {
      this.searchDefault = name;
    })
  }

  onHandChanged(): void {
    this.getUIContext().animateTo({ curve: curves.interpolatingSpring(0, 1, 170, 17) }, () => {
      this.handRight = this.isRightHand;
    });
  }

  aboutToDisappear() {
  }

  onPosYUpdated(propName: string): void {
    if (this.searchBarPosY > 0) {
      this.searchBarPosY = 0;
      return;
    }
    if (this.searchBarPosY < -this.searchBarHeight) {
      this.searchBarPosY = -this.searchBarHeight;
      return;
    }
    let target: number = this.searchBarPosY;
    if (Math.abs(target - this.offsetY) > 16) {
      // 松手吸附等大幅位移用缓动过渡，避免搜索栏半隐藏时松手瞬间跳位；拖动小步进仍跟手
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
        this.offsetY = target;
      });
    } else {
      this.offsetY = target;
    }
  }

  /**
   * 内容区高度：搜索栏上滑隐藏后整列上移 offsetY（负值），
   * 需同步增加等量高度，否则底部会留出与隐藏高度相同的空白。
   */
  private contentHeight(): Length {
    if (this.homeHeight <= 0) {
      return '100%';
    }
    return this.homeHeight + (this.offsetY < 0 ? -this.offsetY : 0);
  }

  build() {
    // 外层 Stack 顶端对齐承载内容列（搜索栏隐藏时内容列增高，BottomEnd 对齐会把底边钉住导致底部留白）；
    // 右下角快捷按钮放在独立满屏透明层底部，不随搜索栏隐藏位移漂移，且不拦截列表手势
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        HomeSearchBar().padding({ top: 16 })
          .margin({left: 16, right: 16, bottom: 8})
          .onAreaChange((oldValue: Area, newValue: Area) => {
            if (newValue.height as number) {
              this.searchBarHeight = newValue.height as number
            }
          })
        if (!this.netIsAvailable) {
          Text('网络不给力，请检查网络设置。')
            .width('100%')
            .fontSize(14).textAlign(TextAlign.Center)
            .padding({ top: 16, bottom: 16 })
            .backgroundColor(theme.brandPrimarySoft)
        }
        SlideTabBar({
          tabTitles: [$r('app.string.home_recommend'), $r('app.string.home_hot'), $r('app.string.home_animation')],
          currentIndex: $currentIndex,
          swipeProgress: this.swipeProgress,
          pendingIndex: this.pendingIndex,
          barWidthPercent: '80%'
        })
        Tabs({ index: this.currentIndex }) {
          TabContent() {
            RecommendView()
          }

          TabContent() {
            PopularView()
          }

          TabContent() {
            BingeWatchView()
          }
        }.onChange((index) => {
          this.currentIndex = index
        }).barHeight(0)
        // 占满搜索栏/页签之外的剩余高度：缺省时 Tabs 可能按内容撑高越过 Column 底部，
        // 列表尾部被首页底部导航按钮遮挡
        .layoutWeight(1)
        .onAreaChange((oldArea: Area, newArea: Area) => {
          if (typeof newArea.width === 'number') {
            this.tabsWidth = newArea.width;
          }
        })
        .onGestureSwipe((index: number, event: TabsAnimationEvent) => {
          if (this.tabsWidth > 0) {
            this.swipeProgress = -event.currentOffset / this.tabsWidth;
          }
        })
        .onAnimationStart((index: number, targetIndex: number, event: TabsAnimationEvent) => {
          // 先设目标再清跟手：取消回弹时 targetIndex === index，下划线从拖拽位置动画返回
          this.pendingIndex = targetIndex;
          this.swipeProgress = 0;
        })
        .onAnimationEnd((index: number, event: TabsAnimationEvent) => {
          this.pendingIndex = -1;
          this.swipeProgress = 0;
        })
      }
      .width('100%')
      .height(this.contentHeight())
      .offset({ y: this.offsetY })

      // 右下角快捷角标（仅推荐/热门）：拉出「刷新 / 返回顶部」
      Column() {
        if (this.currentIndex == 0 || this.currentIndex == 1) {
          HomeQuickActions({
            onScrollTop: () => {
              HomeQuickActionBridge.get().scrollToTop(this.currentIndex);
            },
            onRefresh: () => {
              HomeQuickActionBridge.get().refresh(this.currentIndex);
            }
          })
            .margin({
              left: this.handRight ? 0 : 16,
              right: this.handRight ? 16 : 0,
              bottom: SpatialLayout.TAB_BAR_INSET + SpatialLayout.QUICK_ACTION_GAP
            })
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(this.handRight ? HorizontalAlign.End : HorizontalAlign.Start)
      // 透明层自身与空白区域不拦截事件，仅角标/展开按钮响应点击
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .onAreaChange((oldArea: Area, newArea: Area) => {
      if (typeof newArea.height === 'number') {
        this.homeHeight = newArea.height as number;
      }
    })
  }
}