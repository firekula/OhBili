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

import router from '@ohos.router'
import fs from '@ohos.file.fs';
import { OhPageTitle, SpatialLayout } from '@ohos/common';
@Entry
@Component
struct LogDetail {
  private logFilePath: string = router.getParams()['logFilePath'];
  @State logStr: string = ""

  aboutToAppear() {
    this.logStr = fs.readTextSync(this.logFilePath)
  }

  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
        Scroll() {
          Text(this.logStr).fontSize(14).width('100%').padding(8)
        }.layoutWeight(1)
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Fade)
      }.width('100%').height('100%')
      .backgroundColor($r('app.color.page_bg'))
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
    OhPageTitle({ title: '日志详情' })
  }
}