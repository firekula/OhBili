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
import { theme } from '../../theme/ThemeManager';

@Component
export struct OhNavBar {
  @Prop isTitleCenter: boolean = false;
  @Prop isBack: boolean = true;
  @Prop title: string = '';
  /** 背景色，未传时用主题 surface（渲染期取值，切皮肤即时变色） */
  @Prop bgColor?: ResourceColor;
  /** 一级页使用页面底色作背景（渲染期读主题，切皮肤/深浅即时变色） */
  @Prop usePageBg?: boolean;
  @Prop shadowRadius: number = 0;
  transparent: boolean = false;
  @Prop rightText?: string;
  @Prop rightColor?: ResourceColor;
  @Prop showRight?: boolean;
  onRightClick?: () => void;
  build() {
    Stack() {
      Row() {
        if (this.isBack) {
          Image(theme.isDark ? $r('app.media.ic_page_back_light') : $r('app.media.ic_page_back'))
            .width(42).height(42)
            .margin({left: 16})
            .objectFit(ImageFit.Contain).padding(12)
            .onClick(() => {
              router.back();
            })
        }
        if (!this.isTitleCenter) {
          Text(this.title)
            .fontSize(16)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 12 })
        }
        Blank()
        if (this.showRight !== false && this.rightText !== undefined && this.rightText !== '') {
          Text(this.rightText)
            .fontSize(14)
            .fontColor(this.rightColor ?? theme.textPrimary)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .onClick(() => {
              if (this.onRightClick !== undefined) {
                this.onRightClick();
              }
            })
        }
      }.width('100%').height('100%')
      if (this.isTitleCenter) {
        Row() {
          Text(this.title)
            .width('100%')
            .fontSize(20)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
        }.width('100%').height('100%')
      }
    }.width('100%').height(48)
    .border({width: {bottom: this.transparent ? 0 : 0.5}, color: this.transparent ? Color.Transparent : theme.border})
    .background(this.transparent ? Color.Transparent :
      (this.usePageBg === true ? theme.pageBg : (this.bgColor ?? theme.surface)))
    .shadow({radius: this.transparent ? 0 : this.shadowRadius, color: theme.mask})
  }
}