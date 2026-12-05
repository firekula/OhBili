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

import { RecommendView } from './Recommend'
import { PopularView } from './Popular'
import { BingeWatchView } from './BingeWatch';
import { HomeSearchBar, SlideTabBar } from '@ohos/common'
import { ApiManager } from '@ohos/common';
import { theme } from '@ohos/common';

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
  @StorageLink("searchBarHeight") searchBarHeight: number = 0;
  @StorageLink("netIsAvailable") netIsAvailable: boolean = true;

  aboutToAppear() {
    ApiManager.getInstance().requestSearchDefault().then((name) => {
      this.searchDefault = name;
    })
  }

  aboutToDisappear() {
  }

  onPosYUpdated(propName: string): void {
    if (this.searchBarPosY > 0) {
      this.searchBarPosY = 0;
    } else if (this.searchBarPosY < -this.searchBarHeight) {
      this.searchBarPosY = -this.searchBarHeight;
    } else {
      this.offsetY = this.searchBarPosY;
    }
  }

  build() {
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
    .height('100%')
    .offset({ y: this.offsetY })
  }
}