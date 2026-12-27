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

import { OhPageTitle, SpatialLayout, theme } from '@ohos/common'
import promptAction from '@ohos.promptAction'

@Component
export struct MomentsView {
  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
        Text("你还未登录").fontSize(16).fontColor($r('app.color.text_primary')).fontWeight(FontWeight.Medium).margin({top: 48})
        Text("登录账号，查看你关注的UP主内容").fontSize(15).fontColor($r('app.color.text_secondary')).margin({top: 16})
        Button("登录").width(240).margin({top: 16}).onClick(() => {
          promptAction.showToast({
            message: '登录功能暂未实现',
            duration: 2000
          });
        })
      }.width('100%').height('100%').backgroundColor($r('app.color.page_bg'))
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
    .background(SpatialLayout.titleFallback(true))
    .width('100%')
    .height('100%')
  }

  @Builder
  NavTitleBar() {
    OhPageTitle({ title: "动态", isBack: false, isTitleCenter: true, usePageBg: true })
  }
}