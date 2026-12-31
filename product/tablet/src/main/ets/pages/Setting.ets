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

import { SettingSwitchItem } from '@ohos/common';
import { SettingTextItem } from '@ohos/common';
import { DANMAKU_COLOR_OPTIONS } from '@ohos/common';
import { OhPageTitle, SpatialLayout } from '@ohos/common'

@Entry
@Component
struct Setting {
  @StorageLink('checkUpdates') checkUpdates: string = '1';
  @StorageLink('showDefaultKeyword') showDefaultKeyword: string = '1';
  @StorageLink('showTopSearch') showTopSearch: string = '1';
  @StorageLink('openDanmu') openDanmu: string = '1';
  @StorageLink('danmuFontPx') danmuFontPx: string = '25';
  @StorageLink('danmuOpacity') danmuOpacity: string = '100%';
  @StorageLink('danmuRenderStyle') danmuRenderStyle: string = '描边';
  @StorageLink('danmuDisplayArea') danmuDisplayArea: string = '1/2屏';
  @StorageLink('danmuStrokeWidth') danmuStrokeWidth: string = '2';
  @StorageLink('danmuShadowRadius') danmuShadowRadius: string = '3';
  @StorageLink('danmuStrokeColor') danmuStrokeColor: string = '自动';
  @StorageLink('danmuShadowColor') danmuShadowColor: string = '自动';
  @StorageLink('pagePlayOver') pagePlayOver: string = '1';
  @StorageLink('videoQuality') videoQuality: string = '1080P';
  @StorageLink('playSpeed') playSpeed: string = '1.0X';
  @StorageLink('ohBiliMistouchGuard') mistouchGuard: string = '标准';

  private danmuOpacityArr: string[] = ['50%', '60%', '70%', '80%', '90%', '100%']
  private danmuRenderStyleArr: string[] = ['描边', '投影']
  private danmuDisplayAreaArr: string[] = ['1/4屏', '1/2屏', '3/4屏']
  private danmuColorArr: string[] = DANMAKU_COLOR_OPTIONS;
  private videoQualityArr: string[] = ['4K超清', '1080P高码率', '1080P', '720P', '480P', '360P']
  private playSpeedArr: string[] = ['2.0X', '1.5X', '1.25X', '1.0X', '0.75X', '0.5X']
  private mistouchGuardArr: string[] = ['关', '标准', '严格']

  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
        Scroll() {
          Column() {
            this.BaseSettingComponent()
            this.DanmuSettingComponent()
            this.VideoSettingComponent()
          }.width('100%').height('100%')
          .padding({ left: 15, right: 15 })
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
    OhPageTitle({ title: '设置' })
  }

  @Builder BaseSettingComponent() {
    Column() {
      Text("基本设置")
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(FontWeight.Medium)
        .alignSelf(ItemAlign.Start)
        .margin({ top: 24, bottom: 8 })
      SettingSwitchItem({ title: "自动检查更新", value: $checkUpdates })
      this.ItemDivider()
      SettingSwitchItem({ title: "显示默认搜索词", value: $showDefaultKeyword })
      this.ItemDivider()
      SettingSwitchItem({ title: "显示热搜", value: $showTopSearch })
    }.borderRadius(18)
    .padding({ left: 16, right: 16 })
    .margin({ top: 24 })
    .backgroundColor($r('app.color.surface'))
  }

