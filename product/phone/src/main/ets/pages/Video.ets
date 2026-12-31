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
import { ThemeUtil } from '@ohos/common';
import { BaseVideo, EmptyBaseVideo, EmptyStat, Stat } from '@ohos/common';
import { StringUtil } from '@ohos/common';
import { ReplyCursor, ReplyItem } from '@ohos/common';
import { ReplyDetailView } from '@ohos/common';
import { DataSourceManager } from '@ohos/common';
import { HistoryLocalStore, LocalHistoryEntry } from '@ohos/common';
import { PlayerV2Info } from '@ohos/common';
import { ApiManager } from '@ohos/common';
import { BLog } from '@ohos/common';
import { ArchiveStatResponse } from '@ohos/common';
import { PlayerView, SwitchRequest } from '@ohos/common';
import { SlideTabBar } from '@ohos/common';
import { theme } from '@ohos/common';
import { PlaylistController } from '@ohos/common';
import { FavPlaylistBar } from '@ohos/common';
import { AdvanceResult, PlaylistEntry } from '@ohos/common';
import { ViewData, UgcSeason, UgcSeasonEpisode } from '@ohos/common';

/** 续播合成结果：resumed=命中续播进度；「已从上次位置继续播放」toast 由调用方确认提交后再提示 */
interface ResumeDecision {
  startAt: number;
  resumed: boolean;
}

@Entry
@Component
struct VideoPlayer {
  @State vInfo: BaseVideo = router.getParams()['vInfo']
  /** 续播起始秒数（历史记录跳入时传入，0=从头播） */
  private startAt: number = router.getParams()['startAt'] ?? 0;
  /** 本地视频文件绝对路径（离线缓存跳入时传入，空=在线播放） */
  private localPath: string = router.getParams()['localPath'] ?? '';
  @StorageLink('isPortrait') isPortrait: boolean = true;
  @State currentIndex: number = 0;
  /** 跟手进度（槽位单位）：Tabs onGestureSwipe 逐帧更新，透传给 SlideTabBar 下划线 */
  @State swipeProgress: number = 0;
  /** 切换动画目标下标：松手吸附/回弹期间透传给 SlideTabBar，-1=无 */
  @State pendingIndex: number = -1;
  /** Tabs 内容区宽度（vp），onAreaChange 缓存，用于归一化跟手进度 */
  @State tabsWidth: number = 0;
  @StorageLink('replyCount') @Watch('onCountUpdated') replyCount: number = 0;
  @State tabTitle: ResourceStr[] = [$r('app.string.video_overview'), $r('app.string.video_reply', 0)];
  @StorageLink('replyItem') @Watch('onReplyUpdated') replyItem: ReplyItem | null = null;
  @StorageLink('playerFullScreen') playerFullScreen: boolean = false;
  @StorageLink('playerLocked') playerLocked: boolean = false;
  @State pageState: string = "";
  /** 续播检查完成（或无需检查）后才创建 PlayerView：其 startAt 为构造时拷贝，异步合成的续播进度需延后创建传入 */
  @State resumeChecked: boolean = false;
  @State fansCount: number = 0;
  @State archiveCount: number = 0;
  @State isFollowing: Boolean = false;
  @State isLiked: boolean = false;
  @State isCoined: boolean = false;
  @State mReplyFailed: boolean = false;
  @State mReplyLoaded: boolean = false;
  @State mRelatedFailed: boolean = false;
  @State mRelatedLoaded: boolean = false;
  /** 本页是否绑定播放会话（aboutToAppear 判定 + 点选集建立会话后置位；@State 经 @Prop 链驱动
    * prev/next 按钮显隐随会话建立更新；相关视频叠新页不接管会话） */
  @State sessionActive: boolean = false;
  /** 收藏夹会话绑定（悬浮选集条显隐；aboutToAppear 判定：会话当前条目即本页视频且为收藏夹会话；
    * 合集会话/无会话为 false，点合集选集替换会话后置 false——审查重点②悬浮条不得残留） */
  @State favSession: boolean = false;
  /** 页内切歌请求快照：每次切歌整体替换，经 @Prop @Watch 驱动 PlayerView 换源。
   * 单对象原子同步：一次赋值携带全部切歌字段，规避多 @Prop 分批同步时
   * @Watch 读到未同步旧值导致 cid=0 走错链路的时序缺陷（P0 卡 loading） */
  @State switchRequest: SwitchRequest = new SwitchRequest('', 0, 0, 0, '', '', '');
  /** 切歌执行中（防重入，兼防 prev/next 连点叠加切歌请求） */
  private switching: boolean = false;
  /** 连续切歌解析失败计数（≥3 停止连播） */
  private switchFailChain: number = 0;
  /** 视频合集（view 响应 ugc_season，无合集为 null） */
  @State season: UgcSeason | null = null;
  /** 视频原始宽高比：PlayerView 尺寸回调更新，用于计算折叠范围 */
  @State @Watch('onVideoRatioChanged') videoRatio: number = 16 / 9;
  /** 父级 Scroll 当前偏移（0=展开，playerScrollRange=收满） */
  @State headerOffset: number = 0;
  /** 页面内容区宽高（vp） */
  @State pageW: number = 0;
  @State pageH: number = 0;
  private pageScroller: Scroller = new Scroller();
  /** 父 Scroll 的 onScroll/onDidScroll 在子列表 nestedScroll 驱动时不触发，用 16ms 轮询兜底 */
  private headerPollTimer: number = -1;
  private relatedLatestGen: Map<string, number> = new Map<string, number>();
  private relatedChains: Map<string, Promise<boolean>> = new Map<string, Promise<boolean>>();

