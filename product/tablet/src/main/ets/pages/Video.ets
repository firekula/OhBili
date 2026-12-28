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
import { VideoReply } from '@ohos/common';
import { VideoOverview } from '@ohos/common';
import { WindowManager } from '@ohos/common';
import { theme } from '@ohos/common';
import { BaseVideo, EmptyBaseVideo, EmptyStat, Stat } from '@ohos/common';
import { StringUtil } from '@ohos/common';
import { ReplyCursor, ReplyItem } from '@ohos/common';
import { ReplyDetailView } from '@ohos/common';
import { DataSourceManager } from '@ohos/common';
import { ApiManager } from '@ohos/common';
import { BLog } from '@ohos/common';
import { ArchiveStatResponse } from '@ohos/common';
import { PlayerView } from '@ohos/common';

@Entry
@Component
struct VideoPlayer {
  @State vInfo: BaseVideo = router.getParams()['vInfo']
  @StorageLink('isPortrait') @Watch('onPortraitUpdated') isPortrait: boolean = true;
  @State currentIndex: number = 0;
  @StorageLink('replyCount') @Watch('onCountUpdated') replyCount: number = 0;
  @State tabTitle: ResourceStr[] = [$r('app.string.video_overview'), $r('app.string.video_reply', 0)];
  @StorageLink('replyItem') @Watch('onReplyUpdated') replyItem: ReplyItem = null;
  @State pageState: string = "";
  @State fansCount: number = 0;
  @State archiveCount: number = 0;
  @State isFollowing: Boolean = false;
  @State isLiked: boolean = false;
  @State isCoined: boolean = false;
  @State mReplyFailed: boolean = false;
  @State mReplyLoaded: boolean = false;
  @State mRelatedFailed: boolean = false;
  @State mRelatedLoaded: boolean = false;
  /** 视频原始宽高比：PlayerView 尺寸回调更新，用于计算折叠范围 */
  @State @Watch('onVideoRatioChanged') videoRatio: number = 16 / 9;
  /** 父级 Scroll 当前偏移（0=展开，playerScrollRange=收满） */
  @State headerOffset: number = 0;
  /** 页面内容区宽高（vp） */
  @State pageW: number = 0;
  @State pageH: number = 0;
  /** 播放器全屏态（Player 全局键）：全屏时不做折叠高度约束，交给播放器铺满窗口 */
  @StorageLink('playerFullScreen') playerFullScreen: boolean = false;
  private pageScroller: Scroller = new Scroller();
  /** 父 Scroll 的 onScroll/onDidScroll 在子列表 nestedScroll 驱动时不触发，用 16ms 轮询兜底 */
  private headerPollTimer: number = -1;
  private relatedLatestGen: Map<string, number> = new Map<string, number>();
  private relatedChains: Map<string, Promise<boolean>> = new Map<string, Promise<boolean>>();

  aboutToAppear() {
    this.replyItem = null;
    this.startHeaderPoll();
    if (this.vInfo.stat.reply != undefined) {
      this.replyCount = this.vInfo.stat.reply;
    } else {
      ApiManager.getInstance().requestArchiveStat(this.vInfo.bvid)
        .then((response: ArchiveStatResponse) => {
          if (response.data != null) {
            BLog.i("requestArchiveStat stat: " + JSON.stringify(response.data));
            this.vInfo.stat = response.data;
            this.replyCount = response.data.reply ?? 0;
          }
        });
    }
    // 简介缺失（undefined 或空串）时补齐：历史/稍后再看/收藏等入口经 EmptyBaseVideo
    // 构造，desc 为 ''（非 undefined），仅判 undefined 会漏请求导致简介整块不渲染
    if ((this.vInfo.desc ?? '').trim() === '') {
      ApiManager.getInstance().requestArchiveDesc(this.vInfo.bvid)
        .then((desc: string) => {
          if (desc != null && desc !== '') {
            this.vInfo.desc = desc;
          }
        });
    }
    this.pageState = "aboutToAppear";
    DataSourceManager.setReplyMapSource(this.vInfo.bvid);
    DataSourceManager.setRelatedMapSource(this.vInfo.bvid);
    DataSourceManager.getReplySource(this.vInfo.bvid).setData([]);
    DataSourceManager.getRelatedSource(this.vInfo.bvid).setData([
    EmptyBaseVideo("VideoInfoView"),
    EmptyBaseVideo("VideoTopBar")]);
    this.reloadRelated();
    ApiManager.getInstance().requestUserCardInfo(this.vInfo.owner.mid).then(response => {
      this.fansCount = response.data.follower;
      this.archiveCount = response.data.archive_count;
      this.isFollowing = response.data.following;
    })
    let replyBvid: string = this.vInfo.bvid ?? '';
    ApiManager.getInstance()
      .requestReply(replyBvid, 0, 1, 0)
      .then((cursor: ReplyCursor) => {
        // 失败/风控时 cursor 为 null；精选评论等模式无 all_count，缺失时保留 stat 兜底值
        if (cursor != null && cursor.all_count != undefined) {
          this.replyCount = cursor.all_count;
        }
        this.mReplyLoaded = true;
        this.mReplyFailed = cursor == null;
      })
      .catch((err: Error) => {
        BLog.e("requestReply initial failed: " + err);
        this.mReplyLoaded = true;
        this.mReplyFailed = true;
      });
    this.loadLikeCoinState();
  }

