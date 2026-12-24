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

import { display } from '@kit.ArkUI';
import { BaseVideo } from './../../model/response/Response';
import { UgcSeason, UgcSeasonSection, UgcSeasonEpisode } from './../../model/response/ViewResponse';
import { StringUtil } from './../../utils/StringUtil';
import { theme } from '../../theme/ThemeManager';

/**
 * 合集卡片（播放页简介区，插在操作栏与相关视频之间，对照 B 站官方/BiliPai 风格）：
 * 收起态显示合集封面（叠加「合集」角标）/合集标题/「第 x/共 n 集」位置指示 Progress 条，
 * 点击整行展开选集列表；展开态列出全部选集（封面+标题+时长，当前集高亮），
 * 行点击回调 onEpisodeTap 后收起；season 为 null 时由调用方 if 控制不渲染。
 * 位置指示为当前第 x 集/共 n 集，不做逐集观看进度整合。
 */
@Component
export struct SeasonCard {
  @Prop season: UgcSeason | null = null;
  @Link vInfo: BaseVideo;
  onEpisodeTap: (ep: UgcSeasonEpisode) => void = (ep: UgcSeasonEpisode) => {
  };
  @State expanded: boolean = false;
  /** 展开态选集列表高度上限（40% 屏高，vp，aboutToAppear 计算） */
  @State maxListHeightVp: number = 240;

  aboutToAppear(): void {
    try {
      this.maxListHeightVp = px2vp(display.getDefaultDisplaySync().height) * 0.4;
    } catch (error) {
      // 取屏高失败保持默认上限
    }
  }

  build() {
    Column() {
      // 收起态卡片头（整行点击切换展开）
      Row() {
        Stack({ alignContent: Alignment.BottomStart }) {
          Image(this.seasonCover())
            .width(40)
            .height(40)
            .borderRadius(6)
            .objectFit(ImageFit.Cover)
          Text('合集')
            .fontSize(9)
            .fontColor('#FFFFFF')
            .backgroundColor(theme.playerControlBg)
            .borderRadius(2)
            .padding({ left: 3, right: 3, top: 1, bottom: 1 })
            .margin(2)
        }

        Column() {
          Text(this.seasonTitle())
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(theme.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row() {
            Text(this.positionText())
              .fontSize(11)
              .fontColor(theme.textSecondary)
            Progress({ value: this.currentNo(), total: Math.max(1, this.totalCount()), type: ProgressType.Linear })
              .layoutWeight(1)
              .height(3)
              .margin({ left: 8 })
              .color(theme.brandPrimary)
              .backgroundColor(theme.divider)
              .borderRadius(2)
          }
          .width('100%')
          .margin({ top: 4 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 10, right: 10 })

        Image($r('app.media.ic_arrow_down'))
          .width(16)
          .height(16)
          .rotate({ angle: this.expanded ? 180 : 0 })
      }
      .width('100%')
      .onClick(() => {
        this.toggleExpanded();
      })

      // 展开态选集列表（高度上限 40% 屏高，内部可滚动）
      if (this.expanded) {
        List() {
          ForEach(this.episodes(), (ep: UgcSeasonEpisode, idx: number) => {
            ListItem() {
              Row() {
                Image(this.episodeCover(ep))
                  .width(112)
                  .height(63)
                  .borderRadius(8)
                  .objectFit(ImageFit.Cover)
                  .margin({ right: 10 })
                Text(ep.title ?? '')
                  .fontSize(13)
                  .fontColor(this.isCurrentEpisode(ep) ? theme.brandPrimary : theme.textPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(StringUtil.parseSecondToVideoDuration(this.episodeDuration(ep)))
                  .fontSize(11)
                  .fontColor(this.isCurrentEpisode(ep) ? theme.brandPrimary : theme.textFaint)
                  .margin({ left: 8 })
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })
              .onClick(() => {
                this.onEpisodeTap(ep);
                this.expanded = false;
              })
            }
          }, (ep: UgcSeasonEpisode, idx: number) => `${ep.bvid ?? ''}_${idx}`)
        }
        .width('100%')
        .constraintSize({ maxHeight: this.maxListHeightVp })
        .margin({ top: 4 })
        .divider({ strokeWidth: 0.5, color: theme.divider, startMargin: 4, endMargin: 4 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(theme.surfaceSoft)
    .borderRadius(8)
  }

  /** 合集分节扁平化（sections 顺序拼接） */
  private episodes(): UgcSeasonEpisode[] {
    let season: UgcSeason | null = this.season;
    let result: UgcSeasonEpisode[] = [];
    if (season == null) {
      return result;
    }
    let sections: UgcSeasonSection[] = season.sections ?? [];
    for (let i: number = 0; i < sections.length; i++) {
      let sectionEpisodes: UgcSeasonEpisode[] = sections[i].episodes ?? [];
      for (let j: number = 0; j < sectionEpisodes.length; j++) {
        result.push(sectionEpisodes[j]);
      }
    }
    return result;
  }

  /** 当前 bvid 在扁平列表中的序号（0 基，未命中 -1） */
  private currentEpisodeIndex(): number {
    let episodes: UgcSeasonEpisode[] = this.episodes();
    let bvid: string = this.vInfo.bvid ?? '';
    for (let i: number = 0; i < episodes.length; i++) {
      if (episodes[i].bvid === bvid) {
        return i;
      }
    }
    return -1;
  }

  /** 当前集序号（1 基，未命中 0） */
  private currentNo(): number {
    let idx: number = this.currentEpisodeIndex();
    return idx < 0 ? 0 : idx + 1;
  }

  /** 选集总数 */
  private totalCount(): number {
    return this.episodes().length;
  }

  /** 位置指示文案：命中「第 x/共 n 集」，未命中「共 n 集」 */
  private positionText(): string {
    let total: number = this.totalCount();
    let idx: number = this.currentEpisodeIndex();
    if (idx < 0) {
      return `共 ${total} 集`;
    }
    return `第 ${idx + 1}/共 ${total} 集`;
  }

  /** 合集封面（缺失回落默认占位图） */
  private seasonCover(): ResourceStr {
    let season: UgcSeason | null = this.season;
    if (season == null || season.cover == null || season.cover === '') {
      return $r('app.media.bg_default_show');
    }
    return season.cover;
  }

  /** 合集标题（缺失回落「合集」） */
  private seasonTitle(): string {
    let season: UgcSeason | null = this.season;
    if (season == null || season.title == null || season.title === '') {
      return '合集';
    }
    return season.title;
  }

  /** 是否当前播放集（按 bvid 匹配） */
  private isCurrentEpisode(ep: UgcSeasonEpisode): boolean {
    return (ep.bvid ?? '') === (this.vInfo.bvid ?? '');
  }

  /** 单集封面（arc.pic 优先，缺失回落顶层 cover，再回落占位图） */
  private episodeCover(ep: UgcSeasonEpisode): ResourceStr {
    let cover: string = ep.arc?.pic ?? ep.cover ?? '';
    if (cover === '') {
      return $r('app.media.bg_default_show');
    }
    return cover;
  }

  /** 单集时长秒（arc.duration 优先，缺失回落顶层 duration，再回落 0） */
  private episodeDuration(ep: UgcSeasonEpisode): number {
    return ep.arc?.duration ?? ep.duration ?? 0;
  }

  /** 展开/收起切换（箭头旋转 180° 随动画过渡） */
  private toggleExpanded(): void {
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseInOut }, () => {
      this.expanded = !this.expanded;
    });
  }
}