  aboutToAppear() {
    // 全屏态推入的视频页（关联视频在横屏全屏下顶入）保持横屏窗口不回竖；
    // 非全屏进入则启用跟随系统自动旋转：传感器转屏 → 窗口旋转 →
    // PlayerView.onWindowSizeChange 自动进/退全屏（原 lockPortrait 导致旋转无响应）
    if (!this.playerFullScreen) {
      WindowManager.enableSensorRotation();
    }
    // 叠栈计数：仅最后一个视频页销毁时才恢复系统栏，避免上层视频页返回时破坏下层播放状态
    let cnt: number = AppStorage.get<number>('videoPageCount') ?? 0;
    AppStorage.setOrCreate('videoPageCount', cnt + 1);
    // 会话绑定判定：进入时控制器当前条目即本页视频 → 本页接管连播
    // （一次性求值：相关视频叠新页 currentBvid 不匹配，天然不接管原会话）
    this.sessionActive = PlaylistController.getInstance().currentBvid() === this.vInfo.bvid;
    // 收藏夹会话判定：接管连播且会话来源为收藏夹时显示悬浮选集条（合集/无会话不显示）
    this.favSession = this.sessionActive && PlaylistController.getInstance().sessionFavMediaId() >= 0;
    this.pageState = "aboutToAppear";
    this.startHeaderPoll();
    // 任意入口续播：异步合成 startAt（云端/本地），完成前置位 resumeChecked 再创建 PlayerView
    this.composeResumeStart();
    this.loadVideoData();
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

  /**
   * 当前视频数据装载（aboutToAppear 与页内切歌共用，以 this.vInfo 为输入）：
   * stat/desc 缺失补齐、reply/related 数据源重建与首拉、UP 主卡片、点赞投币态，
   * 并请求视频完整详情（view 接口）取合集（ugc_season）与 stat/desc 兜底（不覆盖已有值）。
   */
  private loadVideoData(): void {
    this.replyItem = null;
    this.mReplyLoaded = false;
    this.mReplyFailed = false;
    this.mRelatedLoaded = false;
    this.mRelatedFailed = false;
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
    if (this.isDescMissing()) {
      let descBvid: string = this.vInfo.bvid ?? '';
      ApiManager.getInstance().requestArchiveDesc(descBvid)
        .then((desc: string) => {
          // 切歌/异步竞态防护：仅当当前视频仍是发起请求的视频且返回非空时落库
          if (desc != null && desc !== '' && (this.vInfo.bvid ?? '') === descBvid) {
            this.vInfo.desc = desc;
          }
        });
    }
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
        if ((this.vInfo.bvid ?? '') !== replyBvid) {
          return;
        }
        // 评论接口失败/被风控时 cursor 为 null，需判空避免未处理异常；
        // 精选评论等模式 cursor 不返回 all_count，缺失时保留 stat 兜底值
        if (cursor != null && cursor.all_count != undefined) {
          this.replyCount = cursor.all_count;
        }
        this.mReplyLoaded = true;
        this.mReplyFailed = cursor == null;
      })
      .catch((err: Error) => {
        BLog.e("requestReply initial failed: " + err);
        if ((this.vInfo.bvid ?? '') !== replyBvid) {
          return;
        }
        this.mReplyLoaded = true;
        this.mReplyFailed = true;
      });
    this.loadLikeCoinState();
    // 视频完整详情：合集信息与 stat/desc 兜底（不覆盖已有值）
    let viewBvid: string = this.vInfo.bvid ?? '';
    ApiManager.getInstance().requestVideoView(viewBvid)
      .then((data: ViewData | null) => {
        if (data == null || (this.vInfo.bvid ?? '') !== viewBvid) {
          // 切歌竞态：响应回来时当前视频已切换，丢弃旧响应避免合集/简介串台
          return;
        }
        this.season = data.ugc_season ?? null;
        let curStat: Stat | undefined = this.vInfo.stat;
        if (data.stat != null && (curStat == null || curStat.reply == undefined)) {
          this.vInfo.stat = data.stat;
          this.replyCount = data.stat.reply ?? 0;
        } else if (data.stat != null && curStat != null && this.isStatPlaceholder(curStat)) {
          // 收藏/历史等入口的 vInfo 由 EmptyStat 起底（like/coin/favorite/share 恒为 0），
          // 需用 view 完整 stat 回填互动计数；已有真实计数时不覆盖，评论数不被低值回落
          this.vInfo.stat = data.stat;
          if (this.replyCount <= 0) {
            this.replyCount = data.stat.reply ?? 0;
          }
        }
        if (this.isDescMissing() && data.desc != undefined && data.desc !== '') {
          this.vInfo.desc = data.desc;
        }
      });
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

