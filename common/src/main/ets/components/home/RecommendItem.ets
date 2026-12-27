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
import { ImageKnifeComponent, ImageKnifeOption, ScaleType,
  ImageKnifeDrawFactory } from '@ohos/imageknife'
import { BaseVideo } from './../../model/response/Response'
import { BLog } from './../../utils/BLog'
import { StringUtil } from './../../utils/StringUtil'
import { theme } from '../../theme/ThemeManager'
import { SpatialMaterial } from '../../spatial/SpatialMaterial'

@Component
export struct RecommendItemView {
  private item: BaseVideo
  private ratio: number = 4/3
  /** 展示长按「不感兴趣」菜单（推荐流场景开启；空间投稿等场景不传保持无菜单） */
  private showDislikeMenu: boolean = false
  /** 长按菜单：不感兴趣（隐藏该视频） */
  private onDislike: (item: BaseVideo) => void = () => {}
  /** 长按菜单：不看该 UP 的视频（隐藏该 UP 全部视频） */
  private onDislikeUp: (item: BaseVideo) => void = () => {}

  build() {
    if (this.showDislikeMenu) {
      Column() {
        this.CardContent()
      }
      .onClick(() => {
        this.goVideo()
      })
      .bindContextMenu(this.DislikeMenuBuilder(), ResponseType.LongPress, { systemMaterial: SpatialMaterial.menu() })
      .borderRadius(4)
      .backgroundColor(theme.surface)
      .shadow({radius: 3, color: theme.mask})
    } else {
      Column() {
        this.CardContent()
      }
      .onClick(() => {
        this.goVideo()
      })
      .borderRadius(4)
      .backgroundColor(theme.surface)
      .shadow({radius: 3, color: theme.mask})
    }
  }

  @Builder
  CardContent() {
    Stack() {
      /*ImageKnifeComponent({ imageKnifeOption: this.getImageKnifeOption()})
        .width('100%')
        .height('100%')*/
      Image(this.item.pic ? this.item.pic : $r('app.media.bg_default_show'))
        .width('100%')
        .height('100%')
        .borderRadius({ topLeft: 4, topRight: 4 })
      if (this.item.isElecExclusive === true) {
        // 充电专属角标：封面左上角（动态 badge / 空间投稿 is_charging_arc 归一化后透传）
        Text('充电专属')
          .fontSize(10)
          .fontColor('#FFFFFF')
          .backgroundColor(theme.brandPrimary)
          .borderRadius(2)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .position({ x: 4, y: 4 })
      }
      Row() {
        Image($r('app.media.ic_play_count_white'))
          .width(16)
          .height(16)
        Text(StringUtil.generateCN(this.item.stat.view))
          .fontSize(11)
          .fontColor('#FFFFFF')
          .margin({ left: 4, right: 8 })
        Image($r('app.media.ic_danmakus_white'))
          .width(16)
          .height(16)
        Text(this.item.stat.danmaku + "")
          .fontSize(11)
          .fontColor('#FFFFFF')
          .margin({ left: 4, right: 8 })
        Blank()
        Text(StringUtil.stringForTime(<number>this.item.duration * 1000))
          .fontSize(11)
          .fontColor('#FFFFFF')
      }.width('100%').padding(4).linearGradient({
        colors: [["#00000000", 0.0], [theme.playerControlBg, 1.0]]
      })
    }.width('100%')
    .aspectRatio(this.ratio)
    .alignContent(Alignment.BottomStart)

    Text(this.item.title)
      .fontSize(14)
      .fontColor(theme.textPrimary)
      .fontWeight(FontWeight.Regular)
      .height(48)
      .width('100%')
      .textAlign(TextAlign.Start)
      .maxLines(2)
      .align(Alignment.Top)
      .padding({ left: 12, right: 12, top: 12 })
    Row() {
      Image($r('app.media.music_icon_playlist_upper'))
        .width(16)
        .height(16)
        .margin({ left: 12, right: 8 })
      Text(this.item.owner.name)
        .maxLines(1)
        .fontSize(12)
        .fontColor(theme.textFaint)
        .height(30)
        .layoutWeight(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.showDislikeMenu) {
        // 不感兴趣入口：与 UP 主名称同色、无底色，贴名称行右缘（点击弹同款长按菜单）
        Image($r('app.media.ic_more_vert_white'))
          .width(24)
          .height(24)
          .padding(4)
          .fillColor(theme.textFaint)
          .margin({ left: 4, right: 12 })
          .onClick(() => {
            // 空实现消费点击，避免冒泡到卡片 onClick 触发跳转；菜单由 bindMenu 弹出
          })
          .bindMenu(this.DislikeMenuBuilder(), { systemMaterial: SpatialMaterial.menu() })
      }
    }
    .width('100%')
  }

  @Builder
  DislikeMenuBuilder() {
    Menu() {
      MenuItem({ content: '不感兴趣' })
        .onClick(() => {
          if (this.onDislike != null) {
            this.onDislike(this.item)
          }
        })
      MenuItem({ content: '不看该 UP 的视频' })
        .onClick(() => {
          if (this.onDislikeUp != null) {
            this.onDislikeUp(this.item)
          }
        })
    }
  }

  private goVideo(): void {
    router.pushUrl({ url: 'pages/Video', params: { vInfo: this.item } });
  }

  private getImageKnifeOption(): ImageKnifeOption {
    BLog.i("item.pic: " + this.item.pic);
    let imageKnifeOption: ImageKnifeOption =
      {
        loadSrc: this.item.pic ? this.item.pic : $r('app.media.bg_default_show'),
        mainScaleType: ScaleType.CENTER_CROP,
        placeholderSrc: $r('app.media.bg_default_show'),
        placeholderScaleType: ScaleType.CENTER_CROP,
        errorholderSrc: $r('app.media.img_load_fail_place_holder'),
        errorholderSrcScaleType: ScaleType.CENTER_CROP,
        drawLifeCycle:ImageKnifeDrawFactory.createRoundLifeCycle(0, theme.surface, 8)
      };
    return imageKnifeOption;
  }
}
