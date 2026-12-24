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

import { PlaylistEntry } from './../../playlist/PlaylistTypes';
import { PlaylistController } from './../../playlist/PlaylistController';
import { StringUtil } from './../../utils/StringUtil';
import { theme } from '../../theme/ThemeManager';

/**
 * 收藏夹选集悬浮条（播放页竖屏非全屏底部悬浮，对照 PiliPlus 播放列表控制器）：
 * 收起态显示收藏夹名/「第 x/共 n 个」位置指示 Progress/下拉箭头，点击整条上拉
 * 半屏选集面板（bindSheet）；面板列表滚动到底自动追加下一页（appendNextPageForPanel），
 * 当前播放条高亮，点选有效条目回调 onEntryTap 后收起（切歌由页面接线），
 * 失效条目置灰不可点；数据快照经 refreshSnapshot 从 PlaylistController 只读 API 获取。
 */
@Component
export struct FavPlaylistBar {
  @Prop folderTitle: string = '';
  @Prop @Watch('onBvidChanged') currentBvid: string = '';
  onEntryTap: (entry: PlaylistEntry) => void = (entry: PlaylistEntry) => {
  };
  @State sheetVisible: boolean = false;
  @State items: PlaylistEntry[] = [];
  @State currentIdx: number = -1;
  @State totalCount: number = 0;
  scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    // 挂载即取真实快照：悬浮条首帧即显示正确位置（收藏夹会话由 FavDetail 先建立后进页）
    this.refreshSnapshot();
  }

  build() {
    Row() {
      Text(this.barTitle())
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(theme.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 160 })
      Text(this.positionText())
        .fontSize(11)
        .fontColor(theme.textSecondary)
        .margin({ left: 6 })
      Progress({ value: this.currentIdx + 1, total: Math.max(1, this.totalCount), type: ProgressType.Linear })
        .layoutWeight(1)
        .height(3)
        .margin({ left: 8, right: 8 })
        .color(theme.brandPrimary)
        .backgroundColor(theme.divider)
        .borderRadius(2)
      Image($r('app.media.ic_arrow_down'))
        .width(16)
        .height(16)
        .rotate({ angle: this.sheetVisible ? 180 : 0 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(theme.surfaceSoft)
    .borderRadius({ topLeft: 12, topRight: 12 })
    .shadow({ radius: 8, color: '#22000000', offsetY: -2 })
    .onClick(() => {
      this.toggleSheet();
    })
    .bindSheet($$this.sheetVisible, this.panelList(), {
      height: '50%',
      dragBar: true,
      showClose: false,
      onAppear: () => {
        // 面板布局完成后滚动定位到当前条目（打开前 List 未布局，scrollToIndex 会被静默吞掉）
        try {
          this.scroller.scrollToIndex(Math.max(0, this.currentIdx), false);
        } catch (error) {
          // 索引越界等异常静默（面板自行从顶部展示）
        }
      },
      onDisappear: () => {
        this.refreshSnapshot();
      }
    })
  }

  /** 半屏选集面板：收藏夹名标题 + 已加载条目列表（滚动到底自动追加下一页） */
  @Builder
  panelList() {
    Column() {
      Text(this.barTitle())
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(theme.textPrimary)
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding(12)
      List({ scroller: this.scroller }) {
        ForEach(this.items, (item: PlaylistEntry, idx: number) => {
          ListItem() {
            Row() {
              Image(this.entryCover(item))
                .width(112)
                .height(63)
                .borderRadius(8)
                .objectFit(ImageFit.Cover)
                .margin({ right: 10 })
              Text(item.title)
                .fontSize(13)
                .fontColor(this.isCurrentEntry(item) ? theme.brandPrimary : theme.textPrimary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(StringUtil.parseSecondToVideoDuration(item.durationSec))
                .fontSize(11)
                .fontColor(this.isCurrentEntry(item) ? theme.brandPrimary : theme.textFaint)
                .margin({ left: 8 })
            }
            .width('100%')
            .padding({ top: 8, bottom: 8 })
            .opacity(item.invalid ? 0.4 : 1)
            .onClick(() => {
              this.onRowTap(item);
            })
          }
        }, (item: PlaylistEntry, idx: number) => `${item.bvid}_${idx}`)
      }
      .width('100%')
      .layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: theme.divider, startMargin: 4, endMargin: 4 })
      .scrollBar(BarState.Off)
      .onReachEnd(() => {
        PlaylistController.getInstance().appendNextPageForPanel(() => {
          this.refreshSnapshot();
        });
      })
    }
    .width('100%')
    .height('100%')
  }

  /** 悬浮条/面板标题（空串回退「收藏夹」） */
  private barTitle(): string {
    return this.folderTitle === '' ? '收藏夹' : this.folderTitle;
  }

  /** 位置指示文案：命中「第 x/共 n 个」，未命中「共 n 个」 */
  private positionText(): string {
    if (this.currentIdx >= 0) {
      return `第 ${this.currentIdx + 1}/共 ${this.totalCount} 个`;
    }
    return `共 ${this.totalCount} 个`;
  }

  /** 是否当前播放条目（按 bvid 匹配） */
  private isCurrentEntry(item: PlaylistEntry): boolean {
    return item.bvid === this.currentBvid;
  }

  /** 条目封面（空串回落默认占位图） */
  private entryCover(item: PlaylistEntry): ResourceStr {
    if (item.cover === '') {
      return $r('app.media.bg_default_show');
    }
    return item.cover;
  }

  /** 打开/收起面板：打开前刷新快照（滚动定位在 bindSheet onAppear 里做，见上） */
  private toggleSheet(): void {
    if (!this.sheetVisible) {
      this.refreshSnapshot();
    }
    this.sheetVisible = !this.sheetVisible;
  }

  /** 面板行点击：失效条目无操作；有效条目回调切歌并收起面板 */
  private onRowTap(item: PlaylistEntry): void {
    if (item.invalid) {
      return;
    }
    this.onEntryTap(item);
    this.sheetVisible = false;
  }

  /** 播放的 bvid 变化（面板点选/自动连播/上一首下一首切歌）即刷新快照，悬浮条位置实时跟随 */
  private onBvidChanged(): void {
    this.refreshSnapshot();
  }

  /** 从 PlaylistController 刷新面板快照（条目/当前下标/总数） */
  private refreshSnapshot(): void {
    let controller: PlaylistController = PlaylistController.getInstance();
    this.items = controller.getEntriesSnapshot();
    this.currentIdx = controller.getCurrentIndex();
    this.totalCount = controller.getTotalCount();
  }
}
