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

import { HomeView } from './Home';
import { MineView } from './Mine';
import { HandednessService, SpatialLayout, SpatialMaterial, theme, ThemeUtil } from '@ohos/common';
import { MomentsView } from './Moments';
import { HdsTabs, HdsTabsController } from '@kit.UIDesignKit';

@Entry
@Component
struct Index {
  private tabsController: HdsTabsController = new HdsTabsController()
  @State currentIndex: number = 0;
  @StorageLink("isShowPage") isShowPage: boolean = true;

  @Builder TabBuilder(title: string | Resource, targetIndex: number, imgPath: Resource) {
    Column() {
      Image(imgPath)
        .fillColor(this.currentIndex === targetIndex ? theme.brandPrimary : theme.tabInactive)
        .size({ width: this.currentIndex === targetIndex ? 22 : 20,
          height: this.currentIndex === targetIndex ? 22 : 20 })
      Text(title)
        .margin({ top: 6 })
        .fontSize(this.currentIndex === targetIndex ? 14 : 12)
        .fontColor(this.currentIndex === targetIndex ? theme.brandPrimary : theme.tabInactive)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(SpatialMaterial.isSupported() ? Color.Transparent : theme.pageBg)
    .border({
      width: { top: SpatialMaterial.isSupported() ? 0 : 0.5 },
      color: theme.border
    })
  }

  onPageShow() {
    this.isShowPage = true;
    ThemeUtil.applyThemeBars();
    this.syncHandedness();
  }

  onPageHide() {
    this.isShowPage = false;
    HandednessService.stop();
  }

  private syncHandedness(): void {
    if (this.currentIndex === 0) {
      HandednessService.start();
    } else {
      HandednessService.stop();
    }
  }

  build() {
    Column() {
    HdsTabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
      TabContent() {
        HomeView()
      }
      .tabBar(this.TabBuilder($r('app.string.home'), 0, $r('app.media.ic_tab_bar_home')))

      TabContent() {
        MomentsView()
      }
      .tabBar(this.TabBuilder($r('app.string.moments'), 1, $r('app.media.ic_tab_bar_moments')))

      /*TabContent() {
        Text($r('app.string.func_develop')).fontSize(16)
      }
      .tabBar(this.TabBuilder($r('app.string.live_stream'), 2, $r('app.media.ic_tab_bar_shopping')))*/

      TabContent() {
        MineView()
      }
      .tabBar(this.TabBuilder($r('app.string.mine'), 2, $r('app.media.ic_tab_bar_mine')))
    }.scrollable(false)
    .barMode(BarMode.Fixed)
    .barOverlap(true)
    .vertical(false)
    .barPosition(BarPosition.End)
    .barFloatingStyle({
      adaptToHandedness: true,
      barBottomMargin: SpatialLayout.TAB_BAR_BOTTOM_MARGIN,
      gradientMask: { maskColor: SpatialLayout.tabBarMask(), maskHeight: SpatialLayout.TAB_BAR_INSET },
      systemMaterialEffect: SpatialMaterial.isSupported() ? SpatialMaterial.hdsTabBarEffect() : undefined
    })
    .onTabBarClick((index: number) => {
      // 点击页签即同步选中态：不等切换动画结束后的 onChange，
      // 避免图标/文字颜色滞后于手指操作
      this.currentIndex = index;
      this.syncHandedness();
    })
    .onChange((index) => {
      this.currentIndex = index
      this.syncHandedness();
    })
    .width('100%')
    .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}