  @Builder DanmuSettingComponent() {
    Column() {
      Text("弹幕设置")
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(FontWeight.Medium)
        .alignSelf(ItemAlign.Start)
        .margin({ top: 24, bottom: 8 })
      SettingSwitchItem({ title: "默认打开弹幕", value: $openDanmu })
      this.ItemDivider()
      // 弹幕字体大小：绝对字号滑条（1-500vp，样式对齐 phone 版设置页）
      Row() {
        Text("弹幕字体大小")
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.danmuFontPx + 'vp')
          .fontSize(13)
          .fontColor('#fb7299')
      }
      .width('100%')
      .height(40)
      Slider({
        value: this.fontPxSliderValue(),
        min: 1,
        max: 500,
        step: 1,
        style: SliderStyle.InSet
      })
        .width('100%')
        .blockColor('#fb7299')
        .trackColor('#f0f0f0')
        .selectedColor('#fb7299')
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuFontPx = String(Math.round(value));
        })
      this.ItemDivider()
      SettingTextItem({ title: "弹幕不透明度", value: $danmuOpacity, arr: this.danmuOpacityArr })
      this.ItemDivider()
      SettingTextItem({ title: "弹幕渲染", value: $danmuRenderStyle, arr: this.danmuRenderStyleArr })
      this.ItemDivider()
      // 描边粗细（0 关闭）
      Row() {
        Text("描边粗细")
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.danmuStrokeWidth + 'vp')
          .fontSize(13)
          .fontColor('#fb7299')
      }
      .width('100%')
      .height(40)
      Slider({
        value: this.strokeWidthSliderValue(),
        min: 0,
        max: 30,
        step: 0.5,
        style: SliderStyle.InSet
      })
        .width('100%')
        .blockColor('#fb7299')
        .trackColor('#f0f0f0')
        .selectedColor('#fb7299')
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuStrokeWidth = String(value);
        })
      this.ItemDivider()
      SettingTextItem({ title: "描边颜色", value: $danmuStrokeColor, arr: this.danmuColorArr })
      this.ItemDivider()
      // 投影大小（0 关闭）
      Row() {
        Text("投影大小")
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.danmuShadowRadius + 'vp')
          .fontSize(13)
          .fontColor('#fb7299')
      }
      .width('100%')
      .height(40)
      Slider({
        value: this.shadowRadiusSliderValue(),
        min: 0,
        max: 30,
        step: 0.5,
        style: SliderStyle.InSet
      })
        .width('100%')
        .blockColor('#fb7299')
        .trackColor('#f0f0f0')
        .selectedColor('#fb7299')
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuShadowRadius = String(value);
        })
      this.ItemDivider()
      SettingTextItem({ title: "投影颜色", value: $danmuShadowColor, arr: this.danmuColorArr })
      this.ItemDivider()
      SettingTextItem({ title: "弹幕显示区域", value: $danmuDisplayArea, arr: this.danmuDisplayAreaArr })
    }.borderRadius(18)
    .padding({ left: 16, right: 16 })
    .margin({ top: 24 })
    .backgroundColor($r('app.color.surface'))
  }

  @Builder
  VideoSettingComponent() {
    Column() {
      Text("视频设置")
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(FontWeight.Medium)
        .alignSelf(ItemAlign.Start)
        .margin({ top: 24, bottom: 8 })
      SettingSwitchItem({ title: "详情页直接播放", value: $pagePlayOver })
      this.ItemDivider()
      SettingTextItem({ title: "偏好画质", value: $videoQuality, arr: this.videoQualityArr })
      this.ItemDivider()
      SettingTextItem({ title: "播放速度", value: $playSpeed, arr: this.playSpeedArr })
      this.ItemDivider()
      SettingTextItem({ title: "横屏防误触", value: $mistouchGuard, arr: this.mistouchGuardArr })
    }.borderRadius(18)
    .padding({ left: 16, right: 16 })
    .margin({ top: 24 })
    .backgroundColor($r('app.color.surface'))
  }

  @Builder
  ItemDivider() {
    Flex().width('100%').height(0.5).backgroundColor($r('app.color.border'))
  }

  /** 弹幕字号滑条当前值（'25' → 25，异常兜底 25，越界钳制 1-500） */
  private fontPxSliderValue(): number {
    let v: number = parseFloat(this.danmuFontPx);
    if (isNaN(v) || v <= 0) {
      return 25;
    }
    return Math.min(Math.max(v, 1), 500);
  }

  /** 描边宽度滑条当前值（异常兜底 2，钳制 0-30） */
  private strokeWidthSliderValue(): number {
    let v: number = parseFloat(this.danmuStrokeWidth);
    if (isNaN(v) || v < 0) {
      return 2;
    }
    return Math.min(v, 30);
  }

  /** 投影半径滑条当前值（异常兜底 3，钳制 0-30） */
  private shadowRadiusSliderValue(): number {
    let v: number = parseFloat(this.danmuShadowRadius);
    if (isNaN(v) || v < 0) {
      return 3;
    }
    return Math.min(v, 30);
  }
}