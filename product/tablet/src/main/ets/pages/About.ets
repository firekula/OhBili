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

import { SettingRow } from '@ohos/common';
import { OhPageTitle, SpatialLayout } from '@ohos/common'


@Entry
@Component
struct About {

  @StorageLink("appVersionName") appVersionName: string = "";
  @StorageLink("appVendor") appVendor: string = "";

  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
        Scroll() {
          Column() {
            this.LogoAndVersionComponent()
            this.AppInfoComponent()
            this.CopyrightComponent()
            this.DonateComponent()
          }.width('100%').padding({ left: 15, right: 15 })
        }
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .layoutWeight(1)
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
    OhPageTitle({ title: '关于' })
  }

  @Builder LogoAndVersionComponent() {
    Column() {
      Image($r("app.media.icon"))
        .height(72)
        .width(72)
        .border({ width: 0.7, radius: 16, color: $r('app.color.border') })
      Text($r('app.string.TabletAbility_label'))
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(500)
        .padding({ top: 8 })
      Text('版本 ' + this.appVersionName)
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: 4 })
    }
    .alignItems(HorizontalAlign.Center)
    .align(Alignment.Top)
    .padding({
      top: 24,
      bottom: 36
    })
  }

  @Builder AppInfoComponent() {
    // 第一组
    Column() {
      List() {
        ListItem() {
          SettingRow({
            icon: $r('app.media.app_icon'),
            title: '应用简介',
            info: $r('app.string.TabletAbility_desc'),
            showRightArrow: false,
            clickHandler: () => {
            }
          })
        }

        ListItem() {
          SettingRow({
            icon: $r('app.media.ic_live_no_face_dark'),
            title: '应用作者',
            info: this.appVendor + '',
            showRightArrow: false,
            clickHandler: () => {
            }
          })
        }

        ListItem() {
          SettingRow({
            icon: $r('app.media.ic_favorite'),
            title: '开源仓库',
            info: 'https://github.com/firekula/OhBili',
            showRightArrow: false,
            clickHandler: () => {
            }
          })
        }

        ListItem() {
          SettingRow({
            icon: $r('app.media.ic_gitee'),
            title: '开源社区',
            info: 'https://gitee.com/ohos_port',
            showRightArrow: false,
            clickHandler: () => {
            }
          })
        }
      }.divider({ strokeWidth: 0.5, color: $r('app.color.border'), startMargin: 58, endMargin: 14 })
    }.borderRadius(18).backgroundColor($r('app.color.surface'))
  }

  @Builder CopyrightComponent() { //版权
    Column() {
      Text("版权声明").fontSize(16).fontColor($r('app.color.text_primary'))
        .alignSelf(ItemAlign.Start)
        .margin({ top: 16 })
      Text("【OH哔哩】是一款基于OpenHarmony系统ArkUI框架开发的哔哩哔哩动画第三方客户端，" +
      "资源版权归属于原作者，请不要用于商业用途，否则一切后果自负。")
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .alignSelf(ItemAlign.Start)
        .margin({ top: 8, bottom: 16 })
    }.borderRadius(18)
    .padding({ left: 14, right: 14 })
    .margin({ top: 24 })
    .backgroundColor($r('app.color.surface'))
  }

  @Builder DonateComponent() { //捐赠 donate
    Column() {
      Text("捐赠").fontSize(16).fontColor($r('app.color.text_primary'))
        .alignSelf(ItemAlign.Start)
        .margin({ top: 16 })
      Text("捐赠并不是必须的，不捐赠并不影响该App的正常使用。作为非盈利的开源项目，一杯咖啡就是对我们最好的支持。")
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .alignSelf(ItemAlign.Start)
        .margin({ top: 8, bottom: 8 })

      Row() {
        Image($r("app.media.ic_weixin_pay"))
          .height(120)
          .width(120)
          .margin({ left: 24, right: 12 })
        Image($r("app.media.ic_zhifubao_pay"))
          .height(120)
          .width(120)
          .margin({ left: 12, right: 24 })
      }.padding({ bottom: 16 })
    }.borderRadius(18)
    .padding({ left: 14, right: 14 })
    .margin({ top: 24, bottom: 24 })
    .backgroundColor($r('app.color.surface'))
  }
}