  private reloadRelated(): Promise<boolean> {
    let bvid: string = this.vInfo.bvid ?? '';
    let gen: number = (this.relatedLatestGen.get(bvid) ?? 0) + 1;
    this.relatedLatestGen.set(bvid, gen);
    this.mRelatedLoaded = false;
    this.mRelatedFailed = false;
    let prior: Promise<boolean> | undefined = this.relatedChains.get(bvid);
    let chain: Promise<boolean>;
    if (prior != undefined) {
      chain = prior.then(() => this.fetchRelatedData(bvid, gen), () => this.fetchRelatedData(bvid, gen));
    } else {
      chain = this.fetchRelatedData(bvid, gen);
    }
    this.relatedChains.set(bvid, chain);
    return chain;
  }

  private fetchRelatedData(bvid: string, gen: number): Promise<boolean> {
    if (gen !== (this.relatedLatestGen.get(bvid) ?? 0)) {
      return new Promise<boolean>((resolve) => {
        resolve(false);
      });
    }
    DataSourceManager.getRelatedSource(bvid).setData([
    EmptyBaseVideo("VideoInfoView"),
    EmptyBaseVideo("VideoTopBar")]);
    return ApiManager.getInstance().requestRelated(bvid)
      .then((ok: boolean) => {
        if (gen === (this.relatedLatestGen.get(bvid) ?? 0) && (this.vInfo.bvid ?? '') === bvid) {
          this.mRelatedLoaded = true;
          this.mRelatedFailed = !ok;
        }
        if (gen === (this.relatedLatestGen.get(bvid) ?? 0)) {
          this.relatedChains.delete(bvid);
        }
        return ok;
      })
      .catch((err: Error) => {
        BLog.e("reloadRelated failed: " + err);
        if (gen === (this.relatedLatestGen.get(bvid) ?? 0) && (this.vInfo.bvid ?? '') === bvid) {
          this.mRelatedLoaded = true;
          this.mRelatedFailed = true;
        }
        if (gen === (this.relatedLatestGen.get(bvid) ?? 0)) {
          this.relatedChains.delete(bvid);
        }
        return false;
      });
  }

