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
import { ApiManager } from '../../network/ApiManager';

import { BaseVideo } from './../../model/response/Response';
import { TagArchiveTag } from './../../model/response/TagArchiveResponse';
import { RichString, RichStringType, StringUtil } from './../../utils/StringUtil';
import { NavHelper } from './../../utils/NavHelper';
import { theme } from '../../theme/ThemeManager';
import router from '@ohos.router';

/** 简介折叠判定阈值（字符数启发式：不低于该值的长简介显示展开/收起按钮，同 DynamicTextView 先例） */
const DESC_EXPAND_THRESHOLD: number = 120;

@Component
export struct VideoInfoView {
  @Link vInfo: BaseVideo;
  @State isShowMore: boolean = false;
  @State isDescExpanded: boolean = false;
  @State tags: TagArchiveTag[] = [];
  @Link isFollowing: boolean;
  @Link fansCount: number;
  @Link archiveCount: number;

  aboutToAppear(): void {
    this.loadTags();
  }

  build() {
    Column() {
      Row() {
        Image(this.vInfo.owner.face)
          .objectFit(ImageFit.Auto)
          .width(32)
          .height(32)
          .borderRadius(16)
          .onClick(() => {
            // 点击 UP 主头像进入其空间页（tablet 经设备门禁静默无操作）
            NavHelper.goUserSpace(this.vInfo.owner.mid);
          })
        Column() {
          Text(this.vInfo.owner.name).fontSize(14)
          Row() {
            Text(`${this.fansCount>10000?(this.fansCount/10000).toFixed(1):this.fansCount}`).fontSize(10).fontColor(theme.textTertiary)
            if(this.fansCount > 10000) {
              Text($r("app.string.unit_million")).fontSize(10).fontColor(theme.textTertiary)
            }
            Text($r("app.string.fans")).fontSize(10).fontColor(theme.textTertiary)
            Text(`${this.archiveCount>10000?(this.archiveCount/10000).toFixed(1):this.archiveCount}`).fontSize(10).margin({ left: 8 }).fontColor(theme.textTertiary)
            if(this.archiveCount > 10000) {
              Text($r("app.string.unit_million")).fontSize(10).fontColor(theme.textTertiary)
            }
            Text($r('app.string.video')).fontSize(10).fontColor(theme.textTertiary)
          }
        }.margin({ left: 12 }).alignItems(HorizontalAlign.Start)
        .onClick(() => {
          // 点击 UP 主昵称/粉丝信息区域进入其空间页（tablet 经设备门禁静默无操作）
          NavHelper.goUserSpace(this.vInfo.owner.mid);
        })

        Blank()
        if(this.isFollowing){
          Button($r('app.string.subscribed')).height(24).fontSize(16).backgroundColor(theme.tabInactive)
            .onClick(() => {
              this.onFollowClick();
            });
        }else{
          Button($r('app.string.attention')).height(24).fontSize(16)
            .onClick(() => {
              this.onFollowClick();
            })
        }
      }.width('100%').justifyContent(FlexAlign.Start)

      Row() {
        if (this.vInfo.isElecExclusive === true) {
          // 充电专属角标：标题行前（入口卡片 badge/is_charging_arc 归一化透传）
          Text('充电专属')
            .fontSize(10)
            .fontColor('#FFFFFF')
            .backgroundColor(theme.brandPrimary)
            .borderRadius(2)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .margin({ right: 6, top: 3 })
            .alignSelf(ItemAlign.Start)
        }
        Text() {
          ForEach(StringUtil.parseEmString(this.vInfo.title),
            (item: RichString) => {
              if (item.type == RichStringType.EM) {
                Span(item.text).fontSize(16)
                  .fontColor(theme.brandSecondary)
                  .fontWeight(FontWeight.Medium)
              } else {
                Span(item.text).fontSize(16)
                  .fontColor(theme.textPrimary)
                  .fontWeight(FontWeight.Medium)
              }
            },
            item => item.text)
        }
        .layoutWeight(1)
        .textAlign(TextAlign.Start)
        .align(Alignment.Top)
        .maxLines(this.isShowMore ? 100 : 1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

        Image(this.isShowMore ? $r('app.media.ic_arrow_up') :
        $r('app.media.ic_arrow_down'))
          .objectFit(ImageFit.Auto)
          .width(18)
          .height(18)
          .onClick(() => {
            this.isShowMore = !this.isShowMore;
          })
      }.width('100%')
      .justifyContent(FlexAlign.Start)
      .padding({ top: 8, bottom: 8 })
      .onClick(() => {
        // 标题整行点击切换展开/收起（箭头点击同效）
        this.isShowMore = !this.isShowMore;
      })

      Row() {
        Image($r('app.media.ic_play_count'))
          .width(16)
          .height(16)
        Text(StringUtil.generateCN(this.vInfo.stat.view))
          .fontSize(11)
          .fontColor(theme.textSecondary)
          .margin({ left: 4, right: 8 })
        Image($r('app.media.ic_danmakus'))
          .width(16)
          .height(16)
        Text(StringUtil.generateCN(this.vInfo.stat.danmaku))
          .fontSize(11)
          .fontColor(theme.textSecondary)
          .margin({ left: 4, right: 8 })
        // 部分入口（历史/稍后再看/收藏等 EmptyBaseVideo 构造）不透传 pubdate（默认 0），
        // 无发布时间时隐藏该行，避免显示 1970-01-01
        if (this.vInfo.pubdate > 0) {
          Text(StringUtil.dateFormat(new Date(this.vInfo.pubdate * 1000), "yyyy年MM月dd日 HH:mm"))
            .fontSize(11)
            .fontColor(theme.textSecondary)
        }
      }.width('100%').justifyContent(FlexAlign.Start)

      if (this.isShowMore) {
        Column() {
          Row() {
            Text(this.vInfo.bvid)
              .fontSize(11)
              .fontColor(theme.textSecondary)
          }.width('100%').justifyContent(FlexAlign.Start)
          .padding({ top: 8 })
        }
      }

      if (this.hasDesc()) {
        Column() {
          Text(this.vInfo.desc ?? '')
            .fontSize(12)
            .fontColor(theme.textSecondary)
            .width('100%')
            .textAlign(TextAlign.Start)
            .maxLines(this.isDescExpanded ? 100 : 4)
            .textOverflow({ overflow: this.isDescExpanded ? TextOverflow.None : TextOverflow.Ellipsis })
          if (this.isDescTooLong()) {
            Text(this.isDescExpanded ? '收起' : '展开')
              .fontSize(12)
              .fontColor(theme.brandSecondary)
              .margin({ top: 4 })
              .onClick(() => {
                this.isDescExpanded = !this.isDescExpanded;
              })
          }
        }.width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 8 })
      }

      if (this.tags.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.tags, (tag: TagArchiveTag) => {
            Text(tag.tag_name)
              .fontSize(11)
              .fontColor(theme.textSecondary)
              .backgroundColor(theme.surfaceSoft)
              .borderRadius(4)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .margin({ right: 4, bottom: 4 })
              .onClick(() => {
                this.goTagSearch(tag.tag_name);
              })
          }, (tag: TagArchiveTag) => `${tag.tag_id}`)
        }.width('100%')
        .padding({ top: 4 })
      }
    }.margin(12)
  }

  /**
   * 简介：空 desc 整块不渲染（undefined/空串均视为无简介）
   */
  private hasDesc(): boolean {
    let desc: string = this.vInfo.desc ?? '';
    return desc !== '';
  }

  /**
   * 简介超长判定（字符数启发式，阈值同 DynamicTextView 先例）：
   * 折叠 4 行放不下时才显示「展开/收起」。
   */
  private isDescTooLong(): boolean {
    let desc: string = this.vInfo.desc ?? '';
    return desc.length >= DESC_EXPAND_THRESHOLD;
  }

  /**
   * 拉取视频标签（失败静默：标签区不渲染，不影响页面其余内容）
   */
  private loadTags(): void {
    let bvid: string = this.vInfo.bvid ?? '';
    if (bvid === '') {
      return;
    }
    ApiManager.getInstance().requestArchiveTags(bvid).then((tags: TagArchiveTag[]) => {
      this.tags = tags;
    }).catch(() => {
      this.tags = [];
    });
  }

  /**
   * 点击标签跳转对应关键词的搜索结果页（SearchBar.ets:122 先例）
   */
  private goTagSearch(keyword: string): void {
    router.pushUrl({ url: "pages/SearchResult", params: { keyword: keyword } });
  }

  /**
   * 关注/取关 UP 主：未登录引导登录；成功后切换选中态并提示
   */
  private onFollowClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    let act: number = this.isFollowing ? 2 : 1;
    ApiManager.getInstance().modifyUserRelation(this.vInfo.owner.mid, act).then((code: number) => {
      if (code == 0) {
        this.isFollowing = !this.isFollowing;
        this.getUIContext().getPromptAction()
          .showToast({ message: this.isFollowing ? '关注成功' : '已取消关注' });
        return;
      }
      if (code == 22002 && act == 1) {
        // 22002：已关注该用户，视为成功
        this.isFollowing = true;
        return;
      }
      if (code == -101) {
        this.getUIContext().getPromptAction().showToast({ message: '登录已失效，请重新登录' });
        NavHelper.goLogin();
        return;
      }
      this.getUIContext().getPromptAction().showToast({ message: '操作失败，请重试' });
    }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '操作失败，请重试' });
    });
  }
}