  /** 简介缺失判定：undefined 与空串均视为缺失（部分入口以 '' 起底） */
  private isDescMissing(): boolean {
    let desc: string = this.vInfo.desc ?? '';
    return desc.trim() === '';
  }

  /** 互动计数占位判定：四项均为 0 视为 EmptyStat 起底，需由 view stat 回填 */
  private isStatPlaceholder(stat: Stat): boolean {
    return (stat.like ?? 0) === 0 && (stat.coin ?? 0) === 0
      && (stat.favorite ?? 0) === 0 && (stat.share ?? 0) === 0;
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

  /**
   * 任意入口续播合成：历史页/离线跳入已带 startAt/localPath、cid 无效入口保守跳过，
   * 以上情形直接放行创建播放器（行为与既往一致）；其余入口合成逻辑见 resolveResumeStart。
   * PlayerView 的 startAt 为构造时拷贝（异步更新不传播），故检查完成后置位
   * resumeChecked 再创建 PlayerView，而非先创建再改属性。
   */
  private async composeResumeStart(): Promise<void> {
    if (this.startAt > 0 || this.localPath !== '' || this.vInfo.cid <= 0) {
      this.resumeChecked = true;
      return;
    }
    let bvid: string = this.vInfo.bvid ?? '';
    let cid: number = this.vInfo.cid;
    let durationSec: number = this.parseDurationSec(this.vInfo.duration);
    let decision: ResumeDecision = await this.resolveResumeStart(bvid, cid, durationSec);
    if (decision.resumed) {
      this.showToast('已从上次位置继续播放');
      this.startAt = decision.startAt;
    }
    this.resumeChecked = true;
  }

  /**
   * 续播进度合成（初始进入与页内切歌共用）：
   * 登录态查云端 last_play（x/player/wbi/v2），未登录或接口失败回落本地历史
   * （HistoryLocalStore）；进度 >5s 且未看完（片尾 30s 内）时返回进度秒数（resumed=true），
   * 否则返回 0（从头播）。不在此处 toast：切歌路径需提交点校验通过后再提示，
   * 避免被放弃的切歌遗留「已从上次位置继续播放」假提示。异常吞并为 0。
   */
  private async resolveResumeStart(bvid: string, cid: number, durationSec: number): Promise<ResumeDecision> {
    try {
      let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
      if (loggedIn) {
        let info: PlayerV2Info | null = await ApiManager.getInstance().requestLastPlay(bvid, cid);
        if (info != null) {
          // 云端成功：仅按云端阈值判定，不回落本地（登录态下云端 last_play 为权威进度）；
          // 已看完（片尾 30s 内）跳过续播从头播、不提示（实测 B 站不清空完播进度，
          // 直接续播会 seek 到片尾立即播完）
          if (info.lastPlayTime > 5 && (info.lastPlayCid == cid || info.lastPlayCid == 0)
            && !this.isWatchedToEnd(info.lastPlayTime, durationSec)) {
            let hit: ResumeDecision = { startAt: info.lastPlayTime, resumed: true };
            return hit;
          }
          return this.buildNoResume();
        }
        // 云端接口失败：本地历史兜底
      }
      let entry: LocalHistoryEntry | null = await HistoryLocalStore.get(bvid);
      if (entry != null && entry.progress > 5 && entry.cid == cid
        && !this.isWatchedToEnd(entry.progress, durationSec)) {
        let hit: ResumeDecision = { startAt: entry.progress, resumed: true };
        return hit;
      }
    } catch (err) {
      BLog.w("resolveResumeStart err=" + err);
    }
    return this.buildNoResume();
  }

  private buildNoResume(): ResumeDecision {
    let miss: ResumeDecision = { startAt: 0, resumed: false };
    return miss;
  }

  /**
   * 完播判定：续播进度落在片尾 30s 内（或超过片长）视为已看完。
   * 实测（2026-11-30 模拟器）：B 站对完播条目不清空 last_play_time（返回片长毫秒值）、
   * 本地 HistoryLocalStore 亦保留片尾钳制值，直接续播会 seek 到片尾立即播完；
   * 时长不可得（0/无法解析）时不过滤，保持正常续播
   */
  private isWatchedToEnd(startAt: number, durationSec: number): boolean {
    if (durationSec <= 0) {
      return false;
    }
    return startAt >= durationSec - 30;
  }

  /**
   * 解析视频总时长（秒）：BaseVideo.duration 为 string | number——
   * 数字（秒，推荐/热门等主流接口）直接取值；"mm:ss"/"h:mm:ss" 字符串
   * （历史/稍后再看/收藏经 parseSecondToVideoDuration 格式化、搜索接口原样）解析为秒；
   * 无法解析返回 0
   */
  private parseDurationSec(raw: string | number): number {
    if (typeof raw === 'number') {
      return raw > 0 ? raw : 0;
    }
    let text: string = (raw ?? '').trim();
    if (text === '') {
      return 0;
    }
    let parts: string[] = text.split(':');
    if (parts.length === 1) {
      let sec: number = Number.parseInt(parts[0]);
      return Number.isNaN(sec) ? 0 : (sec > 0 ? sec : 0);
    }
    let total: number = 0;
    for (let i = 0; i < parts.length; i++) {
      let v: number = Number.parseInt(parts[i]);
      if (Number.isNaN(v) || v < 0) {
        return 0;
      }
      total = total * 60 + v;
    }
    return total > 0 ? total : 0;
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  /**
   * 页内切歌：解析目标视频详情（view 接口）→ 续播合成 → 构造新 vInfo →
   * 清理旧评论/相关数据源 → 重置互动状态并经 loadVideoData 重拉 →
   * 经 switchSeq 驱动 PlayerView 换源（不换页面、栈不增长）。
   * 失败链保护：单次解析失败 toast 后 advanceAuto 取下一条继续尝试，
   * 连续 3 次失败停止连播（toast「连播已停止」+ endSession）。
   * switching 防重入（快速连点/连播叠请求）。
   */
  private async switchToEntry(entry: PlaylistEntry): Promise<void> {
    if (this.switching) {
      return;
    }
    this.switching = true;
    try {
      let target: PlaylistEntry = entry;
      let data: ViewData | null = await ApiManager.getInstance().requestVideoView(target.bvid);
      while (data == null) {
        this.switchFailChain++;
        if (this.switchFailChain >= 3) {
          this.showToast('连播已停止');
          PlaylistController.getInstance().endSession();
          // 会话终止：悬浮选集条随之隐藏（残留快照已无意义）
          this.favSession = false;
          return;
        }
        this.showToast('视频信息获取失败');
        let next: AdvanceResult = PlaylistController.getInstance().advanceAuto();
        if (next.skippedInvalid > 0) {
          this.showToast(`已跳过 ${next.skippedInvalid} 个失效视频`);
        }
        if (next.entry == null) {
          return;
        }
        target = next.entry;
        data = await ApiManager.getInstance().requestVideoView(target.bvid);
      }
      this.switchFailChain = 0;
      let bvid: string = target.bvid;
      let cid: number = data.cid ?? 0;
      let aid: number = data.aid ?? 0;
      let durationSec: number = data.duration ?? 0;
      // 切歌续播合成（云端/本地，已看完不续播）；续播 toast 延后到提交点校验通过后，
      // 避免被放弃的切歌遗留「已从上次位置继续播放」假提示
      let resume: ResumeDecision = await this.resolveResumeStart(bvid, cid, durationSec);
      // 提交点校验：await 期间控制器已指向其他条目（手动切歌被 switching 吞掉但 advanceManual
      // 已生效）或会话已结束时，放弃本次提交，避免"播放 A、控制器指向 B"的静默失步
      if (PlaylistController.getInstance().currentBvid() !== bvid) {
        return;
      }
      if (resume.resumed) {
        this.showToast('已从上次位置继续播放');
      }
      let startAt: number = resume.startAt;
      // 构造新视频信息（view 响应字段照填，EmptyBaseVideo 起底）
      let video: BaseVideo = EmptyBaseVideo(bvid);
      video.title = data.title ?? '';
      video.pic = data.pic ?? '';
      video.desc = data.desc ?? '';
      video.duration = durationSec;
      video.cid = cid;
      video.aid = aid;
      if (data.owner != null) {
        video.owner = data.owner;
      }
      if (data.stat != null) {
        video.stat = data.stat;
      }
      // 清理旧视频评论/相关数据源（新源由 loadVideoData 重建）
      DataSourceManager.deleteRelatedMapSource(this.vInfo.bvid ?? '');
      DataSourceManager.deleteReplyMapSource(this.vInfo.bvid ?? '');
      // 切换视频信息与合集
      this.vInfo = video;
      this.season = data.ugc_season ?? null;
      this.resetCollapseState();
      // 评论列表数据源键跟随（VideoReply 经 AppStorage 'bvid' 绑定评论源）
      AppStorage.setOrCreate('bvid', bvid);
      // 重置互动状态与页内子页
      this.isLiked = false;
      this.isCoined = false;
      this.replyItem = null;
      this.currentIndex = 0;
      // 重拉评论/相关/UP 主卡片/点赞投币态
      this.loadVideoData();
      // 驱动播放器页内换源：单对象快照原子提交，@Watch 一次读到全部新值
      this.switchRequest = new SwitchRequest(bvid, cid, startAt, aid, data.title ?? '',
        data.pic ?? '', data.owner?.name ?? '');
    } finally {
      this.switching = false;
    }
  }

  /**
   * 合集选集点击（单会话设计）：目标集非当前播放集时以合集替换现有播放会话
   * （startSeasonSession，收藏夹会话被替换为合集会话——规格已定）并页内切集；
   * 已是当前集仅 toast 无操作（不切会话）。会话切换后同步置 sessionActive，
   * 使后续 DONE 连播生效（onPlayFinished 以 sessionActive 为闸），
   * 并经 @State→@Prop 链驱动 prev/next 按钮显隐随会话建立而更新。
   */
  private onSeasonEpisodeTap(ep: UgcSeasonEpisode): void {
    // 切歌执行中：忽略选集点击，避免控制器先被替换而在飞切歌提交点校验放弃（静默跳集/停播）
    if (this.switching) {
      return;
    }
    let season: UgcSeason | null = this.season;
    if (season == null) {
      return;
    }
    let targetBvid: string = ep.bvid ?? '';
    if (targetBvid === '') {
      return;
    }
    if (targetBvid === (this.vInfo.bvid ?? '')) {
      this.showToast('当前正在播放');
      return;
    }
    if (!PlaylistController.getInstance().startSeasonSession(season, targetBvid)) {
      this.showToast('合集播放启动失败');
      return;
    }
    this.sessionActive = true;
    // 合集会话替换收藏夹会话：悬浮选集条随之隐藏（不得残留可点——审查重点②）
    this.favSession = false;
    let entry: PlaylistEntry = new PlaylistEntry();
    entry.bvid = targetBvid;
    entry.title = ep.title ?? '';
    entry.cover = ep.arc?.pic ?? ep.cover ?? '';
    entry.aid = ep.aid ?? 0;
    entry.cid = ep.cid ?? 0;
    entry.durationSec = ep.arc?.duration ?? ep.duration ?? 0;
    entry.invalid = false;
    this.switchToEntry(entry);
  }

  /**
   * 选集面板点选（收藏夹会话内页内切歌）：jumpToBvid 将会话游标移到目标条目
   * （不重排条目、不动排序）后走既有 switchToEntry 单对象快照链路；
   * 切歌执行中忽略；已是当前视频仅 toast 无操作；定位失败（条目已不在会话）toast 提示。
   */
  private onPanelEntryTap(entry: PlaylistEntry): void {
    if (this.switching) {
      return;
    }
    if (entry.bvid === (this.vInfo.bvid ?? '')) {
      this.showToast('当前正在播放');
      return;
    }
    if (!PlaylistController.getInstance().jumpToBvid(entry.bvid)) {
      this.showToast('选集定位失败');
      return;
    }
    // 不可变副本：面板快照引用与控制器共享，切歌异步期间隔离外部变更
    let target: PlaylistEntry = new PlaylistEntry();
    target.bvid = entry.bvid;
    target.title = entry.title;
    target.cover = entry.cover;
    target.aid = entry.aid;
    target.cid = entry.cid;
    target.durationSec = entry.durationSec;
    target.invalid = entry.invalid;
    this.switchToEntry(target);
  }

  onPageShow() {
    this.pageState = "onPageShow";
    // 叠栈返回恢复本页：重启头部偏移轮询（onPageHide 已停，隐藏页不再空转）
    this.startHeaderPoll();
    AppStorage.SetOrCreate('bvid', this.vInfo.bvid);
    // 多视频页叠栈时 replyCount 为全局共享键，回到本页时以本页数据恢复，
    // 避免 A 页评论数显示成 B 页的（仅恢复计数显示；评论列表换绑由 VideoReply 的
    // vInfo @Watch 机制处理，replyCount 变化不驱动列表重建绑定）
    if (this.vInfo.stat.reply != undefined) {
      this.replyCount = this.vInfo.stat.reply;
    }
  }

  onPageHide() {
    this.pageState = "onPageHide";
    // 被叠栈页面仍常驻：停掉 16ms 轮询，避免隐藏页持续 setState 与耗电
    this.stopHeaderPoll();
  }

  onBackPress() {
    if (AppStorage.get<boolean>('playerSidePanelVisible') === true) {
      AppStorage.setOrCreate('playerSidePanelVisible', false);
      return true;
    }
    // 锁定态屏蔽返回键
    if (this.playerLocked) {
      return true;
    }
    // 全屏态先退全屏（与 PlayerView.exitFullScreen 逻辑一致）：
    // 横屏全屏旋转窗口回竖屏（布局由 windowSizeChange 跟随恢复）；
    // 竖屏视频全屏（B站样式，窗口未旋转）动画收起，结束后恢复系统栏
    if (this.playerFullScreen) {
      if (!this.isPortrait) {
        WindowManager.rotateWindowPortrait();
      } else {
        this.getUIContext().animateTo({
          duration: 300,
          curve: Curve.EaseOut,
          onFinish: () => {
            WindowManager.setFullScreen(true);
          }
        }, () => {
          this.playerFullScreen = false;
        });
      }
      return true;
    }
    if (this.replyItem != null) {
      this.replyItem = null;
      return true;
    }
  }

  aboutToDisappear() {
    this.pageState = "aboutToDisappear";
    this.stopHeaderPoll();
    // 叠栈计数：仅最后一个视频页销毁时恢复系统栏与竖屏锁定
    let cnt: number = AppStorage.get<number>('videoPageCount') ?? 1;
    AppStorage.setOrCreate('videoPageCount', cnt - 1);
    if (cnt - 1 <= 0) {
      // 离开视频页栈兜底恢复系统栏与竖屏锁定（全屏状态下页面直接销毁的场景）
      WindowManager.setFullScreen(true);
      ThemeUtil.applyThemeBars();
      // 无条件锁回竖屏：自动旋转模式下窗口可能停留在任意方向
      WindowManager.lockPortrait();
      this.isPortrait = true;
    }
    DataSourceManager.deleteRelatedMapSource(this.vInfo.bvid);
    DataSourceManager.deleteReplyMapSource(this.vInfo.bvid);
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

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Stack({ alignContent: Alignment.TopStart }) {
          // 父级 Scroll：占位 + Tabs；视频覆盖层高度由 Scroll 偏移连续驱动
          Scroll(this.pageScroller) {
            Column() {
              Blank()
                .width('100%')
                .height(this.expandedPlayerH())
              Column() {
                SlideTabBar({
                  tabTitles: this.tabTitle,
                  currentIndex: $currentIndex,
                  swipeProgress: this.swipeProgress,
                  pendingIndex: this.pendingIndex,
                  titleFontSize: 14,
                  barHeightVp: 40
                })
                Tabs({ index: this.currentIndex }) {
                  TabContent() {
                    VideoOverview({ vInfo: $vInfo, isFollowing: $isFollowing, fansCount: $fansCount,
                      archiveCount: $archiveCount, isLiked: $isLiked, isCoined: $isCoined,
                      season: this.season, headerExpanded: this.headerOffset <= 0,
                      mRelatedFailed: $mRelatedFailed, mRelatedLoaded: $mRelatedLoaded,
                      onReloadRelated: () => this.reloadRelated(),
                      onSeasonEpisodeTap: (ep: UgcSeasonEpisode) => {
                        this.onSeasonEpisodeTap(ep);
                      } })
                  }

                  TabContent() {
                    VideoReply({ vInfo: $vInfo, headerExpanded: this.headerOffset <= 0,
                      mReplyFailed: $mReplyFailed, mReplyLoaded: $mReplyLoaded })
                  }
                }.barHeight(0).onChange((index) => {
                  if (this.replyItem == null) {
                    BLog.i("onChange: " + index);
                    this.currentIndex = index
                  }
                }).layoutWeight(1)
                .onAreaChange((oldArea: Area, newArea: Area) => {
                  if (typeof newArea.width === 'number') {
                    this.tabsWidth = newArea.width;
                  }
                })
                .onGestureSwipe((index: number, event: TabsAnimationEvent) => {
                  if (this.tabsWidth > 0) {
                    this.swipeProgress = -event.currentOffset / this.tabsWidth;
                  }
                })
                .onAnimationStart((index: number, targetIndex: number, event: TabsAnimationEvent) => {
                  // 先设目标再清跟手：取消回弹时 targetIndex === index，下划线从拖拽位置动画返回
                  this.pendingIndex = targetIndex;
                  this.swipeProgress = 0;
                })
                .onAnimationEnd((index: number, event: TabsAnimationEvent) => {
                  this.pendingIndex = -1;
                  this.swipeProgress = 0;
                })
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
          .visibility(this.playerFullScreen ? Visibility.Hidden : Visibility.Visible)

          // 评论详情覆盖在 Tabs 之上：Tabs/VideoReply 始终挂载，返回时滚动位置不丢
          if (!this.playerFullScreen && this.replyItem != null) {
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

          if (this.resumeChecked) {
            PlayerView({ cid: this.vInfo.cid, bvid: this.vInfo.bvid, pageState: $pageState,
              startAt: this.startAt, localPath: this.localPath, videoTitle: this.vInfo.title ?? '',
              videoCover: this.vInfo.pic ?? '', videoUpName: this.vInfo.owner?.name ?? '',
              aid: this.vInfo.aid ?? 0,
              playlistActive: this.sessionActive,
              rotationPolicyEnabled: true,
              switchRequest: this.switchRequest,
              displayHeight: this.playerFullScreen ? 0 : this.currentPlayerH(),
              onVideoRatioChange: (ratio: number) => {
                if (ratio > 0) {
                  this.videoRatio = ratio;
                }
              },
              onPlayFinished: (): boolean => {
                if (this.switching) {
                  // 切歌执行中迟到的播完事件：由在飞切歌接管（保持长时任务），不再推进控制器
                  return true;
                }
                if (!this.sessionActive) {
                  return false;
                }
                let r: AdvanceResult = PlaylistController.getInstance().advanceAuto();
                if (r.skippedInvalid > 0) {
                  this.showToast(`已跳过 ${r.skippedInvalid} 个失效视频`);
                }
                if (r.entry == null) {
                  return false;
                }
                this.switchToEntry(r.entry);
                return true;
              },
              onPrevTrack: (): void => {
                if (this.switching) {
                  return;
                }
                if (!this.sessionActive) {
                  return;
                }
                let r: AdvanceResult = PlaylistController.getInstance().advanceManual(-1);
                if (r.skippedInvalid > 0) {
                  this.showToast(`已跳过 ${r.skippedInvalid} 个失效视频`);
                }
                if (r.entry != null) {
                  this.switchToEntry(r.entry);
                }
              },
              onNextTrack: (): void => {
                if (this.switching) {
                  return;
                }
                if (!this.sessionActive) {
                  return;
                }
                let r: AdvanceResult = PlaylistController.getInstance().advanceManual(1);
                if (r.skippedInvalid > 0) {
                  this.showToast(`已跳过 ${r.skippedInvalid} 个失效视频`);
                }
                if (r.entry != null) {
                  this.switchToEntry(r.entry);
                }
              },
              onBackNavigate: (): void => {
                router.back();
              } })
          } else {
            // 续播检查期间占位：尺寸/底色与 PlayerView 根节点一致，避免检查完成后布局跳动
            Column() {
            }
            .width('100%')
            .aspectRatio(16 / 9)
            .backgroundColor(theme.playerBg)
          }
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
      }
      .width('100%').height('100%')
      // 评论区底部安全区延伸：VideoReply 位于 Scroll/Tabs 内会被裁剪，页面层补 surface 底色
      if (!this.playerFullScreen && this.currentIndex === 1) {
        Row()
          .width('100%')
          .height(1)
          .background(theme.surface)
          .hitTestBehavior(HitTestMode.None)
      }
      // 收藏夹会话悬浮选集条：竖屏非全屏时悬浮于 Tabs 内容之上（Stack 底部对齐，
      // 底部避让导航条；全屏/合集会话/无会话不渲染——审查重点②）
      if (this.favSession && this.isPortrait && !this.playerFullScreen) {
        FavPlaylistBar({
          folderTitle: PlaylistController.getInstance().sessionFolderTitle(),
          currentBvid: this.vInfo.bvid ?? '',
          onEntryTap: (entry: PlaylistEntry) => {
            this.onPanelEntryTap(entry);
          }
        }).margin({ left: 12, right: 12 })
      }
    }
    .width('100%').height('100%')    .ignoreLayoutSafeArea(this.playerFullScreen ? [LayoutSafeAreaType.SYSTEM] : [],
      this.playerFullScreen ? [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM] : [])

  }
}