  /**
   * 加载当前用户对该视频的点赞/投币状态（未登录跳过）；
   * aid 缺失时经 archive/stat 兜底解析
   */
  private loadLikeCoinState(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      return;
    }
    this.resolveAidForState().then((aid: number) => {
      if (aid <= 0) {
        return;
      }
      ApiManager.getInstance().requestHasLike(aid).then((liked: number) => {
        if (liked == 1) {
          this.isLiked = true;
        }
      }).catch(() => {
      });
      ApiManager.getInstance().requestCoinCount(aid).then((count: number) => {
        if (count > 0) {
          this.isCoined = true;
        }
      }).catch(() => {
      });
    }).catch(() => {
    });
  }

  /**
   * 解析视频 aid：BaseVideo.aid 缺失时经 archive/stat 接口兜底获取
   */
  private async resolveAidForState(): Promise<number> {
    if (this.vInfo != null && this.vInfo.aid != null && this.vInfo.aid > 0) {
      return this.vInfo.aid;
    }
    let response = await ApiManager.getInstance().requestArchiveStat(this.vInfo.bvid);
    if (response != null && response.data != null && response.data.aid != null) {
      let aid: number = response.data.aid;
      if (this.vInfo != null) {
        this.vInfo.aid = aid;
      }
      return aid;
    }
    return 0;
  }

  onPageShow() {
    this.pageState = "onPageShow";
    // 叠栈返回恢复本页：重启头部偏移轮询（onPageHide 已停，隐藏页不再空转）
    this.startHeaderPoll();
    AppStorage.SetOrCreate('bvid', this.vInfo.bvid);
  }

  onPageHide() {
    this.pageState = "onPageHide";
    // 被叠栈页面仍常驻：停掉 16ms 轮询，避免隐藏页持续 setState 与耗电
    this.stopHeaderPoll();
  }

  onBackPress() {
    if (this.replyItem != null) {
      this.replyItem = null;
      return true;
    }
  }

  aboutToDisappear() {
    this.pageState = "aboutToDisappear";
    this.stopHeaderPoll();
    DataSourceManager.deleteRelatedMapSource(this.vInfo.bvid);
    DataSourceManager.deleteReplyMapSource(this.vInfo.bvid);
  }

  onPortraitUpdated(propName: string): void {
    BLog.i('IjkPlayer onPortraitUpdated isPortrait:' + this.isPortrait);
    WindowManager.setFullScreen(this.isPortrait);
    this.resetCollapseState();
  }

  /** 视频原始比例变化：折叠范围变化，回到展开态 */
  onVideoRatioChanged(): void {
    this.resetCollapseState();
  }

  private collapsedPlayerH(): number {
    if (this.pageW <= 0 || this.videoRatio <= 0) {
      return 0;
    }
    return this.pageW / Math.max(this.videoRatio, 16 / 9);
  }

  private expandedPlayerH(): number {
    if (this.pageW <= 0 || this.pageH <= 0 || this.videoRatio <= 0) {
      return 0;
    }
    let naturalH: number = this.pageW / this.videoRatio;
    let collapsedH: number = this.collapsedPlayerH();
    let capH: number = Math.max(collapsedH, this.pageH - 96);
    return Math.min(naturalH, capH);
  }

  private playerScrollRange(): number {
    return Math.max(0, this.expandedPlayerH() - this.collapsedPlayerH());
  }

  private tabsBlockH(): number {
    return Math.max(0, this.pageH - this.collapsedPlayerH());
  }

  private currentPlayerH(): number {
    return Math.max(this.collapsedPlayerH(), this.expandedPlayerH() - this.headerOffset);
  }

  private resetCollapseState(): void {
    this.headerOffset = 0;
    try {
      this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    } catch (err) {
    }
  }

  private startHeaderPoll(): void {
    if (this.headerPollTimer >= 0) {
      return;
    }
    this.headerPollTimer = setInterval(() => {
      try {
        let off = this.pageScroller.currentOffset();
        if (off != null) {
          let v: number = Math.min(Math.max(off.yOffset, 0), this.playerScrollRange());
          if (v !== this.headerOffset) {
            this.headerOffset = v;
          }
        }
      } catch (err) {
      }
    }, 16);
  }

  private stopHeaderPoll(): void {
    if (this.headerPollTimer >= 0) {
      clearInterval(this.headerPollTimer);
      this.headerPollTimer = -1;
    }
  }

  onCountUpdated(propName: string): void {
    BLog.i('IjkPlayer onCountUpdated replyCount:' + this.replyCount);
    this.tabTitle[1] = $r('app.string.video_reply', StringUtil.generateCN(this.replyCount));
  }

  onReplyUpdated(propName: string): void {
    BLog.i("ReplyDetailView onReplyUpdated")
    if (this.replyItem == null) {
      DataSourceManager.getReplyDetailSource().setData([])
    }
  }

  @Builder TabBuilder(targetIndex: number) {
    Column() {
      Text(this.tabTitle[targetIndex])
        .fontSize(14)
        .fontColor(this.currentIndex === targetIndex ? '#1698CE' : $r('app.color.tab_inactive'))
        .border({ width: { bottom: this.currentIndex === targetIndex ? 2 : 0 }, color: '#1698CE' })
        .height('100%')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .border({ width: { bottom: 0.5 }, color: $r('app.color.border') })
  }

  build() {
    Column() {
      if (this.isPortrait) {
        Stack({ alignContent: Alignment.TopStart }) {
          // 父级 Scroll：占位 + Tabs；视频覆盖层高度由 Scroll 偏移连续驱动
          Scroll(this.pageScroller) {
            Column() {
              Blank()
                .width('100%')
                .height(this.expandedPlayerH())
              Column() {
                Tabs({ index: this.currentIndex }) {
                  TabContent() {
                    VideoOverview({ vInfo: $vInfo, isFollowing: $isFollowing, fansCount: $fansCount, archiveCount: $archiveCount, isLiked: $isLiked, isCoined: $isCoined,
                      headerExpanded: this.headerOffset <= 0,
                      mRelatedFailed: $mRelatedFailed, mRelatedLoaded: $mRelatedLoaded,
                      onReloadRelated: () => this.reloadRelated() })
                  }
                  .tabBar(this.TabBuilder(0))

                  TabContent() {
                    VideoReply({ vInfo: $vInfo, headerExpanded: this.headerOffset <= 0,
                      mReplyFailed: $mReplyFailed, mReplyLoaded: $mReplyLoaded })
                  }
                  .tabBar(this.TabBuilder(1))
                }.barHeight(40).onChange((index) => {
                  if (this.replyItem == null) {
                    BLog.i("onChange: " + index);
                    this.currentIndex = index
                  }
                })
                .width('100%')
                .height('100%')
              }
              .width('100%')
              .height(this.tabsBlockH())
            }
            .width('100%')
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .enableScrollInteraction(this.replyItem == null)

          // 评论详情覆盖在 Tabs 之上：Tabs/VideoReply 始终挂载，
          // 返回评论区时 LazyForEach 与 Scroller 位置不丢失（不再回到顶部）
          if (this.replyItem != null) {
            Column() {
              Blank().height(this.currentPlayerH())
              Column() {
                ReplyDetailView({ vInfo: this.vInfo })
              }
              .width('100%')
              .layoutWeight(1)
            }
            .width('100%')
            .height('100%')
            .backgroundColor(theme.pageBg)
          }

          PlayerView({ cid: this.vInfo.cid, bvid: this.vInfo.bvid, pageState: $pageState,
            aid: this.vInfo.aid ?? 0,
            videoTitle: this.vInfo.title ?? '', videoCover: this.vInfo.pic ?? '',
            videoUpName: this.vInfo.owner?.name ?? '',
            displayHeight: this.currentPlayerH(),
            onVideoRatioChange: (ratio: number) => {
              if (ratio > 0) {
                this.videoRatio = ratio;
              }
            } })
            .width('100%')
            // 全屏（竖屏视频免旋转全屏）时解除折叠高度约束：否则播放器被裁到视频高度
            .height(this.playerFullScreen ? '100%' : this.currentPlayerH())
        }
        .width('100%')
        .height('100%')
        .onAreaChange((oldArea: Area, newArea: Area) => {
          if (typeof newArea.width === 'number') {
            this.pageW = newArea.width;
          }
          if (typeof newArea.height === 'number') {
            this.pageH = newArea.height;
          }
        })
      } else {
        PlayerView({ cid: this.vInfo.cid, bvid: this.vInfo.bvid, pageState: $pageState,
          aid: this.vInfo.aid ?? 0,
          videoTitle: this.vInfo.title ?? '', videoCover: this.vInfo.pic ?? '',
          videoUpName: this.vInfo.owner?.name ?? '' })
      }
    }
    .width('100%').height('100%')    .ignoreLayoutSafeArea(this.playerFullScreen ? [LayoutSafeAreaType.SYSTEM] : [],
      this.playerFullScreen ? [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM] : [])

  }
}
