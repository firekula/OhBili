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

import prompt from '@ohos.prompt';
import router from '@ohos.router';
import window from '@ohos.window';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { WantAgent, wantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { IPlayer } from '../../player/IPlayer';
import { AvPlayer } from '../../player/AvPlayer';
import { IjkPlayer } from '../../player/IjkPlayer';
import { IPlayStatus } from '../../player/IPlayStatus';
import { BufferingKind, BufferingUpdateCallback } from '../../player/IPlayerCallback';
import { LocalDashServer } from '../../player/LocalDashServer';
import {
  GestureGuardParams,
  resolveGestureGuardParams,
  isEdgeBlocked,
  isContactBlocked,
  isDoubleTapTooFar,
  MISTOUCH_GUARD_KEY
} from './MistouchGuard';
import { DashMpdBuilder, DashMpdOptions } from '../../player/DashMpdBuilder';
import { media } from '@kit.MediaKit';
import { audio, AVVolumePanel, AVVolumePanelParameter } from '@kit.AudioKit';
import { connection, http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';

import {
  DanmakuView,
  IDanmakus,
  DanmakuContext,
  Proxy,
  BaseDanmaku,
  BaseDanmakuParser,
  DANMAKU_STYLE_STROKEN,
  Callback,
  OnDanmakuClickListener,
  IDanmakuView,
  DanmakuTimer,
  DanmakuUtils
} from '@ohos/danmakuflamemaster'
import display from '@ohos.display';
import deviceInfo from '@ohos.deviceInfo';
import { ProtoSource } from '../../model/proto/ProtoSource';
import { DanmakuParser } from '../../model/proto/DanmakuParser';
import { DanmakuCacheStuffer } from './DanmakuCacheStuffer';
import { PlayerEndPanel } from './PlayerEndPanel';
import { DataSourceManager } from '../../model/DataSourceManager';
import { BaseVideo } from '../../model/response/Response';
import { BLog } from '../../utils/BLog';
import { WindowManager } from '../../utils/WindowManager';
import { ApiManager, PlayUrlRequestResult } from '../../network/ApiManager';
import { PlayUrl, PlayUrlResponse, BiliDash } from '../../model/response/PlayUrlResponse';
import { ApiResponse } from '../../model/response/Response';
import { VideoPartsResponse } from '../../model/response/VideoPartsResponse';
import { SubtitleItem, SubtitleCue } from '../../model/response/PlayerV2Response';
import { ApiConstants } from '../../network/ApiConstants';
import { StringUtil } from '../../utils/StringUtil';
import { ResUtils, DANMAKU_COLOR_OPTIONS } from '../../utils/ResUtils';
import { NavHelper } from '../../utils/NavHelper';
import { HistoryProgressService } from '../../utils/HistoryProgressService';
import { theme } from '../../theme/ThemeManager';
import { PlaylistController } from '../../playlist/PlaylistController';
import { PlayMode, playModeLabel } from '../../playlist/PlaylistTypes';

let PROGRESS_MAX_VALUE: number = 100;
let DANMAKU_TIME: number = 360000;
/** 起播慢提示阈值（ms）：超过该时长未就绪提示"网络较慢" */
const LOAD_SLOW_MS: number = 5000;
/** 起播看门狗阈值（ms）：超时触发 DASH 回退/重试遮罩 */
const LOAD_WATCHDOG_MS: number = 15000;
/** playurl 取流超时（ms）：taskPool 请求可能永不 settle，超时按失败收敛 */
const PLAYURL_TIMEOUT_MS: number = 12000;
/** 字幕语言偏好「未设置」哨兵：@StorageLink 初始化时若 AppStorage 无该键，
 * 会以本地默认值建键，用哨兵区分「用户从未选择」与「用户已关闭（''）」 */
const SUBTITLE_LANG_UNSET: string = '@unset';
/** 字幕 ticker 间隔（ms）：按 250ms 对齐播放进度刷新浮层文本 */
const SUBTITLE_TICKER_INTERVAL: number = 250;
/** 竖向滑动调节亮度/音量的满程距离（vp）：滑动该距离对应 0-100% */
let GESTURE_VPAN_RANGE: number = 350;
/** 阴影渲染样式值：同库内 IDisplayer.DANMAKU_STYLE_SHADOW=1（未从 @ohos/danmakuflamemaster index 导出） */
let DANMAKU_STYLE_SHADOW: number = 1;
// 统一使用系统 AvPlayer：
// 1. ijkplayer 的 HAR 只提供 arm32/arm64 原生库，无 x86_64 版本（模拟器本就不可用）；
// 2. 其 2022 年构建的原生渲染层（libijksdl）在 HarmonyOS 7.0 新 GPU 驱动上
//    创建 EGL 窗口表面失败（hilog: EGL_BAD_MATCH → egl.eglCreateWindowSurface error），
//    真机表现为有声音无画面（全部视频黑屏），HAR 无源码不可修补；
// 3. API 12+ 的 AvPlayer 已支持 MediaSource 携带自定义请求头（B站 CDN 需 UA/Referer），
//    不再需要 ijkplayer 的自带头能力。
let playerType = "AvPlayer";
/** DASH 会话 sid 自增序号：sid = bvid + '-' + 序号，跨 PlayerView 实例进程级唯一 */
let gDashSidSeq: number = 0;

function qnDescriptionFallback(qn: number): string {
  if (qn >= 127) {
    return '8K 超高清';
  }
  if (qn >= 126) {
    return '杜比视界';
  }
  if (qn >= 125) {
    return 'HDR 真彩';
  }
  if (qn >= 120) {
    return '4K 超清';
  }
  if (qn >= 116) {
    return '1080P60';
  }
  if (qn >= 112) {
    return '1080P 高码率';
  }
  if (qn >= 80) {
    return '1080P 高清';
  }
  if (qn >= 74) {
    return '720P60';
  }
  if (qn >= 64) {
    return '720P 高清';
  }
  if (qn >= 32) {
    return '480P 清晰';
  }
  return '360P 流畅';
}

function describeQuality(qn: number, acceptQuality: number[], acceptDesc: string[]): string {
  let idx: number = acceptQuality.indexOf(qn);
  if (idx >= 0 && idx < acceptDesc.length) {
    let desc: string = acceptDesc[idx];
    if (desc != null && desc !== '') {
      return desc;
    }
  }
  return qnDescriptionFallback(qn);
}

/**
 * 页内切歌请求快照（Video.ets → PlayerView 单向同步）：
 * 一次性携带切歌所需的全部字段。父组件一次替换整个对象触发 @Watch，
 * handler 只读本快照，规避「多个 @Prop 分批逐属性同步、@Watch 先于兄弟属性
 * 同步触发、读到初始空值导致 cid=0 走错链路」的时序缺陷
 * （P0：收藏夹连播切歌后永久卡 loading）。
 */
export class SwitchRequest {
  /** 目标视频 bvid（空串=初始哨兵，不触发切歌） */
  public bvid: string = '';
  /** 目标视频 cid（0=未解析，起播走 getPageList 兜底） */
  public cid: number = 0;
  /** 续播起始秒 */
  public startAt: number = 0;
  /** 目标视频 aid（历史进度上报免懒解析） */
  public aid: number = 0;
  /** 新视频标题（AVSession 元数据） */
  public title: string = '';
  public cover: string = '';
  public upName: string = '';

  constructor(bvid: string, cid: number, startAt: number, aid: number, title: string,
              cover: string, upName: string) {
    this.bvid = bvid;
    this.cid = cid;
    this.startAt = startAt;
    this.aid = aid;
    this.title = title;
    this.cover = cover;
    this.upName = upName;
  }
}

/**
 * 番剧切集请求快照（Bangumi.ets → PlayerView 单向同步）：
 * 与 SwitchRequest 同构的原子同步，规避「epId @Watch 先于 bangumiCid/bangumiAid
 * 同步触发、读到旧值/空值」的同构时序缺陷（首次切集弹幕丢集）。
 */
export class BangumiEpisodeRequest {
  /** 目标集 epId（0=初始哨兵，不触发切集） */
  public epId: number = 0;
  /** 目标集 cid（取流用） */
  public cid: number = 0;
  /** 目标集 aid（发弹幕/进度上报用） */
  public aid: number = 0;
  public title: string = '';
  public cover: string = '';
  public upName: string = '';

  constructor(epId: number, cid: number, aid: number, title: string, cover: string, upName: string) {
    this.epId = epId;
    this.cid = cid;
    this.aid = aid;
    this.title = title;
    this.cover = cover;
    this.upName = upName;
  }
}

@Component
struct DanmakuColorChoiceRow {
  @Link value: string;
  onSelect: () => void = () => {
  };

  build() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(DANMAKU_COLOR_OPTIONS, (name: string) => {
          Row() {
            Text(name)
              .fontSize(13)
              .fontColor(this.value === name ? theme.onBrand : theme.textPrimary)
              .maxLines(1)
          }
          .height(30)
          .padding({ left: 12, right: 12 })
          .borderRadius(15)
          .backgroundColor(this.value === name ? theme.brandPrimary : theme.surfaceSoft)
          .onClick(() => {
            if (this.value !== name) {
              this.value = name;
              this.onSelect();
            }
          })
        }, (name: string) => name)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .margin({ bottom: 4 })
  }
}

@Component
export struct PlayerView {
  private cid: number;
  private bvid: string;
  /** 续播起始秒数：prepared 后先 seek 再播放（0=从头播） */
  private startAt: number = 0;
  /** 本地视频文件绝对路径：非空时跳过 playurl/弹幕请求直接播本地（离线缓存） */
  private localPath: string = '';
  /** 番剧集 epId（>0 时取流走番剧 playurl 链路）：初始与切集值均来自 bangumiEpisode 快照
   * （aboutToAppear 初始化、onBangumiEpChanged 接管），private 避免多 @Prop 分批同步时序缺陷 */
  private epId: number = -1;
  /** 番剧集 aid（发弹幕接口需要，来自 BangumiEpisode.aid）：跟随 bangumiEpisode 快照更新 */
  private bangumiAid: number = 0;
  /** 番剧切集快照：Bangumi.ets 每次切集整体替换触发 onBangumiEpChanged（初始哨兵不触发） */
  @Prop @Watch('onBangumiEpChanged') bangumiEpisode: BangumiEpisodeRequest =
    new BangumiEpisodeRequest(0, 0, 0, '', '', '');
  /** 页内切歌快照：Video.ets 每次切歌整体替换触发 onSwitchVideoChanged（初始哨兵不触发） */
  @Prop @Watch('onSwitchVideoChanged') switchRequest: SwitchRequest =
    new SwitchRequest('', 0, 0, 0, '', '', '');
  /** 本页是否绑定播放会话（控制上一曲/下一曲按钮显隐；模式按钮恒显；
   * @Prop 随会话建立（无会话进入后点选集）同步更新） */
  @Prop @Watch('syncAVSessionPlaylistCommands') playlistActive: boolean = false;
  /** 是否启用手机视频页方向策略（仅 phone Video 页为 true；番剧/平板保持页面原有方向控制） */
  @Prop rotationPolicyEnabled: boolean = false;
  /** 播完回调：返回 true 表示已接管（切歌中），播放器不再显示重播遮罩 */
  onPlayFinished: () => boolean = (): boolean => false;
  onPrevTrack: () => void = (): void => {
  };
  onNextTrack: () => void = (): void => {
  };
  /** 页面返回回调：非全屏返回按钮触发；页面先恢复标准窗口布局再返回（缺省直接返回） */
  onBackNavigate: () => void = (): void => {
    router.back();
  };
  @StorageLink('isPortrait') isPortrait: boolean = true
  @Link @Watch('onPageStateUpdated') pageState: string;
  private player: IPlayer = (playerType == "IjkPlayer" ? new IjkPlayer() : new AvPlayer());
  @State progressValue: number = 0;
  @State currentTime: string = "00:00";
  @State totalTime: string = "00:00";
  @State loadingVisible: boolean = false;
  /** 播放中缓冲中（bufferingUpdate START/END 驱动，缓冲胶囊显隐） */
  @State mBuffering: boolean = false;
  /** 缓冲进度百分比（0-100，缓冲胶囊与进度条缓冲轨道） */
  @State mBufferPercent: number = 0;
  /** 起播超过 5s 未就绪（loading 遮罩追加"网络较慢"提示） */
  @State mLoadSlow: boolean = false;
  @State mNetAvailable: boolean = true;
  @State mBufferSpeedBps: number = 0;
  @State mSegmentPercent: number = -1;
  @State mBufferCardVisible: boolean = false;
  /** 字幕语言（AppStorage 全局记忆：''=关闭，值=lan；未选择过为 SUBTITLE_LANG_UNSET） */
  @StorageLink('ohBiliSubtitleLang') @Watch('onSubtitleLangChanged') mSubtitleLang: string =
    SUBTITLE_LANG_UNSET;
  /** 当前视频字幕选项（字幕选择面板数据源） */
  @State mSubtitleOptions: SubtitleItem[] = [];
  /** 当前渲染的字幕文本（''=不显示浮层） */
  @State mSubtitleText: string = '';
  /** 已加载字幕句（按 from 升序） */
  private mSubtitleCues: SubtitleCue[] = [];
  /** 字幕列表已加载/在途的 cid（去重：换清晰度/回退重试不重复拉取；0=未加载） */
  private mSubtitleCid: number = 0;
  /** 当前实际渲染字幕的 lan（异步回包防串台：记忆语言缺失时会回退中文字幕） */
  private mSubtitleActiveLan: string = '';
  /** 字幕 ticker 定时器 id（-1 无） */
  private mSubtitleTicker: number = -1;
  @State replayVisible: boolean = false;
  /** 播完端屏相关推荐（当前视频 bvid 的相关源，已过滤内部占位项） */
  @State private mReplayRelated: BaseVideo[] = [];
  @State slideEnable: boolean = false;
  @State aspRatio: number = 16 / 9;
  @State mFirst: boolean = true;
  @State @Watch('onPlayStateChanged') mState: IPlayStatus = IPlayStatus.INIT;
  @State @Watch('onCtlShown') mIsShowCtl: boolean = false;
  @StorageLink('playerFullScreen') @Watch('onFullscreenChanged') mIsFullScreen: boolean = false;
  @StorageLink('playerLocked') mIsLocked: boolean = false;
  /** 外部指定视频容器高度（vp，0=按视频比例自然高度；仅非全屏生效） */
  @Prop @Watch('onDisplayHeightChanged') displayHeight: number = 0;
  /** 弹幕比例缩放合并调度定时器（连续折叠时约 80ms 合并一次应用） */
  private mDanmakuScaleTimer: number = -1;
  /** 视频宽高比变化回调（页面用于计算折叠范围） */
  onVideoRatioChange: (ratio: number) => void = (ratio: number) => {
  };
  /** 窗口尺寸（vp）：窗口旋转后由 windowSizeChange 更新，全屏布局跟随窗口实际尺寸 */
  @State @Watch('onWindowSizeChangedForSettings') mWinW: number = 0;
  @State @Watch('onWindowSizeChangedForSettings') mWinH: number = 0;
  /** 挖孔/刘海避让（vp）：全屏时交互元素避让（横屏取左右避让宽、竖屏取顶部避让高） */
  @State mCutoutSidePad: number = 0;
  @State mCutoutTopPad: number = 0;
  private mWindow: window.Window | null = null;
  /** 待进入全屏意图：旋转窗口前置位，由 windowSizeChange 消费，
   * 用于区分"旋转到竖屏是进入竖屏视频全屏"还是"退出横屏全屏"（平板横屏等场景） */
  private mPendingFsEnter: boolean = false;
  /** 横屏全屏来源：true=手动按钮（LANDSCAPE_RESTRICTED）；false=传感器（UNSPECIFIED） */
  private mFsByManual: boolean = false;

  /** 应用当前手机方向策略（仅 phone Video 页启用；平板/番剧为空操作）：竖屏视频/锁定/手动全屏/跟随传感器 */
  private applyRotationPolicy(): void {
    if (!this.rotationPolicyEnabled) {
      return;
    }
    WindowManager.applyVideoRotationPolicy(this.aspRatio < 1, this.mIsFullScreen,
      this.mFsByManual, this.mIsLocked);
  }

  private mSizeCb: (size: window.Size) => void = (size: window.Size) => {
    this.onWindowSizeChange(size.width, size.height);
  };
  @State mIsShowDanmaku: boolean = true;
  /** 清晰度档位表（qn 与描述下标对应，来自 playurl 响应） */
  @State mAcceptQuality: number[] = [];
  @State mAcceptDesc: string[] = [];
  /** 当前清晰度 qn */
  @State mCurrentQn: number = 0;
  /** 大会员（高清档位解锁） */
  @State mIsVip: boolean = false;
  /** 播放倍速（AVPlayer 支持 0.75/1.0/1.25/1.75/2.0） */
  @State mSpeed: number = 1.0;
  /** 播放模式四档（全局持久化，'ohBiliPlayMode' 启动时由 PlaylistController.loadMode 写入；
   * 单曲循环档经播放器 setLoop 即时生效） */
  @StorageLink('ohBiliPlayMode') @Watch('onModeChanged') playMode: number = PlayMode.SEQUENCE;
  /** 弹幕设置（与设置页共享持久化键，经回调即时应用到弹幕上下文） */
  @StorageLink('danmuFontPx') danmuFontPx: string = '25';
  @StorageLink('danmuOpacity') danmuOpacity: string = '100%';
  @StorageLink('danmuRenderStyle') danmuRenderStyle: string = '描边';
  @StorageLink('danmuDisplayArea') danmuDisplayArea: string = '1/2屏';
  @StorageLink('danmuStrokeWidth') danmuStrokeWidth: string = '2';
  @StorageLink('danmuShadowRadius') danmuShadowRadius: string = '3';
  @StorageLink('danmuStrokeColor') danmuStrokeColor: string = '自动';
  @StorageLink('danmuShadowColor') danmuShadowColor: string = '自动';
  /** 解析期弹幕字号（vp）：解析器按 danmuFontPx 烘焙基准字号，滑条变更经实时候率即时生效 */
  private mDanmakuParsedFontPx: number = 25;
  @State mDanmakuModel: DanmakuView.Model = new DanmakuView.Model();
  private mDanmakuContext: DanmakuContext;
  private mDanmakuStuffer: DanmakuCacheStuffer = new DanmakuCacheStuffer();
  private mLastDanmakuColorPref: string = '';
  private mParser: BaseDanmakuParser;
  private mPlayUrl: string = "";
  private mPlayContext: object = null;
  private mCacheStufferAdapter: Proxy = new class extends Proxy {
    public prepareDrawing(danmaku: BaseDanmaku, fromWorkerThread: boolean): void {
    }

    public releaseResource(danmaku: BaseDanmaku): void {
      // TODO 重要:清理含有ImageSpan的text中的一些占用内存的资源 例如drawable
    }
  };
  @State @Watch('onDanmakuPnUpdated') danmakuPn: number = 1;
  /** 页面已销毁（返回/替换）：所有异步续体（playurl/prepare 等）一律失效，不再起播 */
  private mDestroyed: boolean = false;
  /** 页面当前是否可见（onPageShow/onPageHide）：隐藏时 prepared 不自动起播 */
  private mActive: boolean = true;
  /** 隐藏时正在播放：回到页面后恢复播放 */
  private mResumeOnShow: boolean = false;
  /** 弹幕发送输入条 */
  @State @Watch('onDanmakuInputToggled') mDanmakuInputVisible: boolean = false;
  @State mDanmakuInputText: string = '';
  @State mDanmakuSending: boolean = false;
  /** 视频 aid（创建入参：Video.ets 传 BaseVideo.aid，0=未提供走懒解析；番剧入口用 bangumiAid） */
  private aid: number = 0;
  /** 视频 aid（发弹幕接口需要，懒解析缓存） */
  private mAid: number = 0;
  /** 当前播放秒（onTimeUpdate 更新，历史进度心跳用） */
  private mCurSec: number = 0;
  /** 上次历史进度上报时的播放秒（-1=本视频未上报过） */
  private mLastReportSec: number = -1;
  /** 视频标题（AVSession 元数据展示用） */
  private videoTitle: string = '';
  private videoCover: string = '';
  private videoUpName: string = '';
  /** 媒体会话（媒体播控中心播控，后台播放必备） */
  private mAVSession: avSession.AVSession | null = null;
  private mCoverPixelMap: image.PixelMap | null = null;
  private mCoverUrl: string = '';
  private mCachedMs: number = 0;
  private mAVStatePushMs: number = 0;
  /** 弹幕漂移守护采样节流时间戳 */
  private mLastDanmakuGuardMs: number = 0;
  /** audioPlayback 长时任务运行中 */
  private mBgTaskRunning: boolean = false;
  /** onPageHide 延迟判定定时器 id（区分页内跳转/应用退后台） */
  private mHideCheckTimer: number = -1;
  /** AVSession 创建失败后的一次性重试定时器 id（-1 无） */
  private mSessionRetryTimer: number = -1;
  /** 控制栏 3s 自动隐藏定时器 id（-1 无） */
  private mCtlAutoHideTimer: number = -1;
  /** 起播看门狗定时器 id（15s 未就绪触发超时恢复，-1 无） */
  private mLoadWatchdog: number = -1;
  /** 起播慢提示定时器 id（5s 未就绪置 mLoadSlow，-1 无） */
  private mLoadSlowTimer: number = -1;
  private mBufferTicker: number = -1;
  @State mStallTicks: number = 0;
  /** 卡流自动恢复中（遮罩文案「正在重连…」与 8s 超时兜底） */
  @State mStallRecovering: boolean = false;
  /** 最近一次观测到播放进展的时间戳（ms） */
  private mProgressMs: number = 0;
  /** 当前卡流 episode 是否已用掉唯一一次自动恢复 */
  private mStallRecoveredOnce: boolean = false;
  /** 卡流 episode 是否已成立（无进展 ≥3s），供网络恢复联动与配额判定 */
  private mStallEpisodeActive: boolean = false;
  /** 自动恢复发起时间戳（ms） */
  private mStallRecoverAtMs: number = 0;
  /** 健康推进计窗起点（ms，0=未计窗） */
  private mHealthySinceMs: number = 0;
  /** 非 DASH 源的上次位置快照（ms，位置驱动口径） */
  private mLastTickPosMs: number = 0;
  private mNetConn: connection.NetConnection | null = null;
  /** 断网开始时间戳（ms，0=当前在线）：网络恢复时判定遮罩是否由本次断网引起 */
  private mNetDownAtMs: number = 0;
  /** 最近一次重试遮罩亮起时间戳（ms） */
  private mLastErrorMaskAtMs: number = 0;
  private mNetAvailableCb: (data: connection.NetHandle) => void = (data: connection.NetHandle) => {
    if (this.mDestroyed) {
      return;
    }
    let wasDown: boolean = !this.mNetAvailable;
    this.mNetAvailable = true;
    let downAt: number = this.mNetDownAtMs;
    this.mNetDownAtMs = 0;
    if (wasDown && this.mStallEpisodeActive) {
      // 断网期间不消耗自动恢复配额，网络恢复时补一次
      this.mStallRecoveredOnce = false;
      this.mProgressMs = Date.now();
      this.recoverFromStall('net-available');
      return;
    }
    if (wasDown && downAt > 0 && this.mActive && this.mErrorRetryVisible
      && this.mLastErrorMaskAtMs >= downAt - 3000) {
      // 断网窗口内亮起的重试遮罩（DASH 硬错误/取流失败走不到卡流 episode）：联网后自动恢复一次
      BLog.w('BiliPlayer auto retry on net restore, bvid=' + this.bvid);
      this.retryFromError();
    }
  };
  private mNetLostCb: (data: connection.NetHandle) => void = (data: connection.NetHandle) => {
    if (this.mDestroyed) {
      return;
    }
    this.mNetAvailable = false;
    if (this.mNetDownAtMs === 0) {
      this.mNetDownAtMs = Date.now();
    }
  };
  private mNetUnavailableCb: () => void = () => {
    if (this.mDestroyed) {
      return;
    }
    this.mNetAvailable = false;
    if (this.mNetDownAtMs === 0) {
      this.mNetDownAtMs = Date.now();
    }
  };
  /** 三点菜单/清晰度弹层打开中：打开时控制栏不自动隐藏 */
  private mSheetOpen: boolean = false;
  /** 底部设置弹层（竖屏/平板） */
  @State mSheetVisible: boolean = false;
  /** 设置弹层当前页：menu | danmaku | quality | subtitle | speed | codec */
  @State mSheetMode: string = 'menu';
  @StorageLink('playerSidePanelVisible') @Watch('onSidePanelVisibleChanged') mSidePanelVisible: boolean =
    false;
  private mSidePanelWidth: number = 320;
  /** 记忆的清晰度档位（-1/0=自动，>0=锁定档；设置面板选项选中态） */
  @StorageLink('ohBiliPlayQn') mStoredQn: number = 0;
  /** 解码偏好（avc1/hev1/av01） */
  @StorageLink('ohBiliCodecPreference') mCodecPref: string = 'avc1';
  /** DASH 管线已接管当前播放 */
  private mDashActive: boolean = false;
  /** DASH 尝试失败已回退 durl（防循环回退标记） */
  private mDashFallbackUsed: boolean = false;
  /** DASH 回退进行中（旧实例迟到的 ERROR 不得弹重试遮罩，避免覆盖后续成功的 durl 播放） */
  private mFallbackInFlight: boolean = false;
  /** 本地 DASH 代理会话标识（LocalDashServer 进程单例按 sid 路由各自 MPD；空=未建会话），
   * 清晰度切换/codec 重建/错误重试复用同一会话，releasePlayer 时 stopSession 统一释放 */
  private mDashSid: string = '';
  /** DASH 本地代理基址（如 http://127.0.0.1:34567）：切换清晰度重建 MPD 时复用，代理不重启 */
  private mDashProxyBase: string = '';
  /** 播放错误重试遮罩（ERROR 且 durl 自动回退不可用/已用尽时展示，点击全链路重试） */
  @State @Watch('onErrorRetryVisibleChanged') mErrorRetryVisible: boolean = false;
  /** 充电专属提示遮罩（playurl 业务码 62002/消息含"充电"判定命中；不进 durl 回退） */
  @State mElecExclusiveVisible: boolean = false;
  /** 充电专属提示按登录态分支文案（判定命中时快照登录态） */
  @State mElecNeedLogin: boolean = false;
  /** 换源续播挂起点（视频绝对毫秒，-1 无）：切清晰度重载期间冻结弹幕，恢复时对齐到该点防重复/漂移 */
  private mDanmakuResumeAtMs: number = -1;

  private createParser(source: ProtoSource): BaseDanmakuParser {
    let parser: BaseDanmakuParser = new DanmakuParser();
    parser.load(source);
    return parser;
  }

  onPageStateUpdated(propName: string): void {
    BLog.i('BiliPlayer bvid:' + this.bvid + ', pageState:' + this.pageState);
    switch (this.pageState) {
      case "onPageShow":
        this.mActive = true;
        // 页面重新可见：恢复本页方向策略（栈内隐藏页不参与，见 onWindowSizeChange 的 mActive 守卫）
        this.applyRotationPolicy();
        // 取消未决的隐藏判定（快速后台往返/页内往返场景）
        if (this.mHideCheckTimer >= 0) {
          clearTimeout(this.mHideCheckTimer);
          this.mHideCheckTimer = -1;
        }
        // 回前台：释放后台长时任务（前台播放无需保活）
        this.stopBackgroundTask();
        this.player.setAutoPlay(true);
        if (!this.mFirst) {
          if (this.bvid == this.player.getPlayId()) {
            // 本页播放器实例仍在：恢复播放（仅隐藏时在播的才恢复，原先暂停的保持暂停）
            if (this.mResumeOnShow) {
              this.mResumeOnShow = false;
              BLog.i('BiliPlayer resume play on show');
              this.player.play();
            } else if (this.mState == IPlayStatus.PREPARED) {
              // 隐藏期间加载完成但被 autoPlay=false 禁止起播（从未渲染画面）：
              // 回到页面直接播放，修复回到首个视频黑屏问题
              BLog.i('BiliPlayer start prepared video on show');
              this.player.play();
            }
          } else {
            // 播放器已被其他视频页复用/释放（真机 IjkPlayer 单例场景）：整链路重新拉起
            BLog.i('BiliPlayer initPlay on show');
            this.mResumeOnShow = false;
            this.player.setPlayId(this.bvid);
            this.player.initPlay(this.mPlayContext).then(_ => {
              if (!this.mDestroyed) {
                this.initPlay(this.mPlayUrl);
              }
            }).catch((err: BusinessError) => {
              if (this.mDestroyed) {
                return;
              }
              BLog.e('BiliPlayer initPlay on show failed: ' + JSON.stringify(err));
              this.hideLoadIng();
              this.mErrorRetryVisible = true;
            });
          }
        }
        if (this.mState == IPlayStatus.PLAY) {
          // 锁屏/后台期间系统冻结会让弹幕墙钟计时在解冻后追补，回前台重新对齐到视频进度
          this.alignDanmakuToVideo('pageshow');
        }
        break;
      case "onPageHide":
        // 页面隐藏：onPageHide 在"页内跳转"与"应用退后台"两种场景都会触发，且
        // ability onBackground 晚于 onPageHide 到达，延迟 200ms 读标志区分：
        //   应用退后台 → 不暂停，申请 audioPlayback 长时任务后台续播；
        //   页内跳转   → 暂停并记忆恢复（防止上一个视频继续出声）
        this.mActive = false;
        // 页面隐藏：取消控制栏自动隐藏倒计时（回页后由交互/播放状态变化重新启动）
        this.clearCtlHideTimer();
        if (this.mHideCheckTimer >= 0) {
          clearTimeout(this.mHideCheckTimer);
        }
        this.mHideCheckTimer = setTimeout(() => {
          this.mHideCheckTimer = -1;
          if (this.mDestroyed) {
            return;
          }
          let appBackground: boolean = AppStorage.get<boolean>('ohBiliAbilityBackground') ?? false;
          if (appBackground) {
            // 应用退后台：正在播放则申请长时任务保持后台出声
            if (this.mState == IPlayStatus.PLAY) {
              this.startBackgroundTask();
            }
            return;
          }
          // 页内跳转：与原行为一致，停止自动起播并暂停当前播放
          this.player.setAutoPlay(false);
          if (this.mState == IPlayStatus.PLAY) {
            this.mResumeOnShow = true;
            this.player.pause();
          }
          // 关键事件：页内跳转立即上报当前进度（播放中 pause 触发的上报同秒会被去重）
          this.reportProgress(this.mCurSec * 1000, this.player.getDuration());
          // 页内跳转：释放本页会话，避免新视频页 createAVSession 因会话单例占用失败（6600101），
          // 播控中心继续驱动已隐藏的旧视频；回到本页起播时 PLAY 分支 ensureAVSession 重建
          this.destroyAVSession();
        }, 200);
        break;
      case "aboutToDisappear":
        this.releasePlayer();
        break;
      default:
        break;
    }
  }

  /**
   * 页面销毁兜底清理：即使 pageState @Watch 未触发也必须停播释放（幂等）
   */
  aboutToDisappear() {
    this.releasePlayer();
  }

  private releasePlayer(): void {
    if (this.mDestroyed) {
      return;
    }
    this.mDestroyed = true;
    this.mActive = false;
    // 复位全局锁定态：页面销毁时若仍处于锁定，不把 playerLocked=true 泄漏给下一个视频页
    this.mIsLocked = false;
    this.mSidePanelVisible = false;
    BLog.i('BiliPlayer releasePlayer bvid:' + this.bvid);
    if (this.mDanmakuScaleTimer >= 0) {
      clearTimeout(this.mDanmakuScaleTimer);
      this.mDanmakuScaleTimer = -1;
    }
    // 关键事件：页面销毁前立即上报当前进度（同步快照后 fire-and-forget，不阻塞释放）
    this.reportProgress(this.mCurSec * 1000, this.player.getDuration());
    if (this.mHideCheckTimer >= 0) {
      clearTimeout(this.mHideCheckTimer);
      this.mHideCheckTimer = -1;
    }
    if (this.mSessionRetryTimer >= 0) {
      clearTimeout(this.mSessionRetryTimer);
      this.mSessionRetryTimer = -1;
    }
    this.clearCtlHideTimer();
    this.clearLoadWatchdog();
    this.stopBufferTicker();
    this.teardownNetListener();
    this.mBufferCardVisible = false;
    this.resetSubtitleState();
    if (this.mWindow != null) {
      this.mWindow.off('windowSizeChange', this.mSizeCb);
      this.mWindow = null;
    }
    this.player.setAutoPlay(false);
    this.player.release();
    if (this.mDashSid != '') {
      // 释放本实例代理会话（进程单例继续服务其他视频页；活跃会话归零时其内部自会关监听）
      LocalDashServer.getInstance().stopSession(this.mDashSid);
      this.mDashSid = '';
    }
    this.stopBackgroundTask();
    this.destroyAVSession();
    if (this.mIsFullScreen) {
      // 状态清理（页面销毁兜底），窗口/系统栏恢复由页面侧处理
      this.mIsFullScreen = false;
    }
  }

  /** 取消控制栏 3s 自动隐藏倒计时 */
  private clearCtlHideTimer(): void {
    if (this.mCtlAutoHideTimer >= 0) {
      clearTimeout(this.mCtlAutoHideTimer);
      this.mCtlAutoHideTimer = -1;
    }
  }

  /**
   * 重置控制栏 3s 自动隐藏倒计时。
   * 排除态（非播放中/弹层打开/锁定/弹幕输入聚焦）不启动倒计时；
   * 倒计时到期时再次校验排除态（倒计时期间点暂停/拉起弹层等场景保持控制栏显示）。
   */
  private resetCtlHideTimer(): void {
    this.clearCtlHideTimer();
    if (this.mDestroyed) {
      return;
    }
    if (this.mState != IPlayStatus.PLAY || this.mSheetOpen || this.mIsLocked || this.mDanmakuInputVisible) {
      return;
    }
    this.mCtlAutoHideTimer = setTimeout(() => {
      this.mCtlAutoHideTimer = -1;
      if (this.mDestroyed) {
        return;
      }
      if (this.mState != IPlayStatus.PLAY || this.mSheetOpen || this.mIsLocked || this.mDanmakuInputVisible) {
        return;
      }
      this.mIsShowCtl = false;
    }, 3000);
  }

  /** 控制栏显隐变化：显示时起 3s 隐藏倒计时，隐藏（手动点隐藏/自动隐藏）时取消倒计时 */
  onCtlShown(): void {
    if (this.mIsShowCtl) {
      this.resetCtlHideTimer();
    } else {
      this.clearCtlHideTimer();
    }
  }

  /** 播放状态变化：播放中且控制栏可见时保持/重启倒计时；暂停/结束/异常时取消（暂停态不隐藏） */
  onPlayStateChanged(): void {
    if (this.mState == IPlayStatus.PLAY && this.mIsShowCtl) {
      this.resetCtlHideTimer();
    } else {
      this.clearCtlHideTimer();
    }
  }

  /** 弹幕输入条拉起/收起：拉起（聚焦输入）取消倒计时；收起且控制栏可见时重启倒计时 */
  onDanmakuInputToggled(): void {
    if (this.mDanmakuInputVisible) {
      this.clearCtlHideTimer();
    } else if (this.mIsShowCtl) {
      this.resetCtlHideTimer();
    }
  }

  /** 重试遮罩亮起时间快照：网络恢复联动据此判定遮罩是否由本次断网引起 */
  onErrorRetryVisibleChanged(): void {
    if (this.mErrorRetryVisible) {
      this.mLastErrorMaskAtMs = Date.now();
    }
  }

  /** 应用在后台且开始/恢复播放：申请 audioPlayback 长时任务后台续播 */
  private startBackgroundTaskIfBackground(): void {
    let appBackground: boolean = AppStorage.get<boolean>('ohBiliAbilityBackground') ?? false;
    if (appBackground) {
      this.startBackgroundTask();
    }
  }

  /**
   * 申请 audioPlayback 长时任务（应用退后台续播）。
   * 须与 AVSession 配套：无媒体会话时长时任务会被系统挂起（不保活）。
   */
  private startBackgroundTask(): void {
    if (this.mBgTaskRunning || this.mDestroyed) {
      return;
    }
    let ctx = globalThis.appContext;
    if (ctx == undefined) {
      return;
    }
    this.mBgTaskRunning = true;
    let wantAgentInfo: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: ctx.abilityInfo.bundleName,
        abilityName: ctx.abilityInfo.name
      }],
      operationType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    wantAgent.getWantAgent(wantAgentInfo)
      .then((agent: WantAgent) => {
        return backgroundTaskManager.startBackgroundRunning(ctx,
          backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
      })
      .then(() => {
        BLog.i('BiliPlayer background task started');
      })
      .catch((err: BusinessError) => {
        this.mBgTaskRunning = false;
        BLog.e('BiliPlayer startBackgroundRunning failed: ' + err.code + ', ' + err.message);
      });
  }

  /** 释放长时任务（回前台 / 暂停 / 播放结束 / 页面销毁） */
  private stopBackgroundTask(): void {
    if (!this.mBgTaskRunning) {
      return;
    }
    this.mBgTaskRunning = false;
    let ctx = globalThis.appContext;
    if (ctx == undefined) {
      return;
    }
    backgroundTaskManager.stopBackgroundRunning(ctx)
      .then(() => {
        BLog.i('BiliPlayer background task stopped');
      })
      .catch((err: BusinessError) => {
        BLog.e('BiliPlayer stopBackgroundRunning failed: ' + err.code);
      });
  }

  /** 创建并激活 AVSession（媒体播控中心；仅创建一次，随页面销毁释放） */
  private ensureAVSession(): void {
    if (this.mAVSession != null) {
      return;
    }
    let ctx = globalThis.appContext;
    if (ctx == undefined) {
      return;
    }
    avSession.createAVSession(ctx, 'ohbili_player', 'video')
      .then((session: avSession.AVSession) => {
        if (this.mDestroyed) {
          session.destroy();
          return;
        }
        this.mAVSession = session;
        session.on('play', () => {
          if (!this.mDestroyed) {
            this.player.play();
          }
        });
        session.on('pause', () => {
          if (!this.mDestroyed) {
            this.player.pause();
          }
        });
        session.on('stop', () => {
          if (!this.mDestroyed) {
            this.player.pause();
          }
        });
        session.on('seek', (time: number) => {
          if (!this.mDestroyed) {
            this.player.seekTo(this.clampSeekMs(time));
            this.updateAVPlaybackState(this.mState == IPlayStatus.PLAY);
          }
        });
        session.on('fastForward', (time?: number) => {
          if (!this.mDestroyed) {
            this.player.seekTo(this.clampSeekMs(this.player.getCurrentTime() + 15000));
            this.updateAVPlaybackState(this.mState == IPlayStatus.PLAY);
          }
        });
        session.on('rewind', (time?: number) => {
          if (!this.mDestroyed) {
            this.player.seekTo(this.clampSeekMs(this.player.getCurrentTime() - 15000));
            this.updateAVPlaybackState(this.mState == IPlayStatus.PLAY);
          }
        });
        this.syncAVSessionPlaylistCommands();
        // 先激活再推元数据/播控状态：未激活时 setAVMetadata 会报 401，播控中心首帧拿不到标题
        session.activate().then(() => {
          if (this.mDestroyed || this.mAVSession !== session) {
            return;
          }
          this.updateAVSessionMetadata();
          this.updateAVPlaybackState(this.mState == IPlayStatus.PLAY);
        }).catch((err: BusinessError) => {
          BLog.e('BiliPlayer activate AVSession failed: ' + err.code);
          if (this.mDestroyed || this.mAVSession !== session) {
            return;
          }
          this.updateAVSessionMetadata();
          this.updateAVPlaybackState(this.mState == IPlayStatus.PLAY);
        });
      })
      .catch((err: BusinessError) => {
        BLog.e('BiliPlayer createAVSession failed: ' + err.code);
        if (this.mDestroyed || this.mAVSession != null || this.mSessionRetryTimer >= 0) {
          return;
        }
        // 竞态兜底：新视频页起播可能早于旧页隐藏 200ms 判定里的会话释放，一次性延迟重试
        this.mSessionRetryTimer = setTimeout(() => {
          this.mSessionRetryTimer = -1;
          if (!this.mDestroyed && this.mAVSession == null) {
            this.ensureAVSession();
          }
        }, 800);
      });
  }

  private syncAVSessionPlaylistCommands(): void {
    if (this.mAVSession == null) {
      return;
    }
    let session: avSession.AVSession = this.mAVSession;
    try {
      session.off('playNext');
      session.off('playPrevious');
    } catch (err) {
      BLog.e('BiliPlayer off playlist commands failed: ' + JSON.stringify(err));
    }
    if (!this.playlistActive) {
      return;
    }
    try {
      session.on('playNext', () => {
        if (!this.mDestroyed) {
          this.onNextTrack();
        }
      });
      session.on('playPrevious', () => {
        if (!this.mDestroyed) {
          this.onPrevTrack();
        }
      });
    } catch (err) {
      BLog.e('BiliPlayer on playlist commands failed: ' + JSON.stringify(err));
    }
  }

  private clampSeekMs(targetMs: number): number {
    let clamped: number = Math.floor(targetMs);
    if (clamped < 0) {
      return 0;
    }
    let duration: number = this.player.getDuration();
    if (duration > 0 && clamped > duration) {
      return duration;
    }
    return clamped;
  }

  /** 推送当前视频元数据到媒体播控中心（首次建会话与每次切歌后调用，标题随切歌更新） */
  private updateAVSessionMetadata(): void {
    if (this.videoCover == '') {
      this.releaseCoverPixelMap();
    } else if (this.videoCover != this.mCoverUrl) {
      this.loadCoverPixelMap(this.videoCover);
    }
    if (this.mAVSession == null) {
      return;
    }
    let metadata: avSession.AVMetadata = {
      assetId: this.epId > 0 ? 'ep_' + this.epId : this.bvid + '_' + this.cid,
      title: this.videoTitle != '' ? this.videoTitle : this.bvid,
      artist: this.videoUpName
    };
    // duration 为 0（起播瞬间未就绪）时不能下发，否则 setAVMetadata 报 401 参数错误
    let duration: number = this.player.getDuration();
    if (duration > 0) {
      metadata.duration = duration;
    }
    if (this.mCoverPixelMap != null) {
      metadata.mediaImage = this.mCoverPixelMap;
    }
    this.mAVSession.setAVMetadata(metadata).catch((err: BusinessError) => {
      BLog.e('BiliPlayer setAVMetadata failed: ' + err.code);
    });
  }

  private async loadCoverPixelMap(url: string): Promise<void> {
    if (url == '' || url == this.mCoverUrl) {
      return;
    }
    if (this.mCoverPixelMap != null) {
      let stalePixelMap: image.PixelMap = this.mCoverPixelMap;
      this.mCoverPixelMap = null;
      stalePixelMap.release().catch((err: BusinessError) => {
        BLog.e('BiliPlayer release cover pixelMap failed: ' + err.code);
      });
    }
    this.mCoverUrl = url;
    let httpRequest: http.HttpRequest = http.createHttp();
    let source: image.ImageSource | null = null;
    try {
      let options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000,
        readTimeout: 15000
      };
      let resp: http.HttpResponse = await httpRequest.request(url, options);
      if (this.mDestroyed || this.mCoverUrl != url) {
        return;
      }
      if (resp.responseCode != http.ResponseCode.OK || !(resp.result instanceof ArrayBuffer)) {
        BLog.e('BiliPlayer cover download failed: ' + resp.responseCode);
        return;
      }
      source = image.createImageSource(resp.result as ArrayBuffer);
      let pixelMap: image.PixelMap = await source.createPixelMap();
      if (this.mDestroyed || this.mCoverUrl != url) {
        pixelMap.release().catch((err: BusinessError) => {
          BLog.e('BiliPlayer release cover pixelMap failed: ' + err.code);
        });
        return;
      }
      if (this.mCoverPixelMap != null) {
        let stalePixelMap: image.PixelMap = this.mCoverPixelMap;
        this.mCoverPixelMap = null;
        stalePixelMap.release().catch((err: BusinessError) => {
          BLog.e('BiliPlayer release cover pixelMap failed: ' + err.code);
        });
      }
      this.mCoverPixelMap = pixelMap;
      this.updateAVSessionMetadata();
    } catch (err) {
      BLog.e('BiliPlayer load cover failed: ' + JSON.stringify(err));
    } finally {
      if (source != null) {
        source.release().catch((err: BusinessError) => {
          BLog.e('BiliPlayer release cover imageSource failed: ' + err.code);
        });
      }
      httpRequest.destroy();
    }
  }

  private releaseCoverPixelMap(): void {
    let stalePixelMap: image.PixelMap | null = this.mCoverPixelMap;
    this.mCoverPixelMap = null;
    this.mCoverUrl = '';
    if (stalePixelMap != null) {
      stalePixelMap.release().catch((err: BusinessError) => {
        BLog.e('BiliPlayer release cover pixelMap failed: ' + err.code);
      });
    }
  }

  /** 同步播放态到媒体播控中心 */
  private updateAVPlaybackState(playing: boolean): void {
    if (this.mAVSession == null) {
      return;
    }
    let position: avSession.PlaybackPosition = {
      elapsedTime: this.player.getCurrentTime(),
      updateTime: Date.now()
    };
    let state: avSession.AVPlaybackState = {
      state: playing ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
        : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
      speed: this.mSpeed,
      position: position,
      bufferedTime: this.mCachedMs > 0 ? this.mCachedMs : undefined
    };
    this.mAVSession.setAVPlaybackState(state).catch((err: BusinessError) => {
      BLog.e('BiliPlayer setAVPlaybackState failed: ' + err.code);
    });
  }

  /** 销毁 AVSession（页面销毁） */
  private destroyAVSession(): void {
    this.releaseCoverPixelMap();
    if (this.mAVSession == null) {
      return;
    }
    let session: avSession.AVSession = this.mAVSession;
    this.mAVSession = null;
    try {
      session.off('play');
      session.off('pause');
      session.off('stop');
      session.off('seek');
      session.off('fastForward');
      session.off('rewind');
      session.off('playNext');
      session.off('playPrevious');
    } catch (err) {
      BLog.e('BiliPlayer off AVSession commands failed: ' + JSON.stringify(err));
    }
    session.destroy().catch((err: BusinessError) => {
      BLog.e('BiliPlayer destroy AVSession failed: ' + err.code);
    });
  }

  onDanmakuPnUpdated(propName: string): void {
    this.getDanmaku(false);
  }

  aboutToAppear() {
    // 方向策略状态复位：新会话不继承上一页的来源标志/显式竖屏标记
    this.mFsByManual = false;
    if (this.rotationPolicyEnabled) {
      WindowManager.consumeExplicitPortrait();
    }
    this.setupNetListener();
    // 初始化窗口尺寸并监听变化：窗口旋转（横竖屏切换）后布局在 windowSizeChange 中跟随，
    // 布局永远不先于窗口旋转（官方最佳实践"方式一"）
    this.mWindow = WindowManager.getMainWindow();
    if (this.mWindow != null) {
      try {
        let rect = this.mWindow.getWindowProperties().windowRect;
        if (rect.width > 0 && rect.height > 0) {
          this.mWinW = px2vp(rect.width);
          this.mWinH = px2vp(rect.height);
        }
      } catch (err) {
        BLog.e('BiliPlayer getWindowProperties failed: ' + JSON.stringify(err));
      }
      this.mWindow.on('windowSizeChange', this.mSizeCb);
    }
    if (this.mWinW <= 0 || this.mWinH <= 0) {
      // 兜底：主窗口不可用时取屏幕物理尺寸
      let dis = display.getDefaultDisplaySync();
      if (dis != null) {
        this.mWinW = px2vp(dis.width);
        this.mWinH = px2vp(dis.height);
      }
    }
    this.updateCutoutPads();
    this.player.setPlayId(this.bvid);
    // 创建入参 aid 回填缓存（>0 时历史进度上报免 archive/stat 懒解析）
    if (this.aid > 0) {
      this.mAid = this.aid;
    }
    // 大会员状态（清晰度档位解锁）、默认弹幕开关、记忆倍速
    this.mIsVip = (AppStorage.get<number>('ohBiliVipStatus') ?? 0) === 1;
    this.mIsShowDanmaku = (AppStorage.get<string>('openDanmu') ?? '1') !== '0';
    let storedSpeed: string = AppStorage.get<string>('playSpeed') ?? '1.0X';
    let parsedSpeed: number = parseFloat(storedSpeed);
    if (!isNaN(parsedSpeed) && parsedSpeed > 0 && parsedSpeed <= 2.0) {
      this.mSpeed = parsedSpeed;
    }
    // 番剧初始集（Bangumi.ets 构造时传入快照）：回填 epId/bangumiAid，
    // 后续切集经 onBangumiEpChanged 从快照接管；非番剧页快照为哨兵，保持 -1/0
    if (this.bangumiEpisode.epId > 0) {
      this.epId = this.bangumiEpisode.epId;
      this.bangumiAid = this.bangumiEpisode.aid;
    }
    if (this.cid > 0) {
      this.getDanmaku(true);
    }
  }

  /**
   * 窗口尺寸变化（旋转/分屏等）：全屏布局的唯一驱动源。
   * 横屏（w>h）→ 全屏布局生效；竖屏 → 若处于全屏则退出并恢复系统栏
   */
  private onWindowSizeChange(wPx: number, hPx: number): void {
    this.mWinW = px2vp(wPx);
    this.mWinH = px2vp(hPx);
    this.updateCutoutPads();
    BLog.i('BiliPlayer onWindowSizeChange: ' + wPx + 'x' + hPx
      + ', fullScreen: ' + this.mIsFullScreen + ', pendingFsEnter: ' + this.mPendingFsEnter);
    if (wPx > hPx) {
      // 窗口已旋转为横屏：全屏布局跟随生效（不预先改布局，避免割裂）
      if (this.mPendingFsEnter) {
        // 手动按钮触发的旋转完成：横屏全屏来源记为手动（横向内跟随、不掉回竖屏）
        this.mFsByManual = true;
      } else if (!this.mIsFullScreen) {
        // 传感器横持进入全屏
        this.mFsByManual = false;
      }
      this.isPortrait = false;
      this.mPendingFsEnter = false;
      this.mIsFullScreen = true;
      // 自动旋转进横屏同样隐藏系统栏（手动全屏路径已在 enterFullScreen 调过，幂等）
      WindowManager.setFullScreen(false);
      if (this.mActive) {
        this.applyRotationPolicy();
      }
    } else {
      this.isPortrait = true;
      // 显式退出标记只由当前可见页消费（栈内隐藏页不抢标记）
      const explicitExit: boolean = this.mActive && this.rotationPolicyEnabled &&
        WindowManager.consumeExplicitPortrait();
      if (this.mPendingFsEnter) {
        // 竖屏视频全屏的进入旋转（横窗→竖窗，平板横屏场景）：旋转完成即进入全屏
        this.mPendingFsEnter = false;
        this.mIsFullScreen = true;
      } else if (this.mIsFullScreen && (this.aspRatio >= 1 || explicitExit)) {
        // 横屏全屏退出：恢复布局与系统栏（竖屏视频仅显式退出时退出，切歌进入的竖屏全屏保持）
        this.mIsLocked = false;
        this.mFsByManual = false;
        this.mIsFullScreen = false;
        WindowManager.setFullScreen(true);
      }
      if (explicitExit) {
        // 退出按钮/返回键主动旋回竖屏：固定竖屏、传感器暂停（与现状一致）
        WindowManager.changeWindowDirection(window.Orientation.PORTRAIT);
      } else if (this.mActive) {
        this.applyRotationPolicy();
      }
    }
    this.scheduleDanmakuScaleRefresh();
  }

  private isPhoneLandscape(): boolean {
    return deviceInfo.deviceType === 'phone' && this.mWinW > this.mWinH;
  }

  private openSettings(mode: string): void {
    this.mSheetMode = mode;
    this.mSheetOpen = true;
    this.clearCtlHideTimer();
    if (this.isPhoneLandscape()) {
      this.mSidePanelVisible = true;
      return;
    }
    this.mSheetVisible = true;
  }

  private closeSettings(): void {
    this.mSidePanelVisible = false;
    this.mSheetVisible = false;
    this.mSheetMode = 'menu';
    this.mSheetOpen = false;
    if (this.mIsShowCtl) {
      this.resetCtlHideTimer();
    }
  }

  onSidePanelVisibleChanged(): void {
    if (!this.mSidePanelVisible) {
      this.mSheetMode = 'menu';
      this.mSheetOpen = false;
      if (this.mIsShowCtl) {
        this.resetCtlHideTimer();
      }
    }
  }

  onWindowSizeChangedForSettings(): void {
    if (!this.isPhoneLandscape()) {
      if (this.mSidePanelVisible) {
        this.closeSettings();
      }
      return;
    }
    if (this.mSheetVisible) {
      this.mSheetVisible = false;
      this.mSheetMode = 'menu';
      this.mSheetOpen = false;
      if (this.mIsShowCtl) {
        this.resetCtlHideTimer();
      }
    }
  }

  /**
   * 更新挖孔/刘海避让（vp）：窗口旋转后挖孔映射的避让边会变化，需重查；
   * 横屏挖孔位于左右长边（取较大值），竖屏位于顶部
   */
  private updateCutoutPads(): void {
    this.mCutoutSidePad = px2vp(WindowManager.getCutoutSideAvoidWidth());
    this.mCutoutTopPad = px2vp(WindowManager.getCutoutTopAvoidHeight());
  }

  /**
   * 进入全屏（控制栏按钮触发）：横屏视频旋转窗口到横屏，系统旋转动画即过渡动画，
   * 布局由 windowSizeChange 跟随；竖屏视频保持竖屏窗口直接放大（B站样式）；
   * 窗口已处于目标方向（平板横屏）时不旋转，直接切换全屏布局
   */
  private enterFullScreen(): void {
    BLog.i('BiliPlayer enterFullScreen, aspRatio: ' + this.aspRatio
      + ', isPortrait: ' + this.isPortrait);
    this.mFsByManual = true;
    WindowManager.setFullScreen(false);
    if (this.aspRatio >= 1) {
      if (this.isPortrait) {
        // 竖窗 → 横窗：全屏布局跟随旋转
        this.mPendingFsEnter = true;
        WindowManager.changeWindowDirection(window.Orientation.LANDSCAPE);
      } else {
        // 窗口已是横屏（平板横屏）：直接进入全屏布局
        this.getUIContext().animateTo({
          duration: 300,
          curve: Curve.EaseOut
        }, () => {
          this.mIsFullScreen = true;
        });
      }
    } else {
      if (this.isPortrait) {
        // 竖屏视频 + 竖窗（手机）：B站样式直接放大
        this.getUIContext().animateTo({
          duration: 300,
          curve: Curve.EaseOut
        }, () => {
          this.mIsFullScreen = true;
        });
      } else {
        // 竖屏视频 + 横窗（平板横屏）：旋转回竖窗，旋转完成进入全屏
        this.mPendingFsEnter = true;
        WindowManager.rotateWindowPortrait();
      }
    }
  }

  /**
   * 退出全屏：横屏全屏旋转窗口回竖屏（布局由 windowSizeChange 恢复）；
   * 竖屏视频全屏动画收起，结束后恢复系统栏
   */
  private exitFullScreen(): void {
    BLog.i('BiliPlayer exitFullScreen, isPortrait: ' + this.isPortrait);
    this.mFsByManual = false;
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
        this.mIsFullScreen = false;
      });
    }
  }

  // 全屏模式下视频宽度：视频宽高比窄于容器时按容器做信箱式留黑（不裁剪、不拉伸）
  private fsXcWidth(): Length {
    if (!this.mIsFullScreen) {
      return '100%';
    }
    // 全屏容器即窗口本身（横屏全屏为旋转后的横窗、竖屏视频全屏为竖窗）
    let containerRatio: number = this.mWinW > 0 && this.mWinH > 0 ? this.mWinW / this.mWinH : this.aspRatio;
    if (containerRatio <= 0 || this.aspRatio >= containerRatio) {
      return '100%';
    }
    return (this.aspRatio / containerRatio) * 100 + '%';
  }

  /** 当前容器比例：全屏取窗口比例，否则取视频原始比例 */
  private effectiveRatio(): number {
    if (this.mIsFullScreen && this.mWinW > 0 && this.mWinH > 0) {
      return this.mWinW / this.mWinH;
    }
    return this.aspRatio > 0 ? this.aspRatio : 16 / 9;
  }

  /** XComponent 宽度：容器高度确定后，按视频比例居中留黑 */
  private xcWidth(): Length {
    if (this.mIsFullScreen) {
      return this.fsXcWidth();
    }
    if (this.displayHeight <= 0 || this.mWinW <= 0 || this.aspRatio <= 0) {
      return '100%';
    }
    let videoW: number = this.displayHeight * this.aspRatio;
    if (videoW >= this.mWinW) {
      return '100%';
    }
    return (videoW / this.mWinW * 100) + '%';
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      XComponent({
        id: this.player.id(),
        type: 'surface',
        libraryname: this.player.libraryName(),
        controller: this.player.controller()
      })
        .onLoad((context) => {
          this.mPlayContext = context;
          this.player.initPlay(this.mPlayContext).then(_ => {
            if (this.mDestroyed) {
              // 页面已销毁：加载完成后不再起播（防"幽灵"播放）
              return;
            }
            if (this.localPath != '') {
              // 本地播放：跳过 playurl/弹幕网络请求，直接播本地文件
              this.mPlayUrl = this.localPath;
              this.initPlay(this.localPath);
            } else if (this.epId > 0) {
              // 番剧：cid/aid 由详情页传入，取流走番剧 playurl 链路
              if (this.cid <= 0) {
                this.getUIContext().getPromptAction().showToast({ message: '视频信息未就绪，请稍后再试' });
              } else {
                this.getPlayUrl(this.bvid, this.cid);
              }
            } else if (this.cid == 0) {
              this.getPageList(this.bvid);
            } else {
              this.getPlayUrl(this.bvid, this.cid);
            }
          }).catch((err: BusinessError) => {
            if (this.mDestroyed) {
              return;
            }
            BLog.e('BiliPlayer initPlay on load failed: ' + JSON.stringify(err));
            this.hideLoadIng();
            this.mErrorRetryVisible = true;
          });
        })
        .width(this.xcWidth())
        .aspectRatio(this.aspRatio)

      if (!this.mIsShowCtl) {
        Column() {
          Blank()
          Progress({ value: this.progressValue, total: PROGRESS_MAX_VALUE,
            type: ProgressType.Linear })
            .color(theme.brandPrimary)
            .backgroundColor(Color.Transparent)
            .width('100%')
            .height(1)
        }.height('100%')
      }

      Flex({ direction: FlexDirection.Column, alignItems: ItemAlign.Center,
        justifyContent: FlexAlign.Start }) {
        // 弹幕显示区域（'1/4屏'|'1/2屏'|'3/4屏'）：内层容器高度等比收缩、由 justifyContent 顶对齐；
        // Flex 本身保持满尺寸，父 Stack 对齐不受影响（全屏宽幅视频信箱留黑仍垂直居中）
        Column() {
          DanmakuView({ model: $mDanmakuModel })
        }
        .width('100%')
        .height(this.danmakuAreaPercent())
      }.width('100%')
      .height('100%')

      if (this.mSubtitleText !== '') {
        // 字幕浮层：Column 满高 + Blank 底对齐（避免 position 计算受父 Stack 居中对齐影响），
        // 底边距随控制栏显隐让位；hitTestBehavior None 不拦截手势
        Column() {
          Blank()
          Text(this.mSubtitleText)
            .fontSize(this.mIsFullScreen ? 18 : 15)
            .fontColor('#FFFFFF')
            .textShadow({ radius: 3, color: '#CC000000', offsetX: 0, offsetY: 1 })
            .maxLines(2)
            .textAlign(TextAlign.Center)
            .width('90%')
            .margin({ bottom: this.mIsShowCtl ? 104 : 36 })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }

      PlayerControlView({
        player: this.player,
        mDanmakuModel: this.mDanmakuModel,
        loadingVisible: $loadingVisible,
        replayVisible: $replayVisible,
        progressValue: $progressValue,
        bufferPercent: $mBufferPercent,
        currentTime: $currentTime,
        totalTime: $totalTime,
        slideEnable: $slideEnable,
        mState: $mState,
        mIsShowCtl: $mIsShowCtl,
        danmakuPn: $danmakuPn,
        mIsShowDanmaku: $mIsShowDanmaku,
        mAcceptQuality: $mAcceptQuality,
        mAcceptDesc: $mAcceptDesc,
        mCurrentQn: $mCurrentQn,
        cutoutSidePad: this.mCutoutSidePad,
        cutoutTopPad: this.mCutoutTopPad,
        onRequestDanmakuInput: (): void => {
          this.openDanmakuInput();
        },
        onOpenSettings: (mode: string): void => {
          this.openSettings(mode);
        },
        requestEnterFullScreen: (): void => {
          this.enterFullScreen();
        },
        requestExitFullScreen: (): void => {
          this.exitFullScreen();
        },
        onBackNavigate: (): void => {
          this.onBackNavigate();
        },
        playlistActive: this.playlistActive,
        onPrevTrack: (): void => {
          this.onPrevTrack();
        },
        onNextTrack: (): void => {
          this.onNextTrack();
        },
        onUserSeekOverride: (): void => {
          this.mDanmakuResumeAtMs = -1;
        },
        onCtlInteract: (): void => {
          this.resetCtlHideTimer();
        }
      })

      if (this.replayVisible) {
        // 端屏：左侧固定重播 + 右侧相关推荐横向列表（横屏 1 行 / 竖屏 2 行），
        // 面板空白区域透传触摸，重播与卡片自身可点
        PlayerEndPanel({
          related: this.mReplayRelated,
          aspRatio: this.aspRatio,
          cutoutPad: this.mCutoutSidePad,
          onReplay: (): void => {
            if (!this.mNetAvailable) {
              // 断网重播：complete 态 play() 会直接进 PLAY 并清掉起播看门狗，
              // 画面冻结在末端帧且无任何反馈；直接收敛到重试遮罩
              this.hideLoadIng();
              this.mErrorRetryVisible = true;
              this.getUIContext().getPromptAction().showToast({ message: '网络已断开，请检查网络连接' });
              return;
            }
            this.showLoadIng();
            // 端屏重播同样受起播看门狗保护：弱网/服务端挂起时收敛到回退/重试
            this.startLoadWatchdog();
            this.player.play();
          },
          onSelect: (video: BaseVideo): void => {
            router.pushUrl({ url: 'pages/Video', params: { vInfo: video } });
          }
        })
      }

      if (this.mErrorRetryVisible && !this.mElecExclusiveVisible) {
        // 播放错误重试遮罩：复用重播遮罩样式（透传模式，图标/文案自身可点，
        // 遮罩其余区域不拦截下层控制视图的触摸）；与充电提示遮罩互斥
        Column({ space: 10 }) {
          Image($r('app.media.icon_replay'))
            .objectFit(ImageFit.Auto)
            .width(48)
            .height(48)
            .border({ width: 0 })
            .borderStyle(BorderStyle.Dashed)
            .onClick(() => {
              this.retryFromError();
            })
          Text(this.errorRetryText())
            .fontSize(14)
            .fontColor('#FFFFFF')
            .onClick(() => {
              this.retryFromError();
            })
        }.width('100%').height('100%')
        .backgroundColor(theme.playerControlBg)
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.mElecExclusiveVisible) {
        // 充电专属视频提示遮罩（SC-006）：不进 durl 回退亦无重试遮罩（互斥），
        // 文案按登录态分支（判定命中时快照登录态）；去登录走 NavHelper.goLogin()
        Column({ space: 10 }) {
          Text('⚡')
            .fontSize(40)
          Text('充电专属视频')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
          if (this.mElecNeedLogin) {
            Text('登录并开通UP主充电后可观看')
              .fontSize(13)
              .fontColor('#B3ffffff')
            Button('去登录')
              .fontSize(14)
              .height(32)
              .backgroundColor(theme.brandPrimary)
              .margin({ top: 4 })
              .onClick(() => {
                NavHelper.goLogin();
              })
          } else {
            Text('该视频为UP主充电专属，开通充电后可观看')
              .fontSize(13)
              .fontColor('#B3ffffff')
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(theme.playerControlBg)
        .justifyContent(FlexAlign.Center)
      }

      if (this.loadingVisible) {
        Column({ space: 8 }) {
          LoadingProgress()
            .width(36)
            .height(36)
            .color('#FFFFFF')
          Text('加载中…')
            .fontSize(13)
            .fontColor('#FFFFFF')
          if (this.mLoadSlow || this.mStallRecovering) {
            Text('网络较慢，请稍候')
              .fontSize(12)
              .fontColor('#B3FFFFFF')
            Text(this.bufferStatusText())
              .fontSize(11)
              .fontColor('#99FFFFFF')
          }
        }.width('100%').height('100%')
        .backgroundColor(theme.playerControlBg)
        .justifyContent(FlexAlign.Center)
        // 透传模式（与重播/错误遮罩一致）：加载中不拦截下层手势/控制视图的触摸，
        // 修复加载期间点击无响应；动画自身无点击语义，纯展示
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.mBuffering && !this.loadingVisible && this.mState == IPlayStatus.PLAY) {
        Row({ space: 6 }) {
          LoadingProgress().width(18).height(18)
          Text(this.bufferStatusText()).fontSize(12).fontColor('#FFFFFF')
        }
        .padding({ left: 10, right: 12, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor(theme.playerControlBg)
        .hitTestBehavior(HitTestMode.Transparent)
        .onClick(() => {
          this.mBufferCardVisible = !this.mBufferCardVisible;
        })
      }

      if (this.mBufferCardVisible) {
        Column({ space: 6 }) {
          Row() {
            Text('播放状态')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
            Blank()
            Text('×')
              .fontSize(13)
              .fontColor('#B3FFFFFF')
              .padding({ left: 8 })
              .onClick(() => {
                this.mBufferCardVisible = false;
              })
          }
          .width('100%')

          if (this.dashStatsVisible() && this.mSegmentPercent >= 0) {
            Column({ space: 4 }) {
              Row() {
                Text('分段下载')
                  .fontSize(11)
                  .fontColor('#B3FFFFFF')
                Blank()
                Text(Math.round(this.mSegmentPercent) + '%')
                  .fontSize(11)
                  .fontColor('#FFFFFF')
              }
              .width('100%')

              Progress({ value: this.mSegmentPercent, total: 100, type: ProgressType.Linear })
                .color(theme.brandPrimary)
                .backgroundColor('#33FFFFFF')
                .width('100%')
                .height(4)
            }
            .width('100%')
          }

          Row() {
            Text('已缓冲')
              .fontSize(11)
              .fontColor('#B3FFFFFF')
            Blank()
            Text(Math.round(this.mBufferPercent) + '% · ' + this.formatCachedMs(this.mCachedMs))
              .fontSize(11)
              .fontColor('#FFFFFF')
          }
          .width('100%')

          if (this.dashStatsVisible()) {
            Row() {
              Text('实时网速')
                .fontSize(11)
                .fontColor('#B3FFFFFF')
              Blank()
              Text(this.mBufferSpeedBps > 0 ? this.formatSpeed(this.mBufferSpeedBps) : '—')
                .fontSize(11)
                .fontColor('#FFFFFF')
            }
            .width('100%')
          }

          Row() {
            Text('连接状态')
              .fontSize(11)
              .fontColor('#B3FFFFFF')
            Blank()
            Text(this.mNetAvailable ? '已连接' : '已断开')
              .fontSize(11)
              .fontColor(this.mNetAvailable ? '#FFFFFF' : '#FF6B6B')
          }
          .width('100%')

          if (!this.mNetAvailable || (this.dashStatsVisible() && this.mStallTicks >= 3)) {
            Button('重试')
              .fontSize(12)
              .fontColor('#FFFFFF')
              .height(26)
              .width('100%')
              .backgroundColor(theme.brandPrimary)
              .onClick(() => {
                this.mBufferCardVisible = false;
                this.retryFromError();
              })
          }
        }
        .width(200)
        .padding(10)
        .borderRadius(10)
        .backgroundColor(theme.playerControlBg)
        .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
        .position({ right: 12 + this.mCutoutSidePad, bottom: 12 })
      }

      if (this.mIsFullScreen && !this.mIsLocked && !this.replayVisible) {
        // 锁定按钮：端屏显示期间隐藏，避免其悬浮于端屏之上遮挡/劫持左侧重播点击
        Row() {
          Image($r('app.media.ic_player_unlock'))
            .width(24)
            .height(24)
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(theme.playerControlBg)
        .justifyContent(FlexAlign.Center)
        .position({ x: 12 + this.mCutoutSidePad, y: '50%' })
        .translate({ y: '-50%' })
        .onClick(() => {
          this.mIsLocked = true;
          this.mIsShowCtl = false;
          this.applyRotationPolicy();
        })
      }

      if (this.mIsFullScreen && this.mIsLocked) {
        // 锁定态：透明拦截层吞掉所有触摸，仅保留左侧解锁按钮
        Column() {
          Row() {
            Image($r('app.media.ic_player_lock'))
              .width(24)
              .height(24)
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .backgroundColor(theme.playerControlBg)
          .justifyContent(FlexAlign.Center)
          .position({ x: 12 + this.mCutoutSidePad, y: '50%' })
          .translate({ y: '-50%' })
          .onClick(() => {
            this.mIsLocked = false;
            this.mIsShowCtl = true;
            this.applyRotationPolicy();
          })
        }
        .width('100%')
        .height('100%')
        .onClick(() => {
        })
      }

      if (this.mDanmakuInputVisible) {
        // 弹幕输入条：底部深色条内输入+发送，点击输入条外区域收起
        Column() {
          Blank()
          Row({ space: 8 }) {
            TextInput({ text: this.mDanmakuInputText, placeholder: '发个弹幕见证当下' })
              .layoutWeight(1)
              .height(36)
              .fontSize(13)
              .fontColor('#FFFFFF')
              .caretColor('#FFFFFF')
              .placeholderColor('#99ffffff')
              .placeholderFont({ size: 13 })
              .backgroundColor('#33ffffff')
              .borderRadius(18)
              .padding({ left: 14, right: 14 })
              .key('danmakuInputField')
              .onChange((value: string) => {
                this.mDanmakuInputText = value;
              })
              .onSubmit(() => {
                this.sendDanmaku();
              })
            Text(this.mDanmakuSending ? '发送中' : '发送')
              .fontSize(14)
              .fontColor(this.mDanmakuSending ? '#80ffffff' : theme.brandPrimary)
              .height(36)
              .padding({ left: 16, right: 4 })
              .textAlign(TextAlign.Center)
              .onClick(() => {
                this.sendDanmaku();
              })
          }
          .width('100%')
          .padding({
            left: 12 + this.mCutoutSidePad,
            right: 12 + this.mCutoutSidePad,
            bottom: 10
          })
          .backgroundColor(theme.playerBg)
        }
        .width('100%')
        .height('100%')
        .onClick(() => {
          this.closeDanmakuInput();
        })
      }

      if (this.mSidePanelVisible && this.isPhoneLandscape()) {
        Stack({ alignContent: Alignment.End }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.closeSettings();
            })
            .hitTestBehavior(HitTestMode.Block)
          Column() {
            Row() {
              if (this.mSheetMode !== 'menu') {
                Image(theme.isDark ? $r('app.media.ic_page_back_light') : $r('app.media.ic_page_back'))
                  .width(20)
                  .height(20)
                  .onClick(() => {
                    this.mSheetMode = 'menu';
                  })
              }
              Text(this.sheetTitle())
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(theme.textPrimary)
                .margin({ left: this.mSheetMode !== 'menu' ? 8 : 0 })
              Blank()
              Text('×')
                .fontSize(22)
                .fontColor(theme.textSecondary)
                .width(40)
                .height(40)
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  this.closeSettings();
                })
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 + this.mCutoutSidePad })
            .alignItems(VerticalAlign.Center)
            Divider()
              .color(theme.divider)
              .margin({ left: 16, right: 16 })
            this.settingsPanes()
          }
          .width(Math.min(360, this.mWinW > 0 ? this.mWinW * 0.45 : this.mSidePanelWidth))
          .height('100%')
          .backgroundColor(theme.surfaceElevated)
          .borderRadius({ topLeft: 16, bottomLeft: 16 })
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
        }
        .width('100%')
        .height('100%')
        .transition(TransitionEffect.translate({ x: 40 }).combine(TransitionEffect.OPACITY)
          .animation({ duration: 220, curve: Curve.EaseOut }))
      }

    }.width('100%')
    .height(this.displayHeight > 0 && !this.mIsFullScreen
      ? this.displayHeight
      : (this.mWinW > 0 ? this.mWinW / this.effectiveRatio() : 0))
    .backgroundColor(theme.playerBg)
    .bindSheet($$this.mSheetVisible, this.playerSettingsSheet(), {
      height: 400,
      dragBar: true,
      showClose: false,
      onDisappear: () => {
        this.closeSettings();
      }
    })
  }

  private getPageList(bvid: string) {
    ApiManager.getInstance().requestPageList(bvid).then((resp: VideoPartsResponse) => {
      if (this.mDestroyed) {
        return;
      }
      if (resp == null || resp.data == null || resp.data.length === 0) {
        BLog.e('BiliPlayer getPageList empty: bvid=' + bvid);
        this.showLoadErrorRetry();
        return;
      }
      this.cid = resp.data[0].cid;
      this.getDanmaku(true);
      this.getPlayUrl(this.bvid, this.cid);
    }).catch((err: BusinessError) => {
      // P0 加固：请求异常/业务码非 0（data 为 null）曾导致 resp.data[0] 抛未捕获拒绝、
      // 播放器永久卡 loading；收敛到重试遮罩提供明确恢复入口
      BLog.e('BiliPlayer getPageList failed: ' + JSON.stringify(err));
      if (this.mDestroyed) {
        return;
      }
      this.showLoadErrorRetry();
    });
  }

  /** 取流前置信息获取失败（分P列表空/请求异常）：收敛到重试遮罩（SC-004 恢复路径） */
  private showLoadErrorRetry(): void {
    this.hideLoadIng();
    this.mErrorRetryVisible = true;
  }

  private getDanmaku(isInit: boolean) {
    BLog.i("getDanmaku index: " + this.danmakuPn + ", isInit: " + isInit);
    ApiManager.getInstance().requestDmList(this.cid, 1, this.danmakuPn).then((source) => {
      if (this.mDestroyed) {
        return;
      }
      if (isInit) {
        this.initDanmaku(source);
      } else {
        this.updateDanmaku(source);
      }
    }).catch((err: BusinessError) => {
      // 分段拉取失败：清掉换源挂起点防弹幕冻结，播放中按暂停位置恢复
      BLog.e('BiliPlayer getDanmaku failed: ' + JSON.stringify(err));
      this.mDanmakuResumeAtMs = -1;
      if (this.mState == IPlayStatus.PLAY && !isInit) {
        this.mDanmakuModel.resume();
      }
    });
  }

  private getPlayUrl(bvid: string, cid: number) {
    if (this.epId > 0) {
      this.getBangumiPlayUrl();
      return;
    }
    // 记忆的清晰度档位（播放器菜单选择过）：≤0 视为自动档；先尝试 DASH 管线，失败回退 durl
    let preferredQn: number = AppStorage.get<number>('ohBiliPlayQn') ?? 0;
    this.tryDashPlay(bvid, cid, preferredQn).then((ok: boolean) => {
      if (this.mDestroyed) {
        return;
      }
      if (!ok) {
        if (this.mElecExclusiveVisible) {
          // 充电专属命中：保留充电提示遮罩，不进 durl 回退（匿名 durl 线路同样返回 62002）
          BLog.i('BiliPlayer skip durl fallback for elec exclusive, bvid=' + bvid);
          return;
        }
        this.mDashActive = false;
        this.mDashFallbackUsed = true;
        BLog.i('BiliPlayer DASH fallback to durl, bvid=' + bvid);
        this.fetchDurlPlay(bvid, cid, preferredQn);
      }
    });
  }

  /**
   * DASH 前置尝试（普通视频链路）：wbi dash 取流 → 起本地代理会话 → 生成 MPD →
   * 以本地 MPD 起播；任一步失败返回 false，由调用方回退 durl 链路
   * （充电专属判定命中除外：置 mElecExclusiveVisible 后不回退）。
   */
  private async tryDashPlay(bvid: string, cid: number, preferredQn: number): Promise<boolean> {
    try {
      // 自动档请求 qn=120 拉全量清晰度（供 ABR 升档）；锁定档请求记忆档位（MPD 收敛单档）
      let qnReq: number = preferredQn > 0 ? preferredQn : 120;
      let detail: PlayUrlRequestResult =
        await ApiManager.getInstance().requestPlayUrlWbiDashDetail(bvid, cid, qnReq);
      if (this.mDestroyed) {
        // 页面在请求挂起期间销毁：releasePlayer 已释放会话，不再继续 DASH 链路
        return false;
      }
      // 充电专属判定（SC-006）：业务码 62002 或消息含"充电"→ 挂充电提示遮罩，
      // 不进 durl 回退（匿名 durl 线路同样被拒，回退只徒增等待）
      if (!detail.success && this.isElecExclusiveBiz(detail.bizCode, detail.bizMessage)) {
        this.showElecExclusiveMask();
        BLog.i('BiliPlayer elec exclusive hit, bvid=' + bvid + ', bizCode=' + detail.bizCode
          + ', msg=' + detail.bizMessage);
        return false;
      }
      let resp: PlayUrlResponse | null = detail.data;
      if (resp == null || resp.data == null || resp.data.dash == null
        || resp.data.dash.video == null || resp.data.dash.video.length === 0) {
        return false;
      }
      // 清晰度菜单数据源同步自 dash 响应（accept_quality/accept_description）
      this.updateQualityInfo(resp.data);
      // 会话复用：错误重试/重跑沿用本实例会话（sid 不变）；首次进入生成进程唯一 sid
      let sid: string = this.mDashSid != '' ? this.mDashSid : bvid + '-' + (++gDashSidSeq);
      let dashServer: LocalDashServer = LocalDashServer.getInstance();
      let port: number = await dashServer.startSession(sid);
      if (port < 0) {
        return false;
      }
      if (this.mDestroyed) {
        // 销毁竞态：releasePlayer 可能先于 startSession 完成执行且持旧 sid，
        // 新会话无人释放——这里补 stopSession 回收，防会话表与监听泄漏
        dashServer.stopSession(sid);
        return false;
      }
      this.mDashSid = sid;
      let mpdOpts: DashMpdOptions = {
        proxyBase: 'http://127.0.0.1:' + port,
        codecPreference: AppStorage.get<string>('ohBiliCodecPreference') ?? 'avc1',
        pinQn: preferredQn > 0 ? preferredQn : -1,
        mpdPath: '/dash.mpd?sid=' + sid
      };
      let mpd: string = DashMpdBuilder.build(resp.data.dash, mpdOpts);
      if (mpd == '') {
        return false;
      }
      dashServer.updateSessionHosts(sid, this.collectDashSourceUrls(resp.data.dash));
      dashServer.updateSessionMpd(sid, mpd);
      this.mDashProxyBase = 'http://127.0.0.1:' + port;
      this.mDashActive = true;
      this.mPlayUrl = 'http://127.0.0.1:' + port + '/dash.mpd?sid=' + sid;
      BLog.i('BiliPlayer DASH play url=' + this.mPlayUrl + ', qnReq=' + qnReq);
      if (preferredQn <= 0) {
        // 自动档：给 ABR 起播档位提示（720P 起步，带宽充足时自适应升档）
        let strategy: media.PlaybackStrategy = { preferredWidth: 1280, preferredHeight: 720 };
        this.initPlay(this.mPlayUrl, strategy);
      } else {
        // 锁定档：MPD 已 pin 单档，无需 strategy
        this.initPlay(this.mPlayUrl);
      }
      return true;
    } catch (err) {
      BLog.e('BiliPlayer tryDashPlay exception: ' + err + ' | json=' + JSON.stringify(err));
      return false;
    }
  }

  /** 充电专属业务判定：业务码 62002（公开已知语义）或业务消息含"充电"兜底 */
  private isElecExclusiveBiz(bizCode: number, bizMessage: string): boolean {
    if (bizCode == 62002) {
      return true;
    }
    return bizMessage != null && bizMessage.indexOf('充电') >= 0;
  }

  /** 挂充电专属提示遮罩（判定命中处收敛）：遮罩显隐 + 登录态分支快照 + 停 loading */
  private showElecExclusiveMask(): void {
    this.mElecExclusiveVisible = true;
    this.mElecNeedLogin = !(AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false);
    this.hideLoadIng();
  }

  /**
   * durl 取流（12s 超时竞速）：taskPool 请求可能永不 settle（见 ApiManager.requestLastPlay 注释），
   * 超时返回 null，由各调用点按既有空响应失败分支处理，避免无限 loading。
   */
  private requestDurlTimed(bvid: string, cid: number, qn?: number): Promise<PlayUrlResponse | null> {
    let work: Promise<PlayUrlResponse | null> = ApiManager.getInstance().requestPlayUrl(bvid, cid, qn);
    return ApiManager.raceTimeout(work, null, PLAYURL_TIMEOUT_MS);
  }

  /** durl 链路取流（DASH 不可用时的回退 / 原默认链路） */
  private fetchDurlPlay(bvid: string, cid: number, preferredQn: number) {
    this.requestDurlTimed(bvid, cid, preferredQn > 0 ? preferredQn : undefined)
      .then((resp: PlayUrlResponse | null) => {
      if (this.mDestroyed) {
        return;
      }
      if (resp == null || resp.data == null) {
        // 充电专属判定（匿名 durl 线路同样返回 62002）：命中挂提示遮罩，不再静默黑屏等待
        if (resp != null && this.isElecExclusiveBiz(resp.code, resp.message ?? '')) {
          this.showElecExclusiveMask();
          BLog.i('BiliPlayer elec exclusive hit on durl, bvid=' + bvid
            + ', bizCode=' + resp.code + ', msg=' + (resp.message ?? ''));
          return;
        }
        // 其余空响应曾静默 return 致无限 loading：收敛重试遮罩提供恢复入口
        BLog.e('BiliPlayer fetchDurlPlay empty resp, bvid=' + bvid);
        this.hideLoadIng();
        this.mErrorRetryVisible = true;
        return;
      }
      this.updateQualityInfo(resp.data);
      this.mPlayUrl = resp.data.durl[0].url.replace(/\\u0026/g, '&')
      BLog.i("requestPlayUrl Response Data url=" + this.mPlayUrl);
      this.initPlay(this.mPlayUrl);
    }).catch((err: BusinessError) => {
      if (this.mDestroyed) {
        return;
      }
      BLog.e('BiliPlayer fetchDurlPlay failed: ' + JSON.stringify(err));
      this.hideLoadIng();
      this.mErrorRetryVisible = true;
    });
  }

  /** 收集 DASH 响应中实际用作代理源的 baseUrl（video+audio），供动态 host 白名单注入 */
  private collectDashSourceUrls(dash: BiliDash): string[] {
    let urls: string[] = [];
    if (dash.video != null) {
      for (let i = 0; i < dash.video.length; i++) {
        urls.push(dash.video[i].baseUrl);
      }
    }
    if (dash.audio != null) {
      for (let i = 0; i < dash.audio.length; i++) {
        urls.push(dash.audio[i].baseUrl);
      }
    }
    return urls;
  }

  /**
   * 番剧取流（epId>0 链路）：legacy html5/durl 与普通视频同构；
   * 业务码 -10403 需大会员 / -403 区域限制 / -404 不存在
   */
  private getBangumiPlayUrl() {
    let preferredQn: number = AppStorage.get<number>('ohBiliPlayQn') ?? 0;
    if (preferredQn < 0) {
      // 自动档记忆 -1：番剧链路不接 DASH，归一化为 0 保持默认取流行为
      preferredQn = 0;
    }
    ApiManager.getInstance().requestBangumiPlayUrl(this.epId, this.cid, preferredQn)
      .then((resp: ApiResponse<PlayUrlResponse>) => {
        if (this.mDestroyed) {
          return;
        }
        let url: string = this.extractBangumiPlayUrl(resp);
        if (url == '') {
          // 番剧取流失败收敛：requestBangumiPlayUrl 网络失败/超时以 code=-1 resolve
          // （.catch 不可达），曾直接 return 不 hideLoadIng/不挂遮罩，
          // 使 retryFromError 先 showLoadIng 的链路永久转圈
          this.hideLoadIng();
          if (resp.code == -1) {
            // 网络失败/超时：挂重试遮罩提供恢复入口（业务错误码仅 toast，见 extract）
            this.mErrorRetryVisible = true;
          }
          return;
        }
        this.mPlayUrl = url;
        BLog.i("requestBangumiPlayUrl Response Data url=" + this.mPlayUrl);
        this.initPlay(this.mPlayUrl);
      })
      .catch((err: BusinessError) => {
        if (this.mDestroyed) {
          return;
        }
        BLog.e('BiliPlayer getBangumiPlayUrl failed: ' + JSON.stringify(err));
        this.hideLoadIng();
        this.mErrorRetryVisible = true;
      });
  }

  /** 校验番剧 playurl 响应：成功返回直链并记录档位表，失败 toast 对应文案并返回空串 */
  private extractBangumiPlayUrl(resp: ApiResponse<PlayUrlResponse>): string {
    if (resp.code == -1 || resp.result == null) {
      this.toastBangumiPlayError(-1);
      return '';
    }
    let body: PlayUrlResponse = resp.result;
    // 番剧 playurl 响应数据嵌在 result 字段（普通视频为 data），做双字段兜底
    let playData: PlayUrl = body.result != null ? body.result : body.data;
    if (body.code != 0 || playData == null || playData.durl == null
      || playData.durl.length === 0) {
      this.toastBangumiPlayError(body.code);
      return '';
    }
    this.updateQualityInfo(playData);
    return playData.durl[0].url.replace(/\\u0026/g, '&');
  }

  /** 番剧取流失败提示（业务码映射文案） */
  private toastBangumiPlayError(code: number): void {
    let msg: string = '视频加载失败，请稍后重试';
    if (code == -10403) {
      msg = '此内容需要大会员，暂无法观看';
    } else if (code == -403) {
      msg = '因版权限制，当前地区暂无法观看';
    } else if (code == -404) {
      msg = '内容不存在或已下架';
    }
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  /**
   * 番剧切集：详情页更新 epId 触发；接管 cid/aid，进度归零，
   * 重拉当前集弹幕后走番剧取流并 switchSource 换源起播
   */
  private onBangumiEpChanged(): void {
    let req: BangumiEpisodeRequest = this.bangumiEpisode;
    // 哨兵/销毁/与当前集相同（对象重放）直接返回：保持「点当前集无操作」的原有语义
    if (this.mDestroyed || req.epId <= 0 || req.epId == this.epId) {
      return;
    }
    // 关键事件：切集前上报旧集进度（cid/mAid 尚为旧集值；aid 从未解析过则放弃本次，
    // 避免懒解析误用切集后的新集 aid）；上报后心跳计窗随新集归零
    if (this.mCurSec >= HistoryProgressService.MIN_PLAY_SEC && this.mAid > 0) {
      this.reportProgress(this.mCurSec * 1000, this.player.getDuration());
    }
    this.mCurSec = 0;
    this.mLastReportSec = -1;
    this.mCachedMs = 0;
    this.epId = req.epId;
    this.bangumiAid = req.aid;
    this.cid = req.cid;
    this.mAid = req.aid;
    this.startAt = 0;
    this.videoTitle = req.title;
    this.videoCover = req.cover;
    this.videoUpName = req.upName;
    this.progressValue = 0;
    this.currentTime = "00:00";
    this.totalTime = "00:00";
    this.danmakuPn = 1;
    this.updateAVSessionMetadata();
    this.updateAVPlaybackState(false);
    this.mAVStatePushMs = 0;
    if (this.cid > 0) {
      this.getDanmaku(true);
    }
    this.showLoadIng();
    let qn: number = AppStorage.get<number>('ohBiliPlayQn') ?? 0;
    if (qn < 0) {
      // 自动档记忆 -1：归一化为 0，番剧默认取流
      qn = 0;
    }
    ApiManager.getInstance().requestBangumiPlayUrl(this.epId, this.cid, qn)
      .then((resp: ApiResponse<PlayUrlResponse>) => {
        if (this.mDestroyed) {
          return;
        }
        let url: string = this.extractBangumiPlayUrl(resp);
        if (url == '') {
          this.hideLoadIng();
          return;
        }
        this.mPlayUrl = url;
        BLog.i('BiliPlayer switchBangumiEpisode epId=' + this.epId);
        let headers = new Map([
          ["User-Agent", ApiConstants.userAgent],
          ["Connection", "keep-alive"],
          ["Referer", ApiConstants.biliBase]
        ]);
        this.player.switchSource(this.mPlayUrl, headers);
      });
  }

  /** 播放模式变更（控制栏四态循环点选写入 AppStorage）：单曲循环经播放器 setLoop 即时生效 */
  onModeChanged(): void {
    this.player.setLoop(this.playMode == PlayMode.LOOP_ONE);
  }

  /**
   * 页内切歌换源：Video.ets 整体替换 switchRequest 快照触发（与番剧切集 onBangumiEpChanged 同构）；
   * 上报旧视频进度后从快照接管 bvid/cid/aid/startAt/标题，逐项重置播放状态、
   * 释放旧视频 DASH 代理会话（先释放再走新链路，新视频将建新会话），
   * 最终走既有取流链路 getPlayUrl→tryDashPlay/fetchDurlPlay→initPlay/switchSource 起播
   */
  private onSwitchVideoChanged(): void {
    let req: SwitchRequest = this.switchRequest;
    if (this.mDestroyed || req.bvid == '') {
      return;
    }
    // 关键事件：切歌前上报旧视频进度（cid/mAid 尚为旧值；aid 从未解析过则放弃本次，
    // 避免懒解析误用切歌后的新 aid）
    if (this.mCurSec >= HistoryProgressService.MIN_PLAY_SEC && this.mAid > 0) {
      this.reportProgress(this.mCurSec * 1000, this.player.getDuration());
    }
    this.bvid = req.bvid;
    this.cid = req.cid;
    this.aid = req.aid;
    this.mAid = 0;
    this.startAt = req.startAt;
    this.videoTitle = req.title;
    this.videoCover = req.cover;
    this.videoUpName = req.upName;
    this.mCurSec = 0;
    this.mLastReportSec = -1;
    this.mCachedMs = 0;
    this.progressValue = 0;
    this.currentTime = "00:00";
    this.totalTime = "00:00";
    this.danmakuPn = 1;
    this.mDanmakuResumeAtMs = -1;
    this.mDashFallbackUsed = false;
    this.mFallbackInFlight = false;
    this.mDashActive = false;
    this.mElecExclusiveVisible = false;
    this.mErrorRetryVisible = false;
    this.replayVisible = false;
    this.mReplayRelated = [];
    this.mAcceptQuality = [];
    this.mAcceptDesc = [];
    this.mCurrentQn = 0;
    // 切歌：清空上一个视频的字幕选项/句/浮层并停 ticker，防止字幕串台；
    // 记忆的字幕语言偏好保留（新视频缺该语言时由选择逻辑回退中文字幕）
    this.resetSubtitleState();
    // 媒体播控中心元数据随切歌更新（标题/assetId 指向新视频；会话未建时由 PLAY 分支建会话时兜底）
    this.updateAVSessionMetadata();
    this.updateAVPlaybackState(false);
    this.mAVStatePushMs = 0;
    if (this.mDashSid != '') {
      // 释放旧视频代理会话（进程单例继续服务其他视频页；新视频将建新会话）
      LocalDashServer.getInstance().stopSession(this.mDashSid);
      this.mDashSid = '';
    }
    this.showLoadIng();
    if (this.cid > 0) {
      this.getDanmaku(true);
      this.getPlayUrl(this.bvid, this.cid);
    } else {
      this.getPageList(this.bvid);
    }
  }

  /** 记录 playurl 数据中的清晰度档位表与当前档位（清晰度菜单数据源） */
  private updateQualityInfo(playData: PlayUrl): void {
    if (playData == null) {
      return;
    }
    this.mCurrentQn = playData.quality ?? 0;
    if (playData.accept_quality != null && playData.accept_quality.length > 0) {
      this.mAcceptQuality = playData.accept_quality;
      this.mAcceptDesc = playData.accept_description ?? [];
    }
  }

  /** 切换清晰度：记忆播放位置与弹幕分段，重设数据源后 seek 续播 */
  private switchQuality(qn: number): void {
    if (qn === this.mCurrentQn || this.mDestroyed || this.localPath != '' || this.cid <= 0) {
      return;
    }
    if (qn === -1 && (AppStorage.get<number>('ohBiliPlayQn') ?? 0) <= 0) {
      // 已在自动档再点「自动」：无操作（面板已由 onQualityTap 关闭，与点当前档位行为一致）
      return;
    }
    let curMs: number = this.player.getCurrentTime();
    this.showLoadIng();
    if (this.epId > 0) {
      // 番剧：清晰度切换走番剧 playurl 链路
      ApiManager.getInstance().requestBangumiPlayUrl(this.epId, this.cid, qn > 0 ? qn : 0)
        .then((resp: ApiResponse<PlayUrlResponse>) => {
          if (this.mDestroyed) {
            return;
          }
          let url: string = this.extractBangumiPlayUrl(resp);
          if (url == '') {
            this.hideLoadIng();
            return;
          }
          this.mPlayUrl = url;
          BLog.i('BiliPlayer switchQuality qn=' + qn + ', resumeMs=' + curMs);
          // 记忆用户选择的清晰度档位（下次起播优先使用）
          AppStorage.setOrCreate('ohBiliPlayQn', qn);
          if (qn > 0) {
            // 仅锁定档提示服务端档位回退；自动档用户未指定档位不弹
            this.toastQualityFallback(this.mCurrentQn, qn);
          }
          this.switchSourceResume(curMs);
        });
      return;
    }
    if (this.mDashActive) {
      // DASH 激活：重取 playurl → 重建 MPD → 刷新会话内容 → 同会话续播（代理与会话均不重建）
      try {
        // 自动档请求 qn=120 拉全量清晰度（恢复 ABR）；锁定档请求所选档位（MPD 收敛单档）
        let reqQn: number = qn > 0 ? qn : 120;
        ApiManager.getInstance().requestPlayUrlWbiDash(this.bvid, this.cid, reqQn)
          .then((resp: PlayUrlResponse | null) => {
            if (this.mDestroyed) {
              return;
            }
            if (resp == null || resp.data == null || resp.data.dash == null
              || resp.data.dash.video == null || resp.data.dash.video.length === 0) {
              // 失败不写记忆、不动 mPlayUrl、不换源：旧 MPD 继续服务，播放不中断
              this.hideLoadIng();
              this.getUIContext().getPromptAction()
                .showToast({ message: '清晰度切换失败，请稍后重试' });
              return;
            }
            this.updateQualityInfo(resp.data);
            let mpdOpts: DashMpdOptions = {
              proxyBase: this.mDashProxyBase,
              codecPreference: AppStorage.get<string>('ohBiliCodecPreference') ?? 'avc1',
              pinQn: qn > 0 ? qn : -1,
              mpdPath: '/dash.mpd?sid=' + this.mDashSid
            };
            let mpd: string = DashMpdBuilder.build(resp.data.dash, mpdOpts);
            if (mpd == '') {
              this.hideLoadIng();
              this.getUIContext().getPromptAction()
                .showToast({ message: '清晰度切换失败，请稍后重试' });
              return;
            }
            let dashServer: LocalDashServer = LocalDashServer.getInstance();
            dashServer.updateSessionHosts(this.mDashSid, this.collectDashSourceUrls(resp.data.dash));
            dashServer.updateSessionMpd(this.mDashSid, mpd);
            AppStorage.setOrCreate('ohBiliPlayQn', qn);
            if (qn > 0) {
              // 仅锁定档提示服务端档位回退；自动档用户未指定档位不弹
              this.toastQualityFallback(this.mCurrentQn, qn);
            }
            BLog.i('BiliPlayer switchQuality qn=' + qn + ', resumeMs=' + curMs);
            this.switchSourceResume(curMs);
          })
          .catch((err: BusinessError) => {
            if (this.mDestroyed) {
              return;
            }
            BLog.e('BiliPlayer switchQuality DASH err: ' + JSON.stringify(err));
            this.hideLoadIng();
            this.getUIContext().getPromptAction()
              .showToast({ message: '清晰度切换失败，请稍后重试' });
          });
      } catch (err) {
        BLog.e('BiliPlayer switchQuality DASH exception: ' + JSON.stringify(err));
        this.hideLoadIng();
        this.getUIContext().getPromptAction().showToast({ message: '清晰度切换失败，请稍后重试' });
      }
      return;
    }
    this.requestDurlTimed(this.bvid, this.cid, qn > 0 ? qn : undefined)
      .then((resp: PlayUrlResponse | null) => {
      if (this.mDestroyed) {
        return;
      }
      if (resp == null || resp.data == null || resp.data.durl == null
        || resp.data.durl.length === 0) {
        this.hideLoadIng();
        this.getUIContext().getPromptAction().showToast({ message: '清晰度切换失败，请稍后重试' });
        return;
      }
      this.updateQualityInfo(resp.data);
      this.mPlayUrl = resp.data.durl[0].url.replace(/\\u0026/g, '&');
      BLog.i('BiliPlayer switchQuality qn=' + qn + ', resumeMs=' + curMs);
      // 记忆用户选择的清晰度档位（下次起播优先使用）
      AppStorage.setOrCreate('ohBiliPlayQn', qn);
      if (qn > 0) {
        // 仅锁定档提示服务端档位回退；自动档用户未指定档位不弹
        this.toastQualityFallback(this.mCurrentQn, qn);
      }
      this.switchSourceResume(curMs);
    });
  }

  /**
   * DASH 播放 error / 起播超时自动回退 durl（R9：仅一次，防循环）。
   * 回退前由 AvPlayer.initPlay 释放旧实例（看门狗超时路径旧实例可能仍存活于
   * initialized/preparing，不释放会泄漏且迟到回调会接管新实例），
   * 组件 initPlay 的 PREPARED 分支按 startAt 自动 seek 续播。
   */
  private fallbackFromDashOnError(): void {
    this.mFallbackInFlight = true;
    this.mDashFallbackUsed = true;
    this.mDashActive = false;
    // 异步回包身份快照：回退 12s 窗口内切歌时，旧视频 durl 响应必须作废，
    // 否则会把新视频页拉回旧视频
    let fbBvid: string = this.bvid;
    let fbCid: number = this.cid;
    try {
      // ERROR 回调在 AvPlayer reset 之前同步执行，currentTime 仍可读
      let curMs: number = this.player.getCurrentTime();
      if (curMs <= 0 && this.startAt > 0) {
        // 起播早期 error：保住续播位置
        curMs = this.startAt * 1000;
      }
      this.showLoadIng();
      let qn: number = AppStorage.get<number>('ohBiliPlayQn') ?? 0;
      this.requestDurlTimed(fbBvid, fbCid, qn > 0 ? qn : undefined)
        .then((resp: PlayUrlResponse | null) => {
          if (this.mDestroyed) {
            return;
          }
          if (this.bvid !== fbBvid || this.cid !== fbCid) {
            // 回退窗口内已切歌：丢弃旧视频响应，交由新视频链路接管
            this.mFallbackInFlight = false;
            return;
          }
          if (resp == null || resp.data == null || resp.data.durl == null
            || resp.data.durl.length === 0) {
            // durl 也失败：彻底失败，收敛到重试遮罩（保留 toast 提示）
            this.mFallbackInFlight = false;
            this.hideLoadIng();
            this.mErrorRetryVisible = true;
            prompt.showToast({ message: "亲，视频播放异常，系统开小差咯" });
            return;
          }
          this.updateQualityInfo(resp.data);
          this.mPlayUrl = resp.data.durl[0].url.replace(/\\u0026/g, '&');
          this.startAt = curMs / 1000.0;
          BLog.i('BiliPlayer DASH error fallback to durl, resumeMs=' + curMs);
          this.player.initPlay(this.mPlayContext).then(_ => {
            if (this.mDestroyed) {
              return;
            }
            if (this.bvid !== fbBvid || this.cid !== fbCid) {
              // 重建期间已切歌：不再起播旧 durl（新视频链路已接管）
              return;
            }
            this.initPlay(this.mPlayUrl);
          }).catch((err: BusinessError) => {
            // 重建失败与其它回退失败同语义：收敛到重试遮罩（错误在此处消费，不向上重复弹）
            if (this.mDestroyed) {
              return;
            }
            BLog.e('BiliPlayer DASH fallback initPlay err: ' + JSON.stringify(err));
            this.hideLoadIng();
            this.mErrorRetryVisible = true;
            this.getUIContext().getPromptAction()
              .showToast({ message: "亲，视频播放异常，系统开小差咯" });
          });
          // 回退链路已交接给 initPlay（其自身看门狗接管）：之后旧实例迟到的 ERROR 可正常弹遮罩
          this.mFallbackInFlight = false;
        })
        .catch((err: BusinessError) => {
          if (this.mDestroyed) {
            return;
          }
          if (this.bvid !== fbBvid || this.cid !== fbCid) {
            // 回退窗口内已切歌：旧请求失败与新视频无关
            this.mFallbackInFlight = false;
            return;
          }
          BLog.e('BiliPlayer DASH error fallback err: ' + JSON.stringify(err));
          this.mFallbackInFlight = false;
          this.hideLoadIng();
          this.mErrorRetryVisible = true;
          prompt.showToast({ message: "亲，视频播放异常，系统开小差咯" });
        });
    } catch (err) {
      BLog.e('BiliPlayer DASH error fallback exception: ' + JSON.stringify(err));
      this.mFallbackInFlight = false;
      this.hideLoadIng();
      this.mErrorRetryVisible = true;
      prompt.showToast({ message: "亲，视频播放异常，系统开小差咯" });
    }
  }

  /**
   * 错误重试全链路重跑（重试遮罩点击，SC-004 恢复路径）：
   * 清回退/遮罩标记 → player.initPlay 重建 AvPlayer 实例（error 链路底层已
   * error→reset→idle→release，重建为唯一恢复路径）→ getPlayUrl 全链路重跑
   * （DASH 会话 MPD/白名单刷新、playurl 新时效地址）；续播位置沿用最近心跳秒快照。
   */
  private retryFromError(resumeSec?: number): void {
    // 仅拦页面销毁；mPlayContext 空不拦截：XComponent onLoad 只在首个视频页实例
    // 触发一次（组件复用架构），后续实例恒为 null，而 AvPlayer.initPlay 不依赖
    // context（播放链路已验证可正常工作），此前的空守卫会静默吞掉重试点击
    if (this.mDestroyed) {
      return;
    }
    let manual: boolean = resumeSec === undefined || resumeSec <= 0;
    BLog.i('BiliPlayer retryFromError bvid=' + this.bvid + ', cid=' + this.cid
      + ', resumeSec=' + (manual ? this.mCurSec : resumeSec) + ', manual=' + manual);
    if (manual) {
      this.resetStallEpisode();
    }
    this.mErrorRetryVisible = false;
    this.mElecExclusiveVisible = false;
    this.mDashFallbackUsed = false;
    this.mFallbackInFlight = false;
    this.mDanmakuResumeAtMs = -1;
    // ERROR 后播放器 currentTime 不可靠，用最近 onTimeUpdate 秒快照续播（0=从头播）
    this.startAt = manual ? this.mCurSec : resumeSec as number;
    this.showLoadIng();
    this.player.initPlay(this.mPlayContext).then(_ => {
      if (this.mDestroyed) {
        return;
      }
      if (this.localPath == '' && this.epId <= 0 && this.cid <= 0) {
        // cid 未解析（getPageList 失败后重试）：重走分P解析，避免直接取流 cid=0 必败循环
        this.getPageList(this.bvid);
      } else {
        this.getPlayUrl(this.bvid, this.cid);
      }
    }).catch((err: BusinessError) => {
      if (this.mDestroyed) {
        return;
      }
      BLog.e('BiliPlayer retry initPlay failed: ' + JSON.stringify(err));
      this.hideLoadIng();
      this.mErrorRetryVisible = true;
    });
  }

  /**
   * 解码偏好变更（设置菜单）：偏好经 @StorageLink 已持久化；
   * DASH 激活的普通视频即时以当前档位重建 MPD 生效（不走 switchQuality 公共入口，
   * same-qn/自动档守卫会拦截）；durl 回退/番剧/本地场景静默返回，下次 DASH 会话生效。
   */
  private onCodecPreferenceChanged(): void {
    if (this.mDestroyed || this.localPath != '' || this.epId > 0 || !this.mDashActive || this.cid <= 0) {
      return;
    }
    try {
      let stored: number = AppStorage.get<number>('ohBiliPlayQn') ?? 0;
      let reqQn: number = stored > 0 ? stored : 120;
      let pinQn: number = stored > 0 ? stored : -1;
      let curMs: number = this.player.getCurrentTime();
      if (curMs <= 0 && this.startAt > 0) {
        curMs = this.startAt * 1000;
      }
      this.showLoadIng();
      ApiManager.getInstance().requestPlayUrlWbiDash(this.bvid, this.cid, reqQn)
        .then((resp: PlayUrlResponse | null) => {
          if (this.mDestroyed) {
            return;
          }
          if (resp == null || resp.data == null || resp.data.dash == null
            || resp.data.dash.video == null || resp.data.dash.video.length === 0) {
            this.hideLoadIng();
            this.getUIContext().getPromptAction().showToast({ message: '解码偏好切换失败，请稍后重试' });
            return;
          }
          this.updateQualityInfo(resp.data);
          let mpdOpts: DashMpdOptions = {
            proxyBase: this.mDashProxyBase,
            codecPreference: AppStorage.get<string>('ohBiliCodecPreference') ?? 'avc1',
            pinQn: pinQn,
            mpdPath: '/dash.mpd?sid=' + this.mDashSid
          };
          let mpd: string = DashMpdBuilder.build(resp.data.dash, mpdOpts);
          if (mpd == '') {
            this.hideLoadIng();
            this.getUIContext().getPromptAction().showToast({ message: '解码偏好切换失败，请稍后重试' });
            return;
          }
          let dashServer: LocalDashServer = LocalDashServer.getInstance();
          dashServer.updateSessionHosts(this.mDashSid, this.collectDashSourceUrls(resp.data.dash));
          dashServer.updateSessionMpd(this.mDashSid, mpd);
          BLog.i('BiliPlayer codec preference rebuild, pref=' + mpdOpts.codecPreference
            + ', resumeMs=' + curMs);
          this.switchSourceResume(curMs);
        })
        .catch((err: BusinessError) => {
          if (this.mDestroyed) {
            return;
          }
          BLog.e('BiliPlayer codec preference err: ' + JSON.stringify(err));
          this.hideLoadIng();
          this.getUIContext().getPromptAction().showToast({ message: '解码偏好切换失败，请稍后重试' });
        });
    } catch (err) {
      BLog.e('BiliPlayer codec preference exception: ' + JSON.stringify(err));
      this.hideLoadIng();
      this.getUIContext().getPromptAction().showToast({ message: '解码偏好切换失败，请稍后重试' });
    }
  }

  /** 服务端档位回退提示（如 html5 线路最高 720P） */
  private toastQualityFallback(gotQn: number, wantedQn: number): void {
    if (gotQn <= 0 || gotQn === wantedQn) {
      return;
    }
    let gotDesc: string = '';
    for (let i = 0; i < this.mAcceptQuality.length; i++) {
      if (this.mAcceptQuality[i] === gotQn) {
        gotDesc = this.mAcceptDesc.length > i ? this.mAcceptDesc[i] : '';
        break;
      }
    }
    this.getUIContext().getPromptAction()
      .showToast({ message: '当前播放线路最高支持' + (gotDesc !== '' ? ' ' + gotDesc : '') + '，已为您切换' });
  }

  /** 记忆播放位置 + 弹幕分段对齐后带请求头切换数据源（切清晰度共用） */
  private switchSourceResume(curMs: number): void {
    this.resetStallEpisode();
    // 换源同样走 prepare：重启起播看门狗，弱网停滞时收敛到回退/重试
    this.startLoadWatchdog();
    // 关键事件：清晰度/解码重建切换前立即上报当前位置（换源后位置续接，上报不丢段）
    this.reportProgress(curMs, this.player.getDuration());
    this.startAt = curMs / 1000.0;
    // 重载期间冻结弹幕，挂起续播点：恢复播放时对齐到 curMs，避免重载期间弹幕继续走（重复/漂移）
    this.mDanmakuResumeAtMs = curMs;
    this.mDanmakuModel.pause();
    // 弹幕分段对齐（与进度条 seek 相同规则）
    if ((this.danmakuPn - 1) * DANMAKU_TIME <= curMs && this.danmakuPn * DANMAKU_TIME > curMs) {
      // 同段：重设数据源后弹幕计时随播放恢复
    } else {
      this.danmakuPn = Math.floor(curMs / DANMAKU_TIME) + 1;
    }
    let headers = new Map([
      ["User-Agent", ApiConstants.userAgent],
      ["Connection", "keep-alive"],
      ["Referer", ApiConstants.biliBase]
    ]);
    this.player.switchSource(this.mPlayUrl, headers);
  }

  /** 设置倍速并持久化（设置页"播放速度"共享该键） */
  private setPlaySpeed(speed: number): void {
    this.mSpeed = speed;
    this.player.setSpeed(speed);
    AppStorage.setOrCreate('playSpeed', this.speedLabelOf(speed));
  }

  private speedLabelOf(speed: number): string {
    if (speed === Math.round(speed)) {
      return speed.toFixed(1) + 'X';
    }
    return speed.toFixed(2) + 'X';
  }

  /** 弹幕绝对字号（vp，'25' → 25，异常值兜底 25，钳制 1-500） */
  private danmakuFontPxNum(): number {
    let v: number = parseFloat(this.danmuFontPx);
    if (isNaN(v) || v <= 0) {
      return 25;
    }
    return Math.min(Math.max(v, 1), 500);
  }

  /** 解析期弹幕字号基准（异常兜底 25，防除零） */
  private danmakuParsedFontPxBase(): number {
    return this.mDanmakuParsedFontPx > 0 ? this.mDanmakuParsedFontPx : 25;
  }

  /** 当前视频渲染高度（vp）：非全屏取 displayHeight（钳制到页宽/比例），全屏取窗口 */
  private currentVideoHeight(): number {
    if (this.aspRatio <= 0 || this.mWinW <= 0 || this.mWinH <= 0) {
      return 0;
    }
    if (this.mIsFullScreen) {
      return Math.min(this.mWinH, this.mWinW / this.aspRatio);
    }
    let natural: number = this.mWinW / this.aspRatio;
    if (this.displayHeight > 0) {
      return Math.min(this.displayHeight, natural);
    }
    return Math.min(natural, this.mWinH);
  }

  /** 同视频全屏时的渲染高度基准（方向跟随视频：横屏视频进横窗，竖屏视频进竖窗） */
  private fullscreenVideoHeight(): number {
    if (this.aspRatio <= 0 || this.mWinW <= 0 || this.mWinH <= 0) {
      return 0;
    }
    let portraitVideo: boolean = this.aspRatio < 1;
    let fsW: number = portraitVideo ? Math.min(this.mWinW, this.mWinH) : Math.max(this.mWinW, this.mWinH);
    let fsH: number = portraitVideo ? Math.max(this.mWinW, this.mWinH) : Math.min(this.mWinW, this.mWinH);
    return Math.min(fsH, fsW / this.aspRatio);
  }

  /** 弹幕缩放系数：当前/同视频全屏渲染高度比，只缩小不放大，下限 0.15 */
  private danmakuSizeFactor(): number {
    let cur: number = this.currentVideoHeight();
    let fs: number = this.fullscreenVideoHeight();
    if (cur <= 0 || fs <= 0) {
      return 1;
    }
    let factor: number = cur / fs;
    if (factor > 1) {
      factor = 1;
    }
    if (factor < 0.15) {
      factor = 0.15;
    }
    return factor;
  }

  /** 运行期弹幕缩放 = 用户设置字号/解析基准 × 播放器尺寸系数 */
  private danmakuRuntimeScale(): number {
    return this.danmakuFontPxNum() / this.danmakuParsedFontPxBase() * this.danmakuSizeFactor();
  }

  /** displayHeight 变化（折叠/展开）时合并调度弹幕缩放刷新 */
  onDisplayHeightChanged(): void {
    this.scheduleDanmakuScaleRefresh();
  }

  /** 全屏切换时合并调度弹幕缩放刷新 */
  onFullscreenChanged(): void {
    this.scheduleDanmakuScaleRefresh();
  }

  /** 弹幕缩放合并调度：连续折叠事件在 80ms 窗口内只应用一次 */
  private scheduleDanmakuScaleRefresh(): void {
    if (this.mDanmakuScaleTimer >= 0) {
      return;
    }
    this.mDanmakuScaleTimer = setTimeout(() => {
      this.mDanmakuScaleTimer = -1;
      this.applyDanmakuScaleNow();
    }, 80);
  }

  private applyDanmakuScaleNow(): void {
    if (this.mDanmakuContext == null || this.mDestroyed) {
      return;
    }
    let scale: number = this.danmakuRuntimeScale();
    this.mDanmakuStuffer.textScale = scale;
    this.mDanmakuContext.setScaleTextSize(scale);
    if (this.mDanmakuModel != null) {
      this.mDanmakuModel.forceRender();
    }
  }

  /** 描边宽度（vp，异常兜底 2，钳制 0-30） */
  private danmakuStrokeWidthNum(): number {
    let v: number = parseFloat(this.danmuStrokeWidth);
    if (isNaN(v) || v < 0) {
      return 2;
    }
    return Math.min(v, 30);
  }

  /** 投影模糊半径（vp，异常兜底 3，钳制 0-30） */
  private danmakuShadowRadiusNum(): number {
    let v: number = parseFloat(this.danmuShadowRadius);
    if (isNaN(v) || v < 0) {
      return 3;
    }
    return Math.min(v, 30);
  }

  /** 当前生效的装饰色偏好：投影模式取投影色，描边模式取描边色 */
  private danmakuActiveColorPref(): string {
    if (this.danmuRenderStyle === '投影') {
      return this.danmuShadowColor;
    }
    return this.danmuStrokeColor;
  }

  /** 当前生效的装饰色 ARGB；-1 表示按文字亮度自动黑白 */
  private danmakuActiveOrnamentColorNumber(): number {
    return ResUtils.danmakuColorValue(this.danmakuActiveColorPref());
  }

  /** 把字号/描边宽度/不透明度同步到自定义绘制层 */
  private syncDanmakuStuffer(): void {
    this.mDanmakuStuffer.textScale = this.danmakuRuntimeScale();
    this.mDanmakuStuffer.strokeWidth = this.danmakuStrokeWidthNum();
    this.mDanmakuStuffer.opacity = this.danmakuOpacityNum();
  }

  /** 把当前装饰色应用到已解析弹幕（切色/切渲染模式即时生效） */
  private applyDanmakuShadowColorToParsed(): void {
    if (this.mParser == null || this.mDanmakuModel == null || !this.mDanmakuModel.isPrepared()) {
      return;
    }
    let parsed: IDanmakus = this.mParser.getDanmakus();
    if (parsed == null) {
      return;
    }
    let items: BaseDanmaku[] = parsed.getCollection();
    if (items == null) {
      return;
    }
    let color: number = this.danmakuActiveOrnamentColorNumber();
    for (let i = 0; i < items.length; i++) {
      items[i].textShadowColor = color >= 0 ? color : ResUtils.getShadowColor(items[i].textColor);
    }
  }

  /** 弹幕显示区域高度：'1/4屏'→'25%'、'1/2屏'→'50%'、'3/4屏'→'75%' */
  private danmakuAreaPercent(): string {
    if (this.danmuDisplayArea === '1/4屏') {
      return '25%';
    }
    if (this.danmuDisplayArea === '3/4屏') {
      return '75%';
    }
    return '50%';
  }

  /** 弹幕渲染方式：'投影' → 阴影渲染；'描边' → 真实 strokeText 描边（默认） */
  private applyDanmakuRenderStyle(): void {
    if (this.mDanmakuContext == null) {
      return;
    }
    if (this.danmuRenderStyle === '投影') {
      this.mDanmakuContext.setDanmakuStyle(DANMAKU_STYLE_SHADOW, vp2px(this.danmakuShadowRadiusNum()));
    } else {
      this.mDanmakuContext.setDanmakuStyle(DANMAKU_STYLE_STROKEN, this.danmakuStrokeWidthNum());
    }
    this.syncDanmakuStuffer();
  }

  /** 弹幕不透明度（'100%' → 1.0） */
  private danmakuOpacityNum(): number {
    let v: number = parseFloat(this.danmuOpacity);
    if (isNaN(v) || v <= 0) {
      return 1.0;
    }
    return Math.min(v / 100.0, 1.0);
  }

  /** 弹幕设置变更（设置页/播放器菜单）：即时应用到弹幕上下文 */
  onDanmakuSettingsChanged(): void {
    if (this.mDanmakuContext != null) {
      // 实时候率 = 当前字号 / 解析期字号（解析器已按解析期 danmuFontPx 烘焙基准字号），
      // 再乘播放器尺寸系数（非全屏/折叠时按视频渲染高度等比缩小）
      this.mDanmakuContext.setScaleTextSize(this.danmakuRuntimeScale());
      this.mDanmakuContext.setDanmakuTransparency(this.danmakuOpacityNum());
      this.applyDanmakuRenderStyle();
      let pref: string = this.danmakuActiveColorPref();
      if (pref !== this.mLastDanmakuColorPref) {
        this.mLastDanmakuColorPref = pref;
        this.applyDanmakuShadowColorToParsed();
      }
      if (this.mDanmakuModel != null) {
        this.mDanmakuModel.forceRender();
      }
    }
  }

  private showLoadIng() {
    this.loadingVisible = true;
    this.replayVisible = false;
    this.mStallTicks = 0;
    this.startBufferTicker();
  }

  private hideLoadIng() {
    this.loadingVisible = false;
    this.replayVisible = false;
  }

  private setupNetListener(): void {
    if (this.mNetConn != null) {
      return;
    }
    this.mNetAvailable = AppStorage.get<boolean>('netIsAvailable') ?? true;
    try {
      let conn: connection.NetConnection = connection.createNetConnection();
      conn.on('netAvailable', this.mNetAvailableCb);
      conn.on('netLost', this.mNetLostCb);
      conn.on('netUnavailable', this.mNetUnavailableCb);
      conn.register(() => {
      });
      this.mNetConn = conn;
    } catch (err) {
      BLog.w('BiliPlayer net listener setup failed: ' + JSON.stringify(err));
    }
  }

  private teardownNetListener(): void {
    let conn: connection.NetConnection | null = this.mNetConn;
    this.mNetConn = null;
    if (conn == null) {
      return;
    }
    try {
      conn.unregister(() => {
      });
    } catch (err) {
      BLog.w('BiliPlayer net listener teardown failed: ' + JSON.stringify(err));
    }
  }

  private startBufferTicker(): void {
    if (this.mBufferTicker >= 0 || this.mDestroyed) {
      return;
    }
    this.mBufferTicker = setInterval(() => {
      this.onBufferTick();
    }, 1000);
  }

  private stopBufferTicker(): void {
    if (this.mBufferTicker >= 0) {
      clearInterval(this.mBufferTicker);
      this.mBufferTicker = -1;
    }
    this.mStallTicks = 0;
    this.mBufferSpeedBps = 0;
    this.mSegmentPercent = -1;
  }

  /**
   * 无进展毫秒数（真实毫秒口径）：
   * 本地文件恒为 0（不参与卡流判定）；DASH 取代理最近字节时间戳；
   * durl 用播放位置前进与否推算（位置不动即无进展）。
   */
  private stallIdleMs(): number {
    if (this.localPath != '') {
      return 0;
    }
    if (this.mDashActive) {
      let last: number = LocalDashServer.getLastByteMs();
      if (last === 0) {
        return 0;
      }
      return Math.max(0, Date.now() - last);
    }
    let pos: number = this.player.getCurrentTime();
    if (isNaN(pos)) {
      pos = 0;
    }
    if (this.mProgressMs === 0) {
      this.mProgressMs = Date.now();
      this.mLastTickPosMs = pos;
      return 0;
    }
    if (pos > this.mLastTickPosMs) {
      this.mLastTickPosMs = pos;
      this.mProgressMs = Date.now();
      return 0;
    }
    return Math.max(0, Date.now() - this.mProgressMs);
  }

  private onBufferTick(): void {
    if (this.mDestroyed || (!this.mBuffering && !this.loadingVisible)) {
      this.stopBufferTicker();
      return;
    }
    let speed: number = LocalDashServer.getSpeedBps();
    this.mBufferSpeedBps = speed;
    this.mSegmentPercent = LocalDashServer.getSegmentPercent();
    let idle: number = this.stallIdleMs();
    if (idle === 0) {
      this.mProgressMs = Date.now();
      this.mStallTicks = 0;
      this.mStallRecovering = false;
      this.noteHealthyProgress();
      return;
    }
    this.mHealthySinceMs = 0;
    this.mStallTicks = Math.ceil(idle / 1000);
    if (idle >= 3000) {
      this.mStallEpisodeActive = true;
    }
    if (idle >= 6000 && this.mStallEpisodeActive && this.stallGuardArmed()) {
      if (!this.mNetAvailable) {
        // 断网期不烧配额：等 netAvailable 联动
      } else if (!this.mStallRecoveredOnce && !this.mStallRecovering) {
        this.recoverFromStall('idle');
      } else if (this.mStallRecoveredOnce && !this.mStallRecovering && !this.mErrorRetryVisible) {
        // 配额已用尽：直接给出重试入口，不再第二次自动恢复
        this.hideLoadIng();
        this.mErrorRetryVisible = true;
      }
    }
    if (this.mStallRecovering && Date.now() - this.mStallRecoverAtMs >= 8000) {
      this.mStallRecovering = false;
      this.hideLoadIng();
      this.mErrorRetryVisible = true;
    }
  }

  /** 卡流看门狗仅对已起播的视频生效（起播阶段走既有 5s/15s 看门狗） */
  private stallGuardArmed(): boolean {
    return this.mCurSec > 0 || this.startAt > 0;
  }

  /** 健康推进：起播/恢复后连续推进满 10s 复位 episode，允许下一轮再自动恢复一次 */
  private noteHealthyProgress(): void {
    if (this.mDestroyed) {
      return;
    }
    let now: number = Date.now();
    if (this.mHealthySinceMs === 0) {
      this.mHealthySinceMs = now;
      return;
    }
    if (this.mStallEpisodeActive && now - this.mHealthySinceMs >= 10000) {
      this.mStallEpisodeActive = false;
      this.mStallRecoveredOnce = false;
      this.mStallRecovering = false;
      this.mHealthySinceMs = 0;
    }
  }

  /** 复位卡流 episode（用户主动重试/换源/切清晰度后，给下一轮一次新的自动恢复机会） */
  private resetStallEpisode(): void {
    this.mStallEpisodeActive = false;
    this.mStallRecoveredOnce = false;
    this.mStallRecovering = false;
    this.mProgressMs = Date.now();
    this.mHealthySinceMs = 0;
    this.mLastTickPosMs = 0;
  }

  /**
   * 卡流自动恢复：每个 episode 最多一次，续播位置沿用当前播放位置（不可用则最近秒快照），
   * 走全链路重试（重建 AvPlayer + 重新取流，刷新 CDN 时效地址）。
   */
  private recoverFromStall(reason: string): void {
    if (this.mDestroyed || !this.mNetAvailable || this.mStallRecoveredOnce) {
      return;
    }
    let posMs: number = this.player.getCurrentTime();
    let resumeSec: number = (isNaN(posMs) || posMs <= 0) ? this.mCurSec : posMs / 1000.0;
    if (resumeSec < 0) {
      resumeSec = 0;
    }
    this.mStallRecoveredOnce = true;
    this.mStallRecovering = true;
    this.mStallRecoverAtMs = Date.now();
    BLog.w('BiliPlayer stall recover reason=' + reason + ', resumeSec=' + resumeSec
      + ', idleMs=' + this.stallIdleMs() + ', bvid=' + this.bvid);
    this.retryFromError(resumeSec);
  }

  /** 全屏重试遮罩文案：断网/卡流如实提示，其余错误沿用通用文案 */
  private errorRetryText(): string {
    if (!this.mNetAvailable) {
      return '网络已断开，点击重试';
    }
    if (this.dashStatsVisible() && this.mStallTicks >= 3) {
      return '网络无响应，点击重试';
    }
    return '播放出错，点击重试';
  }

  private bufferStatusText(): string {
    if (!this.mNetAvailable) {
      return '网络已断开，等待重连';
    }
    if (this.mStallRecovering) {
      return '网络无响应，正在重连…';
    }
    if (this.dashStatsVisible() && this.mStallTicks >= 3) {
      return '网络无响应';
    }
    let text: string = '缓冲中 ' + Math.round(this.mBufferPercent) + '%';
    if (this.dashStatsVisible() && this.mBufferSpeedBps > 0) {
      text += ' · ' + this.formatSpeed(this.mBufferSpeedBps);
    }
    return text;
  }

  private formatSpeed(bps: number): string {
    let kb: number = bps / 1024;
    if (kb < 1024) {
      return kb.toFixed(1) + ' KB/s';
    }
    return (kb / 1024).toFixed(1) + ' MB/s';
  }

  private formatCachedMs(ms: number): string {
    let totalSec: number = Math.floor(ms / 1000);
    if (totalSec < 0) {
      totalSec = 0;
    }
    let minutes: number = Math.floor(totalSec / 60);
    let seconds: number = totalSec % 60;
    return minutes + ':' + (seconds < 10 ? '0' : '') + seconds;
  }

  private dashStatsVisible(): boolean {
    return this.mDashActive && this.localPath == '';
  }

  /**
   * 启动起播看门狗：5s 未见就绪提示"网络较慢"，15s 未见就绪触发超时恢复。
   * 真机事故：DASH 源 AVPlayer 永不 prepared 且无超时，曾卡 loading 5.5 分钟，
   * 直到系统 5400106 才被动回退——看门狗把该等待收敛到 15s。
   */
  private startLoadWatchdog(): void {
    this.clearLoadWatchdog();
    this.mLoadSlowTimer = setTimeout(() => {
      this.mLoadSlowTimer = -1;
      if (this.mDestroyed) {
        return;
      }
      this.mLoadSlow = true;
    }, LOAD_SLOW_MS);
    this.mLoadWatchdog = setTimeout(() => {
      this.mLoadWatchdog = -1;
      if (this.mDestroyed) {
        return;
      }
      this.onLoadTimeout();
    }, LOAD_WATCHDOG_MS);
  }

  /** 清理起播看门狗（就绪/失败/销毁）：两个定时器全清并复位慢提示 */
  private clearLoadWatchdog(): void {
    if (this.mLoadSlowTimer >= 0) {
      clearTimeout(this.mLoadSlowTimer);
      this.mLoadSlowTimer = -1;
    }
    if (this.mLoadWatchdog >= 0) {
      clearTimeout(this.mLoadWatchdog);
      this.mLoadWatchdog = -1;
    }
    this.mLoadSlow = false;
  }

  /**
   * 起播超时恢复：重试遮罩已显示则不再叠加；
   * DASH 激活且未回退过 → 自动回退 durl 续播，否则收敛重试遮罩并提示网络异常
   */
  private onLoadTimeout(): void {
    if (this.mErrorRetryVisible) {
      return;
    }
    BLog.e('BiliPlayer load timeout bvid=' + this.bvid + ', dash=' + this.mDashActive
      + ', fallbackUsed=' + this.mDashFallbackUsed);
    if (this.mDashActive && !this.mDashFallbackUsed) {
      this.fallbackFromDashOnError();
      return;
    }
    this.hideLoadIng();
    this.mErrorRetryVisible = true;
    this.getUIContext().getPromptAction().showToast({ message: '加载超时，请检查网络' });
  }

  /**
   * 恢复播放时恢复弹幕：换源续播（切清晰度）存在挂起点则对齐到该点起播，
   * 避免重载期间弹幕继续推进造成的重复/时间轴漂移；无挂起点按暂停位置恢复
   */
  private resumeDanmakuAfterSourceSwitch(): void {
    if (this.mDanmakuResumeAtMs >= 0) {
      if (!this.mDanmakuModel.isPrepared()) {
        // 弹幕分段仍在拉取：保留挂起点，待 prepared() 回调按位置起播
        return;
      }
      let offset: number = this.mDanmakuResumeAtMs - (this.danmakuPn - 1) * DANMAKU_TIME;
      if (offset < 0) {
        offset = 0;
      }
      this.mDanmakuResumeAtMs = -1;
      this.mDanmakuModel.start(offset);
      return;
    }
    // 普通恢复：按视频当前进度对齐起播。库 resume() 内部有 100~400ms 延迟重试链，
    // 每次暂停恢复会让弹幕累计滞后约 1s；直接 start(offset) 一次定位到位。
    // PLAY 回调瞬间 avplayer 位置可能仍是旧值（重播/换源后），延迟一拍再读真实进度
    if (this.mDanmakuModel.isPrepared()) {
      this.alignDanmakuSoon('play');
    } else {
      // 弹幕数据/视图尚未就绪：交给库内部重试，prepared() 回调会再按进度对齐
      this.mDanmakuModel.resume();
    }
  }

  /** 延迟一拍对齐弹幕（等 avplayer 位置刷新，避免重播瞬间读到陈旧进度） */
  private alignDanmakuSoon(reason: string): void {
    setTimeout(() => {
      if (this.mDestroyed) {
        return;
      }
      this.alignDanmakuToVideo(reason);
    }, 250);
  }

  /**
   * 将弹幕时间轴锚定到视频当前进度（应用侧漂移守护）。
   * 弹幕引擎按墙钟计时，锁屏/进程冻结/缓冲/起播延迟都会使两者漂移；
   * 跨分段时交给 danmakuPn @Watch 重新拉取，prepared() 回调会再次对齐。
   */
  private alignDanmakuToVideo(reason: string): void {
    if (this.mDestroyed || this.mDanmakuModel == null || !this.mDanmakuModel.isPrepared()) {
      return;
    }
    if (this.mState != IPlayStatus.PLAY) {
      // 仅播放态对齐；暂停/拖动/换源期间各自的路径已处理
      return;
    }
    if (this.mDanmakuResumeAtMs >= 0) {
      // 换源挂起点优先，由 resumeDanmakuAfterSourceSwitch 处理
      return;
    }
    let videoMs: number = this.player.getCurrentTime();
    if (isNaN(videoMs) || videoMs < 0) {
      return;
    }
    let pn: number = Math.floor(videoMs / DANMAKU_TIME) + 1;
    if (pn !== this.danmakuPn) {
      this.danmakuPn = pn;
      return;
    }
    let offset: number = videoMs - (this.danmakuPn - 1) * DANMAKU_TIME;
    if (offset < 0) {
      offset = 0;
    }
    BLog.i('BiliPlayer danmaku align reason=' + reason + ', offset=' + Math.floor(offset));
    this.mDanmakuModel.start(offset);
  }

  private showRePlay() {
    this.loadingVisible = false;
    // 播完进入端屏时自动解除锁定：端屏需要交互（重播/推荐），
    // 避免锁定拦截层覆盖端屏导致点击全部失效
    this.mIsLocked = false;
    // 端屏期间控制栏被端屏层压住不可交互：强制收起，避免残留死控件
    this.mIsShowCtl = false;
    this.replayVisible = true;
    this.loadReplayRelated();
  }

  /** 过滤相关源中的内部占位项（VideoInfoView/VideoTopBar）、空标题与重复 bvid */
  private filterReplayRelated(all: BaseVideo[]): BaseVideo[] {
    let out: BaseVideo[] = [];
    let seen: Set<string> = new Set();
    for (let i = 0; i < all.length; i++) {
      let bvid: string = all[i].bvid ?? '';
      let title: string = all[i].title ?? '';
      if (bvid.startsWith('BV') && title !== '' && !seen.has(bvid)) {
        seen.add(bvid);
        out.push(all[i]);
      }
    }
    return out;
  }

  /** 播完端屏：读取页面已加载的相关推荐；为空时补拉一次 */
  private loadReplayRelated(): void {
    if (this.bvid === '') {
      // 无有效 bvid（如番剧特殊页）：不发无意义补拉
      this.mReplayRelated = [];
      return;
    }
    let cached: BaseVideo[] = this.filterReplayRelated(DataSourceManager.getRelatedSource(this.bvid).getAllData());
    this.mReplayRelated = cached;
    if (cached.length > 0) {
      return;
    }
    ApiManager.getInstance().requestRelated(this.bvid).then(() => {
      if (this.mDestroyed || !this.replayVisible) {
        return;
      }
      this.mReplayRelated = this.filterReplayRelated(DataSourceManager.getRelatedSource(this.bvid).getAllData());
    }).catch((err: Error) => {
      BLog.e('BiliPlayer load replay related failed: ' + err.message);
    });
  }

  /**
   * 字幕状态清理（切歌/释放）：停 ticker 并清空选项/句/浮层与异步防串台标记。
   * 不改动 AppStorage 中的字幕语言偏好（跨视频记忆由选择逻辑自行回退）。
   */
  private resetSubtitleState(): void {
    this.stopSubtitleTicker();
    this.mSubtitleCid = 0;
    this.mSubtitleActiveLan = '';
    this.mSubtitleCues = [];
    this.mSubtitleOptions = [];
    this.mSubtitleText = '';
  }

  private stopSubtitleTicker(): void {
    if (this.mSubtitleTicker >= 0) {
      clearInterval(this.mSubtitleTicker);
      this.mSubtitleTicker = -1;
    }
  }

  /** 启动字幕 ticker：250ms 读取播放进度，命中句更新浮层文本、未命中清空；非播放中不更新 */
  private startSubtitleTicker(): void {
    if (this.mSubtitleTicker >= 0) {
      return;
    }
    this.mSubtitleTicker = setInterval(() => {
      if (this.mDestroyed) {
        this.stopSubtitleTicker();
        return;
      }
      if (this.mState != IPlayStatus.PLAY) {
        return;
      }
      let t: number = this.player.getCurrentTime() / 1000;
      if (t < 0) {
        t = 0;
      }
      let text: string = this.findSubtitleTextAt(t);
      if (text !== this.mSubtitleText) {
        this.mSubtitleText = text;
      }
    }, SUBTITLE_TICKER_INTERVAL);
  }

  /** 查找 [from, to) 覆盖播放秒 t 的字幕句文本（cues 按 from 升序，未命中返回 ''） */
  private findSubtitleTextAt(t: number): string {
    let cues: SubtitleCue[] = this.mSubtitleCues;
    for (let i = 0; i < cues.length; i++) {
      let cue: SubtitleCue = cues[i];
      if (cue.from > t) {
        // 升序排列：后续句开始时间更晚，均不会命中
        break;
      }
      if (t < cue.to) {
        return cue.content;
      }
    }
    return '';
  }

  /**
   * 字幕列表加载：仅普通视频（非本地/非番剧）且 cid>0；
   * mSubtitleCid 按 cid 去重（清晰度切换/看门狗回退/页面回显等重复 initPlay 不重复拉取）。
   * 首次进入（无语言偏好）自动开启最佳中文字幕并写入记忆键；用户关闭（''）则保持关闭。
   */
  private loadSubtitles(cid: number): void {
    if (this.mDestroyed || this.localPath != '' || this.epId > 0 || cid <= 0) {
      return;
    }
    if (this.mSubtitleCid === cid) {
      return;
    }
    this.mSubtitleCid = cid;
    BLog.i('BiliPlayer loadSubtitles bvid:' + this.bvid + ', cid:' + cid);
    ApiManager.getInstance().requestPlayerSubtitles(this.bvid, cid).then((items: SubtitleItem[]) => {
      if (this.mDestroyed || this.mSubtitleCid !== cid) {
        return;
      }
      this.mSubtitleOptions = items;
      if (!AppStorage.has('ohBiliSubtitleLang') || this.mSubtitleLang === SUBTITLE_LANG_UNSET) {
        // 首次进入（无键；@StorageLink 会以哨兵默认值建键）：自动开启最佳中文字幕
        this.autoSelectChineseSubtitle();
        return;
      }
      this.applySubtitleSelection();
    }).catch((err: BusinessError) => {
      BLog.w('BiliPlayer loadSubtitles failed: ' + JSON.stringify(err));
    });
  }

  /** 首次进入自动选择最佳中文字幕并写入记忆键（写入触发 @Watch 统一走选择/加载链路）；无中文字幕不写键 */
  private autoSelectChineseSubtitle(): void {
    let best: SubtitleItem | null = this.pickBestChineseSubtitle(this.mSubtitleOptions);
    if (best == null) {
      this.mSubtitleActiveLan = '';
      this.mSubtitleCues = [];
      this.mSubtitleText = '';
      return;
    }
    let lan: string = best.lan ?? '';
    if (lan === '') {
      return;
    }
    BLog.i('BiliPlayer auto select subtitle lan:' + lan);
    AppStorage.setOrCreate('ohBiliSubtitleLang', lan);
  }

  /** 语言变化（@Watch）/列表到达：清空旧句后重新选择并下载字幕句 */
  private applySubtitleSelection(): void {
    this.stopSubtitleTicker();
    this.mSubtitleCues = [];
    this.mSubtitleText = '';
    this.mSubtitleActiveLan = '';
    if (this.mSubtitleLang === '' || this.mSubtitleLang === SUBTITLE_LANG_UNSET) {
      return;
    }
    let matched: SubtitleItem | null = this.findSubtitleByLan(this.mSubtitleLang);
    if (matched == null) {
      // 记忆语言在本视频不存在：回退最佳中文字幕渲染，但不覆盖已持久化的偏好
      matched = this.pickBestChineseSubtitle(this.mSubtitleOptions);
      if (matched == null) {
        return;
      }
    }
    let lan: string = matched.lan ?? '';
    let url: string = matched.subtitle_url ?? '';
    if (lan === '' || url === '') {
      return;
    }
    this.mSubtitleActiveLan = lan;
    let cid: number = this.mSubtitleCid;
    ApiManager.getInstance().requestSubtitleCues(url).then((cues: SubtitleCue[]) => {
      if (this.mDestroyed || this.mSubtitleCid !== cid || this.mSubtitleActiveLan !== lan) {
        return;
      }
      this.mSubtitleCues = cues;
      if (cues.length > 0) {
        this.startSubtitleTicker();
      }
    }).catch((err: BusinessError) => {
      BLog.w('BiliPlayer requestSubtitleCues failed: ' + JSON.stringify(err));
    });
  }

  /** 字幕语言 @Watch：重新选择并下载字幕句 */
  private onSubtitleLangChanged(): void {
    this.applySubtitleSelection();
  }

  /** 字幕语言切换（选择面板回调）：写入 AppStorage 记忆键（写入即触发 @Watch 重载） */
  private setSubtitleLang(lan: string): void {
    AppStorage.setOrCreate('ohBiliSubtitleLang', lan);
  }

  private findSubtitleByLan(lan: string): SubtitleItem | null {
    for (let i = 0; i < this.mSubtitleOptions.length; i++) {
      let item: SubtitleItem = this.mSubtitleOptions[i];
      if ((item.lan ?? '') === lan) {
        return item;
      }
    }
    return null;
  }

  /**
   * 最佳中文字幕：lan 小写以 zh / ai-zh 开头；
   * 优先级 ai_type===0 / type===0（CC 字幕） > 非 AI 字幕 > AI/未知，同级取列表首个。
   */
  private pickBestChineseSubtitle(items: SubtitleItem[]): SubtitleItem | null {
    let best: SubtitleItem | null = null;
    let bestRank: number = 99;
    for (let i = 0; i < items.length; i++) {
      let item: SubtitleItem = items[i];
      let lan: string = (item.lan ?? '').toLowerCase();
      if (!lan.startsWith('zh') && !lan.startsWith('ai-zh')) {
        continue;
      }
      if (item.subtitle_url == null || item.subtitle_url === '') {
        continue;
      }
      let rank: number = 2;
      if (!lan.startsWith('ai-')) {
        rank = 1;
      }
      if (item.ai_type === 0 || item.type === 0) {
        rank = 0;
      }
      if (rank < bestRank) {
        bestRank = rank;
        best = item;
      }
    }
    return best;
  }

  private initPlay(url: string, strategy?: media.PlaybackStrategy) {
    this.loadSubtitles(this.cid);
    let thisClass = this;
    // 起播看门狗：prepare 不回调/弱网停滞时 15s 内收敛到回退或重试，不再无限 loading
    this.startLoadWatchdog();
    // 全新起播：复位缓冲反馈，避免进度条轨道/胶囊残留上一个视频的百分比
    this.mBufferPercent = 0;
    this.mBuffering = false;
    this.mBufferSpeedBps = 0;
    this.mSegmentPercent = -1;
    this.mBufferCardVisible = false;
    // 全新起播：清掉历史换源挂起点
    this.mDanmakuResumeAtMs = -1;
    // 全新起播：历史进度心跳重新计窗
    this.mCurSec = 0;
    this.mLastReportSec = -1;
    this.mCachedMs = 0;
    this.player.setOnTimeUpdateCallback({
      onTimeUpdate(current: number, total: number) {
        if (total > 0) {
          thisClass.slideEnable = true;
          let curPercent = current / total;
          let pos = curPercent * 100;
          thisClass.progressValue = pos;

          if (current != 0 && thisClass.danmakuPn * DANMAKU_TIME < current) {
            thisClass.danmakuPn = Math.floor(current / DANMAKU_TIME) + 1;
          }
          // 历史进度心跳：15s 间隔触发上报（<5s/片尾抑制与同秒去重在 reportProgress 内）；
          // 回退跳转（curSec < 上报秒）也触发一次，重置计窗防心跳长时间静默
          thisClass.mCurSec = Math.floor(current / 1000);
          thisClass.noteHealthyProgress();
          let syncNow: number = Date.now();
          if (syncNow - thisClass.mLastDanmakuGuardMs >= 3000) {
            thisClass.mLastDanmakuGuardMs = syncNow;
            let dmAbs: number = thisClass.mDanmakuModel.getCurrentTime() + (thisClass.danmakuPn - 1) * DANMAKU_TIME;
            if (thisClass.mState == IPlayStatus.PLAY && !thisClass.mBuffering
              && thisClass.mDanmakuResumeAtMs < 0 && !thisClass.mDanmakuModel.isPaused()
              && !isNaN(dmAbs) && Math.abs(dmAbs - current) > 3000) {
              // 漂移守护（锁屏冻结/恢复延迟/倍速等兜底）：超过 3s 直接按视频进度重锚
              thisClass.alignDanmakuToVideo('drift');
            }
          }
          let nowMs: number = Date.now();
          if (nowMs - thisClass.mAVStatePushMs >= 1000) {
            thisClass.mAVStatePushMs = nowMs;
            thisClass.updateAVPlaybackState(true);
          }
          if (thisClass.mCurSec - thisClass.mLastReportSec >= HistoryProgressService.HEARTBEAT_INTERVAL_SEC
            || thisClass.mCurSec < thisClass.mLastReportSec) {
            thisClass.reportProgress(current, total);
          }
        }
      }
    });
    this.player.setOnTimeStrUpdateCallback({
      onTimeStrUpdate(current: string, total: string) {
        thisClass.currentTime = current;
        thisClass.totalTime = total;
      }
    });
    this.player.setOnSizeChangeCallback({
      OnSizeChange(width: number, height: number) {
        if (width > 0 && height > 0) {
          thisClass.aspRatio = width / height;
          thisClass.onVideoRatioChange(thisClass.aspRatio);
          if (thisClass.mActive) {
            thisClass.applyRotationPolicy();
          }
          thisClass.scheduleDanmakuScaleRefresh();
        }
      }
    });
    this.player.setOnBufferingUpdateCallback(new BufferingUpdateCallback(
      (kind: BufferingKind, value: number) => {
        if (thisClass.mDestroyed) {
          return;
        }
        if (kind == BufferingKind.START) {
          thisClass.mBuffering = true;
          thisClass.mStallTicks = 0;
          thisClass.startBufferTicker();
          // 缓冲停滞：视频时间冻结，弹幕墙钟仍在走，先冻结弹幕防漂移
          thisClass.mDanmakuModel.pause();
        } else if (kind == BufferingKind.END) {
          thisClass.mBuffering = false;
          if (!thisClass.loadingVisible) {
            thisClass.stopBufferTicker();
          }
          if (thisClass.mState == IPlayStatus.PLAY) {
            // 缓冲结束按视频进度重新对齐起播（停滞期间可能已冻结数秒）
            thisClass.alignDanmakuToVideo('bufferend');
          }
        } else if (kind == BufferingKind.PERCENT) {
          thisClass.mBufferPercent = value;
        } else if (kind == BufferingKind.CACHED_DURATION) {
          // 已缓存时长相对当前位置（ms）：缓冲轨道终点 = 当前位置 + 缓存量
          thisClass.mCachedMs = value;
          let duration: number = thisClass.player.getDuration();
          if (duration > 0) {
            let pct: number = (thisClass.player.getCurrentTime() + value) / duration * 100;
            thisClass.mBufferPercent = Math.min(100, pct);
          }
        }
      }));
    this.player.setOnStateChangeCallback({
      OnStateChange(status: IPlayStatus) {
        if (thisClass.mDestroyed) {
          // 页面已销毁：迟到的状态回调一律忽略（播放器内部已由 release 兜底）
          return;
        }
        thisClass.mState = status;
        if (status == IPlayStatus.INIT) {
          thisClass.mFirst = true;
          thisClass.showLoadIng();
        } else if (status == IPlayStatus.PREPARED) {
          thisClass.mFirst = false;
          thisClass.clearLoadWatchdog();
          thisClass.hideLoadIng();
          if (thisClass.mSpeed != 1.0) {
            thisClass.player.setSpeed(thisClass.mSpeed);
          }
          if (thisClass.playMode == PlayMode.LOOP_ONE) {
            thisClass.player.setLoop(true);
          }
          if (thisClass.startAt > 0) {
            // 续播：seek 到上次观看进度，seek 完成后播放器自动恢复播放
            BLog.i('BiliPlayer resume seekTo: ' + thisClass.startAt + 's');
            thisClass.player.seekTo(thisClass.startAt * 1000);
            thisClass.startAt = 0;
          }
        } else if (status == IPlayStatus.PLAY) {
          thisClass.clearLoadWatchdog();
          thisClass.mBuffering = false;
          // 迟到恢复播放（如 16s 后才 prepared）：清掉可能残留的重试遮罩
          thisClass.mErrorRetryVisible = false;
          thisClass.hideLoadIng();
          thisClass.resumeDanmakuAfterSourceSwitch();
          thisClass.ensureAVSession();
          // 建会话竞态/首次 setAVMetadata 偶发失败兜底重推（幂等）
          thisClass.updateAVSessionMetadata();
          thisClass.updateAVPlaybackState(true);
          thisClass.startBackgroundTaskIfBackground();
        } else if (status == IPlayStatus.PAUSE) {
          thisClass.mBuffering = false;
          thisClass.hideLoadIng();
          thisClass.mDanmakuModel.pause();
          // 关键事件：暂停立即上报当前进度（手动暂停与页内跳转/退出前的暂停收敛于此）
          thisClass.reportProgress(thisClass.mCurSec * 1000, thisClass.player.getDuration());
          thisClass.updateAVPlaybackState(false);
          thisClass.stopBackgroundTask();
        } else if (status == IPlayStatus.ERROR) {
          thisClass.clearLoadWatchdog();
          thisClass.mBuffering = false;
          thisClass.hideLoadIng();
          // 弹幕与画面同步停止：ERROR 后不再渲染任何弹幕帧（SC-004，防"只有弹幕在动"）
          thisClass.mDanmakuModel.pause();
          thisClass.updateAVPlaybackState(false);
          thisClass.stopBackgroundTask();
          if (thisClass.mDashActive && !thisClass.mDashFallbackUsed) {
            // DASH 播放异常：自动回退 durl 续播（不弹错误遮罩）
            thisClass.fallbackFromDashOnError();
          } else if (!thisClass.mFallbackInFlight) {
            // durl 链路失败/自动回退已用尽：展示重试遮罩（替代原 toast，提供明确重试入口）；
            // 回退进行中旧实例迟到的 ERROR 不弹遮罩，避免覆盖随后成功的 durl 播放
            thisClass.mErrorRetryVisible = true;
          }
        } else if (status == IPlayStatus.DONE) {
          thisClass.clearLoadWatchdog();
          thisClass.mBuffering = false;
          thisClass.updateAVPlaybackState(false);
          if (!thisClass.onPlayFinished()) {
            // 未被切歌接管：释放长时任务并显示重播遮罩（现状行为）；接管时遮罩由换源流程 replayVisible=false 复位
            thisClass.stopBackgroundTask();
            thisClass.showRePlay();
            thisClass.slideEnable = false;
          }
          // 已被切歌接管：长时任务不在此释放，保活穿越异步切歌窗口（弱网后台切歌防系统挂起）；
          // 新视频 PLAY 时 startBackgroundTaskIfBackground 幂等续期，未接管路径行为不变
        }
      }
    });
    this.showLoadIng();
    this.setDataSource(url, strategy);
  }

  private setDataSource(url: string, strategy?: media.PlaybackStrategy) {
    let headers = new Map([
      ["User-Agent", ApiConstants.userAgent],
      ["Connection", "keep-alive"],
      ["Referer", ApiConstants.biliBase]
    ]);
    this.player.setDataSource(url, headers, strategy);
  }

  private initDanmaku(source: ProtoSource) {
    let maxLinesPair: Map<number, number> = new Map();
    maxLinesPair.set(BaseDanmaku.TYPE_SCROLL_RL, 20); // 滚动弹幕最大显示5行
    // 设置是否禁止重叠
    let overlappingEnablePair: Map<number, boolean> = new Map();
    overlappingEnablePair.set(BaseDanmaku.TYPE_SCROLL_RL, true);
    overlappingEnablePair.set(BaseDanmaku.TYPE_FIX_TOP, true);
    this.mDanmakuContext = DanmakuContext.create();
    this.mDanmakuContext
      .setDuplicateMergingEnabled(false)
      .setScrollSpeedFactor(1.2)
      // 不透明度来自用户设置（与设置页/播放器菜单共享键）；字号由解析器按 danmuFontPx 烘焙
      .setDanmakuTransparency(this.danmakuOpacityNum())
      .setCacheStuffer(this.mDanmakuStuffer, this.mCacheStufferAdapter) // 图文混排 + 真实描边绘制层
      .setMaximumLines(maxLinesPair)
      .preventOverlapping(overlappingEnablePair)
      .setDanmakuMargin(40);
    let that = this
    if (this.mDanmakuModel != null) {
      this.mParser = this.createParser(source);
      // 记录解析期字号基准：后续滑条变更按「当前/解析期」比率先即时生效
      this.mDanmakuParsedFontPx = this.danmakuFontPxNum();
      // 新建 DanmakuContext 默认缩放 1.0：立即应用运行时缩放系数（渲染尺寸比例），
      // 避免弹幕列表晚于布局变更返回时字号错乱，直至下一次无关触发才恢复
      this.mDanmakuContext.setScaleTextSize(this.danmakuRuntimeScale());
      // 渲染方式/粗细依赖解析期字号基准，基准写入后再应用
      this.applyDanmakuRenderStyle();
      this.mLastDanmakuColorPref = this.danmakuActiveColorPref();
      this.mDanmakuModel.setCallback(new class implements Callback {
        public updateTimer(timer: DanmakuTimer): void {
        }

        public drawingFinished(): void {

        }

        public danmakuShown(danmaku: BaseDanmaku): void {
        }

        public prepared(): void {
          if (that.mState == IPlayStatus.PLAY) {
            if (that.mDanmakuResumeAtMs >= 0) {
              // 换源续播挂起点：对齐到视频当前进度起播（防分段重置到 0 后重复）
              let offset: number = that.mDanmakuResumeAtMs - (that.danmakuPn - 1) * DANMAKU_TIME;
              if (offset < 0) {
                offset = 0;
              }
              that.mDanmakuResumeAtMs = -1;
              that.mDanmakuModel.start(offset);
            } else {
              // 首次加载/分段切换完成：按视频当前进度起播（避免分段从 0 起播造成超前/重复）
              that.alignDanmakuToVideo('prepared');
            }
          }
        }
      });

      this.mDanmakuModel.setOnDanmakuClickListener(new class implements OnDanmakuClickListener {
        onDanmakuClick(danmakus: IDanmakus): boolean {
          BLog.i('DFM onDanmakuClick: danmakus size:' + danmakus.size())
          let latest: BaseDanmaku = danmakus.last()
          if (null != latest) {
            BLog.i('DFM onDanmakuClick: text of latest danmaku:' + latest.text)
            return true
          }
          return false
        };

        onDanmakuLongClick(danmakus: IDanmakus): boolean {
          return false
        };

        onViewClick(view: IDanmakuView): boolean {
          return false
        };
      })
      this.mDanmakuModel.prepare(this.mParser, this.mDanmakuContext);
      this.mDanmakuModel.showFPS(false);
      if (!this.mIsShowDanmaku) {
        // 设置页"默认打开弹幕"关闭：初始隐藏
        this.mDanmakuModel.setVisibility(false);
      }
    }
  }

  private updateDanmaku(source: ProtoSource) {
    if (this.mDanmakuModel != null) {
      this.mParser = this.createParser(source);
      // 重新解析已按当前 danmuFontPx 烘焙字号：更新基准并把运行时缩放
      // （设置字号/解析基准 × 播放器渲染尺寸系数）重新应用，避免重解析后丢失比例
      this.mDanmakuParsedFontPx = this.danmakuFontPxNum();
      if (this.mDanmakuContext != null) {
        this.mDanmakuContext.setScaleTextSize(this.danmakuRuntimeScale());
      }
      this.applyDanmakuRenderStyle();
      this.mLastDanmakuColorPref = this.danmakuActiveColorPref();
      this.mDanmakuModel.prepare(this.mParser, this.mDanmakuContext);
    }
  }

  /**
   * 打开弹幕输入条：未登录引导登录
   */
  private openDanmakuInput(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    this.mDanmakuInputVisible = true;
    // 输入条条件挂载后自动聚焦拉起输入法：defaultFocus 仅页面首次加载生效，
    // 条件分支挂载的输入框需 FocusController.requestFocus 主动聚焦
    setTimeout(() => {
      if (!this.mDestroyed && this.mDanmakuInputVisible) {
        try {
          this.getUIContext().getFocusController().requestFocus('danmakuInputField');
        } catch (err) {
          BLog.e('BiliPlayer requestFocus danmaku input failed: ' + JSON.stringify(err));
        }
      }
    }, 120);
  }

  private closeDanmakuInput(): void {
    this.mDanmakuInputVisible = false;
  }

  /**
   * 发送弹幕：当前播放位置（毫秒）提交服务端，成功后本地即时上屏
   */
  private sendDanmaku(): void {
    if (this.mDanmakuSending) {
      return;
    }
    let text: string = this.mDanmakuInputText.trim();
    if (text.length == 0) {
      this.getUIContext().getPromptAction().showToast({ message: '弹幕内容不能为空' });
      return;
    }
    if (this.cid <= 0) {
      this.getUIContext().getPromptAction().showToast({ message: '视频信息未就绪，请稍后再试' });
      return;
    }
    this.mDanmakuSending = true;
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.mDanmakuSending = false;
        this.getUIContext().getPromptAction().showToast({ message: '视频信息获取失败，请重试' });
        return;
      }
      let progressMs: number = this.player.getCurrentTime();
      ApiManager.getInstance().sendDanmaku(this.cid, aid, text, progressMs, 1)
        .then((code: number) => {
          this.mDanmakuSending = false;
          if (code == 0) {
            this.getUIContext().getPromptAction().showToast({ message: '弹幕发送成功' });
            this.mDanmakuInputText = '';
            this.mDanmakuInputVisible = false;
            this.showDanmakuLocally(text);
            return;
          }
          if (code == -101) {
            this.getUIContext().getPromptAction().showToast({ message: '登录已失效，请重新登录' });
            NavHelper.goLogin();
            return;
          }
          this.getUIContext().getPromptAction().showToast({ message: '弹幕发送失败，请重试' });
        })
        .catch(() => {
          this.mDanmakuSending = false;
          this.getUIContext().getPromptAction().showToast({ message: '弹幕发送失败，请重试' });
        });
    }).catch(() => {
      this.mDanmakuSending = false;
      this.getUIContext().getPromptAction().showToast({ message: '视频信息获取失败，请重试' });
    });
  }

  /**
   * 发送成功后本地即时上屏：isLive 弹幕进实时渲染队列立即滚入；
   * time 取弹幕视图当前播放时刻（分段相对），使其落入当前屏幕渲染窗口；
   * 字号/描边样式与 DanmakuParser 解析规则一致
   */
  private showDanmakuLocally(text: string): void {
    if (this.mDanmakuContext == null || this.mDanmakuModel == null) {
      return;
    }
    let item: BaseDanmaku = this.mDanmakuContext.mDanmakuFactory
      .createDanmakuByContext(BaseDanmaku.TYPE_SCROLL_RL, this.mDanmakuContext);
    if (item == null) {
      return;
    }
    item.isLive = true;
    item.setTime(this.mDanmakuModel.getCurrentTime());
    item.text = text;
    item.textColor = 0xffffff;
    // 与 DanmakuParser 解析规则一致：按解析期基准字号烘焙 px，
    // 绘制时随实时候率（当前/解析期）缩放到当前 danmuFontPx，避免双重放大
    item.textSize = vp2px(this.danmakuParsedFontPxBase());
    let fixedColor: number = this.danmakuActiveOrnamentColorNumber();
    item.textShadowColor = fixedColor >= 0 ? fixedColor : ResUtils.getShadowColor(item.textColor);
    DanmakuUtils.fillText(item, item.text);
    this.mDanmakuModel.addDanmaku(item);
  }

  /**
   * 上报历史进度（fire-and-forget，不阻塞播放）：
   * 抑制规则——播放 <5s 直接返回（快速划过不写历史）；
   * 距结尾 <30s 按完整时长上报（视为看完）；
   * 与上次上报同秒去重（暂停回调与退出钩子同秒收敛为一次网络请求）。
   * @param current 当前播放位置（毫秒）
   * @param total 总时长（毫秒）
   */
  private reportProgress(current: number, total: number): void {
    let curSec: number = Math.floor(current / 1000);
    let totalSec: number = Math.floor(total / 1000);
    if (curSec < HistoryProgressService.MIN_PLAY_SEC) {
      return;
    }
    if (curSec == this.mLastReportSec) {
      return;
    }
    let progressSec: number = curSec;
    if (totalSec > 0 && totalSec - curSec < HistoryProgressService.NEAR_END_SEC) {
      progressSec = totalSec;
    }
    // realtime：本次与上次上报的间隔秒（本视频首次上报取当前进度）
    let lastReportSec: number = this.mLastReportSec;
    let realtimeSec: number = lastReportSec >= 0 ? Math.max(curSec - lastReportSec, 1) : curSec;
    this.mLastReportSec = curSec;
    let aid: number = this.mAid;
    if (aid <= 0) {
      // aid 未解析：经 archive/stat 回填（失败放弃本次，由后续心跳重试）
      this.resolveAid().then((resolved: number) => {
        if (resolved <= 0) {
          BLog.w('BiliPlayer reportProgress skip: aid unresolved, bvid=' + this.bvid);
          return;
        }
        HistoryProgressService.report(this.bvid, resolved, this.cid, progressSec, realtimeSec);
      });
      return;
    }
    HistoryProgressService.report(this.bvid, aid, this.cid, progressSec, realtimeSec);
  }

  /**
   * 解析视频 aid：番剧场景直接取详情页传入的集 aid；
   * BaseVideo 场景下经 archive/stat 接口获取（结果缓存）
   */
  private async resolveAid(): Promise<number> {
    if (this.mAid > 0) {
      return this.mAid;
    }
    if (this.epId > 0 && this.bangumiAid > 0) {
      this.mAid = this.bangumiAid;
      return this.mAid;
    }
    let response = await ApiManager.getInstance().requestArchiveStat(this.bvid);
    if (response != null && response.data != null && response.data.aid != null) {
      this.mAid = response.data.aid;
      return this.mAid;
    }
    return 0;
  }

  /** 底部设置弹层：主菜单 / 弹幕设置 / 清晰度选择 / 播放速度 */
  @Builder
  playerSettingsSheet() {
    Column() {
      Row() {
        if (this.mSheetMode !== 'menu') {
          // 白底弹层用深色返回箭头（ic_player_back_bold 为白色，白底不可见）
          Image($r('app.media.ic_page_back'))
            .width(20)
            .height(20)
            .onClick(() => {
              this.mSheetMode = 'menu';
            })
        }
        Text(this.sheetTitle())
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(theme.textPrimary)
          .margin({ left: this.mSheetMode !== 'menu' ? 8 : 0 })
        Blank()
      }
      .width('100%')
      .height(48)
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)
      Divider()
        .color(theme.divider)
        .margin({ left: 16, right: 16 })
      this.settingsPanes()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(theme.surfaceElevated)
  }

  @Builder
  settingsPanes() {
    Scroll() {
      Column() {
        if (this.mSheetMode === 'menu') {
          this.menuPane()
        } else if (this.mSheetMode === 'danmaku') {
          this.danmakuPane()
        } else if (this.mSheetMode === 'quality') {
          this.qualityPane()
        } else if (this.mSheetMode === 'subtitle') {
          this.subtitlePane()
        } else if (this.mSheetMode === 'codec') {
          this.codecPane()
        } else {
          this.speedPane()
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 16 })
    }
    .layoutWeight(1)
    .edgeEffect(EdgeEffect.Spring)
  }

  private sheetTitle(): string {
    if (this.mSheetMode === 'danmaku') {
      return '弹幕设置';
    }
    if (this.mSheetMode === 'quality') {
      return '清晰度选择';
    }
    if (this.mSheetMode === 'subtitle') {
      return '字幕选择';
    }
    if (this.mSheetMode === 'codec') {
      return '解码偏好';
    }
    if (this.mSheetMode === 'speed') {
      return '播放速度';
    }
    return '播放设置';
  }

  @Builder
  menuPane() {
    Column() {
      this.menuRow('弹幕设置', '', () => {
        this.mSheetMode = 'danmaku';
        this.resetCtlHideTimer();
      })
      this.menuRow('清晰度选择', this.currentQualityDesc(), () => {
        this.mSheetMode = 'quality';
        this.resetCtlHideTimer();
      })
      this.menuRow('字幕选择', this.subtitleLabel(), () => {
        this.mSheetMode = 'subtitle';
        this.resetCtlHideTimer();
      })
      this.menuRow('播放速度', this.speedLabel(), () => {
        this.mSheetMode = 'speed';
        this.resetCtlHideTimer();
      })
      this.menuRow('解码偏好', this.codecLabel(), () => {
        this.mSheetMode = 'codec';
        this.resetCtlHideTimer();
      })
    }
    .width('100%')
  }

  @Builder
  menuRow(title: string, value: string, onTap: () => void) {
    Row() {
      Text(title)
        .fontSize(15)
        .fontColor(theme.textPrimary)
      Blank()
      if (value !== '') {
        Text(value)
          .fontSize(13)
          .fontColor(theme.textTertiary)
          .margin({ right: 4 })
          .maxLines(1)
      }
      Text('›')
        .fontSize(18)
        .fontColor(theme.iconSecondary)
    }
    .width('100%')
    .height(48)
    .onClick(() => {
      onTap();
    })
  }

  /** 字幕选择面板：关闭 + 各语言选项（AI 字幕追加灰色 AI 角标），点选即切换并收起 */
  @Builder
  subtitlePane() {
    Column() {
      Row() {
        Text('关闭')
          .fontSize(15)
          .fontColor(this.mSubtitleLang === '' ? theme.brandPrimary : theme.textPrimary)
        Blank()
        if (this.mSubtitleLang === '') {
          Text('✓')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(theme.brandPrimary)
        }
      }
      .width('100%')
      .height(46)
      .onClick(() => {
        this.closeSettings();
        this.setSubtitleLang('');
      })
      ForEach(this.mSubtitleOptions, (item: SubtitleItem) => {
        Row() {
          Text(item.lan_doc ?? item.lan ?? '')
            .fontSize(15)
            .fontColor((item.lan ?? '') === this.mSubtitleLang ? theme.brandPrimary : theme.textPrimary)
          if (this.isAiSubtitle(item)) {
            Text('AI')
              .fontSize(10)
              .fontColor(theme.textTertiary)
              .backgroundColor(theme.surfaceSoft)
              .borderRadius(4)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .margin({ left: 8 })
          }
          Blank()
          if ((item.lan ?? '') !== '' && (item.lan ?? '') === this.mSubtitleLang) {
            Text('✓')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(theme.brandPrimary)
          }
        }
        .width('100%')
        .height(46)
        .onClick(() => {
          this.closeSettings();
          this.setSubtitleLang(item.lan ?? '');
        })
      }, (item: SubtitleItem) => 'subtitle_' + (item.lan ?? ''))
    }
    .width('100%')
  }

  @Builder
  danmakuPane() {
    Column() {
      // 1. 弹幕字号（绝对字号 vp，1-500）
      Row() {
        Text('弹幕字号')
          .fontSize(15)
          .fontColor(theme.textPrimary)
        Blank()
        Text(this.danmuFontPx + 'vp')
          .fontSize(13)
          .fontColor(theme.brandPrimary)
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
        .blockColor(theme.brandPrimary)
        .trackColor(theme.divider)
        .selectedColor(theme.brandPrimary)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuFontPx = String(Math.round(value));
          this.onDanmakuSettingsChanged();
        })
      // 2. 弹幕不透明度
      Row() {
        Text('弹幕不透明度')
          .fontSize(15)
          .fontColor(theme.textPrimary)
        Blank()
        Text(this.danmuOpacity)
          .fontSize(13)
          .fontColor(theme.brandPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      Slider({
        value: this.opacitySliderValue(),
        min: 0.5,
        max: 1.0,
        step: 0.05,
        style: SliderStyle.InSet
      })
        .width('100%')
        .blockColor(theme.brandPrimary)
        .trackColor(theme.divider)
        .selectedColor(theme.brandPrimary)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuOpacity = Math.round(value * 100) + '%';
          this.onDanmakuSettingsChanged();
        })
      // 3. 弹幕渲染（描边｜投影，选中胶囊品牌色底 onBrand 字）
      Row() {
        Text('弹幕渲染')
          .fontSize(15)
          .fontColor(theme.textPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      // 胶囊需直接引用 this.danmuRenderStyle 刷新选中态：
      // @Builder 按值传参不具响应性（V1），状态变化后选中色/守卫会停留在旧值
      Row({ space: 8 }) {
        Row() {
          Text('描边')
            .fontSize(13)
            .fontColor(this.danmuRenderStyle === '描边' ? theme.onBrand : theme.textPrimary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
        .height(32)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(16)
        .backgroundColor(this.danmuRenderStyle === '描边' ? theme.brandPrimary : theme.surfaceSoft)
        .onClick(() => {
          if (this.danmuRenderStyle !== '描边') {
            this.danmuRenderStyle = '描边';
            this.onDanmakuSettingsChanged();
          }
        })
        Row() {
          Text('投影')
            .fontSize(13)
            .fontColor(this.danmuRenderStyle === '投影' ? theme.onBrand : theme.textPrimary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
        .height(32)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(16)
        .backgroundColor(this.danmuRenderStyle === '投影' ? theme.brandPrimary : theme.surfaceSoft)
        .onClick(() => {
          if (this.danmuRenderStyle !== '投影') {
            this.danmuRenderStyle = '投影';
            this.onDanmakuSettingsChanged();
          }
        })
      }
      .width('100%')
      // 4. 描边粗细（0 关闭）
      Row() {
        Text('描边粗细')
          .fontSize(15)
          .fontColor(theme.textPrimary)
        Blank()
        Text(this.danmuStrokeWidth + 'vp')
          .fontSize(13)
          .fontColor(theme.brandPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      Slider({
        value: this.strokeWidthSliderValue(),
        min: 0,
        max: 30,
        step: 0.5,
        style: SliderStyle.InSet
      })
        .width('100%')
        .blockColor(theme.brandPrimary)
        .trackColor(theme.divider)
        .selectedColor(theme.brandPrimary)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuStrokeWidth = String(value);
          this.onDanmakuSettingsChanged();
        })
      // 5. 描边颜色
      Row() {
        Text('描边颜色')
          .fontSize(15)
          .fontColor(theme.textPrimary)
        Blank()
        Text(this.danmuStrokeColor)
          .fontSize(13)
          .fontColor(theme.brandPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      DanmakuColorChoiceRow({
        value: $danmuStrokeColor,
        onSelect: (): void => {
          this.onDanmakuSettingsChanged();
        }
      })
      // 6. 投影大小（0 关闭）
      Row() {
        Text('投影大小')
          .fontSize(15)
          .fontColor(theme.textPrimary)
        Blank()
        Text(this.danmuShadowRadius + 'vp')
          .fontSize(13)
          .fontColor(theme.brandPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      Slider({
        value: this.shadowRadiusSliderValue(),
        min: 0,
        max: 30,
        step: 0.5,
        style: SliderStyle.InSet
      })
        .width('100%')
        .blockColor(theme.brandPrimary)
        .trackColor(theme.divider)
        .selectedColor(theme.brandPrimary)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.danmuShadowRadius = String(value);
          this.onDanmakuSettingsChanged();
        })
      // 7. 投影颜色
      Row() {
        Text('投影颜色')
          .fontSize(15)
          .fontColor(theme.textPrimary)
        Blank()
        Text(this.danmuShadowColor)
          .fontSize(13)
          .fontColor(theme.brandPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      DanmakuColorChoiceRow({
        value: $danmuShadowColor,
        onSelect: (): void => {
          this.onDanmakuSettingsChanged();
        }
      })
      // 8. 弹幕显示区域（1/4屏｜1/2屏｜3/4屏）
      Row() {
        Text('弹幕显示区域')
          .fontSize(15)
          .fontColor(theme.textPrimary)
      }
      .width('100%')
      .height(40)
      .margin({ top: 8 })
      Row({ space: 8 }) {
        Row() {
          Text('1/4屏')
            .fontSize(13)
            .fontColor(this.danmuDisplayArea === '1/4屏' ? theme.onBrand : theme.textPrimary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
        .height(32)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(16)
        .backgroundColor(this.danmuDisplayArea === '1/4屏' ? theme.brandPrimary : theme.surfaceSoft)
        .onClick(() => {
          if (this.danmuDisplayArea !== '1/4屏') {
            this.danmuDisplayArea = '1/4屏';
          }
        })
        Row() {
          Text('1/2屏')
            .fontSize(13)
            .fontColor(this.danmuDisplayArea === '1/2屏' ? theme.onBrand : theme.textPrimary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
        .height(32)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(16)
        .backgroundColor(this.danmuDisplayArea === '1/2屏' ? theme.brandPrimary : theme.surfaceSoft)
        .onClick(() => {
          if (this.danmuDisplayArea !== '1/2屏') {
            this.danmuDisplayArea = '1/2屏';
          }
        })
        Row() {
          Text('3/4屏')
            .fontSize(13)
            .fontColor(this.danmuDisplayArea === '3/4屏' ? theme.onBrand : theme.textPrimary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
        .height(32)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(16)
        .backgroundColor(this.danmuDisplayArea === '3/4屏' ? theme.brandPrimary : theme.surfaceSoft)
        .onClick(() => {
          if (this.danmuDisplayArea !== '3/4屏') {
            this.danmuDisplayArea = '3/4屏';
          }
        })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  qualityPane() {
    Column() {
      if (this.mAcceptQuality.length === 0) {
        Text('暂无可用清晰度信息')
          .fontSize(14)
          .fontColor(theme.textTertiary)
          .margin({ top: 24 })
      }
      Row() {
        Text('自动')
          .fontSize(15)
          .fontColor(this.mStoredQn <= 0 ? theme.brandPrimary : theme.textPrimary)
        Blank()
        if (this.mStoredQn <= 0) {
          Text('✓')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(theme.brandPrimary)
        }
      }
      .width('100%')
      .height(46)
      .onClick(() => {
        this.onQualityTap(-1);
      })
      ForEach(this.mAcceptQuality, (qn: number) => {
        Row() {
          Text(this.qualityDescAt(qn))
            .fontSize(15)
            .fontColor(this.mCurrentQn === qn && this.mStoredQn > 0 ? theme.brandPrimary :
            (this.qualitySelectable(qn) ? theme.textPrimary : theme.placeholder))
          if (this.isVipQn(qn)) {
            Text('大会员')
              .fontSize(10)
              .fontColor(this.qualitySelectable(qn) ? theme.onBrand : theme.textPrimary)
              .backgroundColor(this.qualitySelectable(qn) ? theme.brandPrimary : theme.placeholder)
              .borderRadius(4)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .margin({ left: 8 })
          }
          Blank()
          if (this.mCurrentQn === qn && this.mStoredQn > 0) {
            Text('✓')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(theme.brandPrimary)
          }
        }
        .width('100%')
        .height(46)
        .onClick(() => {
          this.onQualityTap(qn);
        })
      }, (qn: number) => 'qn_' + qn)
    }
    .width('100%')
  }

  @Builder
  codecPane() {
    Column() {
      ForEach(['avc1', 'hev1', 'av01'], (pref: string) => {
        Row() {
          Text(this.codecLabelOf(pref))
            .fontSize(15)
            .fontColor(this.mCodecPref === pref ? theme.brandPrimary : theme.textPrimary)
          Blank()
          if (this.mCodecPref === pref) {
            Text('✓')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(theme.brandPrimary)
          }
        }
        .width('100%')
        .height(46)
        .onClick(() => {
          this.onCodecTap(pref);
        })
      }, (pref: string) => 'codec_' + pref)
    }
    .width('100%')
  }

  @Builder
  speedPane() {
    Column() {
      ForEach(this.speedOptions(), (speed: number) => {
        Row() {
          Text(this.speedLabelOf(speed))
            .fontSize(15)
            .fontColor(this.mSpeed === speed ? theme.brandPrimary : theme.textPrimary)
          Blank()
          if (this.mSpeed === speed) {
            Text('✓')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(theme.brandPrimary)
          }
        }
        .width('100%')
        .height(46)
        .onClick(() => {
          this.setPlaySpeed(speed);
        })
      }, (speed: number) => 'speed_' + speed)
    }
    .width('100%')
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

  /** 弹幕不透明度滑条当前值（'100%' → 1.0） */
  private opacitySliderValue(): number {
    let v: number = parseFloat(this.danmuOpacity);
    if (isNaN(v) || v < 50) {
      return 1.0;
    }
    return Math.min(v / 100.0, 1.0);
  }

  /** 当前清晰度描述（菜单行右侧值） */
  private currentQualityDesc(): string {
    if (this.mStoredQn <= 0) {
      if (this.mCurrentQn > 0) {
        return '自动(' + this.qualityDescAt(this.mCurrentQn) + ')';
      }
      return '自动';
    }
    if (this.mCurrentQn <= 0) {
      return '';
    }
    return this.qualityDescAt(this.mCurrentQn);
  }

  private qualityDescAt(qn: number): string {
    return describeQuality(qn, this.mAcceptQuality, this.mAcceptDesc);
  }

  /** 720P60 及以上为大会员专享档位 */
  private isVipQn(qn: number): boolean {
    return qn >= 74;
  }

  private qualitySelectable(qn: number): boolean {
    return !this.isVipQn(qn) || this.mIsVip;
  }

  private onQualityTap(qn: number): void {
    if (!this.qualitySelectable(qn)) {
      this.getUIContext().getPromptAction().showToast({ message: '该清晰度为大会员专享' });
      return;
    }
    if (qn === this.mCurrentQn) {
      return;
    }
    this.closeSettings();
    this.switchQuality(qn);
  }

  /** 解码偏好标识 → 菜单文案 */
  private codecLabelOf(pref: string): string {
    if (pref === 'hev1') {
      return 'HEVC (高效)';
    }
    if (pref === 'av01') {
      return 'AV1 (先进)';
    }
    return 'AVC (兼容)';
  }

  private codecLabel(): string {
    return this.codecLabelOf(this.mCodecPref);
  }

  private onCodecTap(pref: string): void {
    if (pref === this.mCodecPref) {
      return;
    }
    this.mCodecPref = pref;
    this.closeSettings();
    this.onCodecPreferenceChanged();
  }

  /** AI 字幕判定：lan 以 ai- 开头或 ai_type/type 标记为 AI */
  private isAiSubtitle(item: SubtitleItem): boolean {
    let lan: string = (item.lan ?? '').toLowerCase();
    return lan.startsWith('ai-') || item.ai_type === 1 || item.type === 1;
  }

  /** 当前字幕语言（菜单行右侧值）：无选项提示暂无字幕，关闭/未匹配显示关闭 */
  private subtitleLabel(): string {
    if (this.mSubtitleOptions.length === 0) {
      return '本视频暂无字幕';
    }
    if (this.mSubtitleLang === '') {
      return '关闭';
    }
    for (let i = 0; i < this.mSubtitleOptions.length; i++) {
      let item: SubtitleItem = this.mSubtitleOptions[i];
      if ((item.lan ?? '') === this.mSubtitleLang) {
        let doc: string = item.lan_doc ?? '';
        return doc !== '' ? doc : (item.lan ?? '关闭');
      }
    }
    return '关闭';
  }

  private speedOptions(): number[] {
    // AVPlayer 仅支持这五档倍速
    return [0.75, 1.0, 1.25, 1.75, 2.0];
  }

  private speedLabel(): string {
    return this.speedLabelOf(this.mSpeed);
  }
}

@Component
struct PlayerControlView {
  private player: IPlayer;
  private mDanmakuModel: DanmakuView.Model;
  @StorageLink('playerFullScreen') mIsFullScreen: boolean = false;
  @Link loadingVisible: boolean;
  @Link replayVisible: boolean;
  @Link progressValue: number;
  /** 缓冲进度百分比（0-100，进度条底层缓冲轨道） */
  @Link bufferPercent: number;
  @Link currentTime: string;
  @Link totalTime: string;
  @Link slideEnable: boolean;
  @Link mState: IPlayStatus;
  @Link mIsShowCtl: boolean;
  @Link danmakuPn: number;
  @Link mIsShowDanmaku: boolean;
  /** 清晰度档位表（与 PlayerView 同源） */
  @Link mAcceptQuality: number[];
  @Link mAcceptDesc: string[];
  @Link mCurrentQn: number;
  /** 记忆的清晰度档位（-1=自动 / 0=自动（从未选择）/ >0=锁定档），与 Player 侧 AppStorage 写入同步刷新 */
  @StorageLink('ohBiliPlayQn') mStoredQn: number = 0;
  /** 播放模式四档（与 PlayerView 同源 AppStorage 键，模式按钮图标/点选共用） */
  @StorageLink('ohBiliPlayMode') playMode: number = PlayMode.SEQUENCE;
  /** 进入/退出全屏请求：全屏时机与窗口旋转由 PlayerView 统一决策（需要视频宽高比） */
  requestEnterFullScreen: () => void = () => {
  };
  requestExitFullScreen: () => void = () => {
  };
  /** 页面返回回调：非全屏返回按钮触发；页面先恢复标准窗口布局再返回（缺省直接返回） */
  onBackNavigate: () => void = (): void => {
    router.back();
  };
  /** 弹幕输入拉起请求（PlayerView 打开弹幕输入条） */
  onRequestDanmakuInput: () => void = () => {
  };
  onOpenSettings: (mode: string) => void = (mode: string) => {
  };
  /** 用户手动 seek（滑条/拖动）：清除 PlayerView 侧换源弹幕挂起点 */
  onUserSeekOverride: () => void = () => {
  };
  /** 控制栏交互（拖进度条/菜单/清晰度/倍速入口点击）：PlayerView 重置 3s 自动隐藏倒计时 */
  onCtlInteract: () => void = () => {
  };
  /** 本页是否绑定播放会话（上一曲/下一曲按钮显隐；模式按钮恒显；@Prop 由 PlayerView 透传） */
  @Prop playlistActive: boolean = false;
  /** 上一曲（播放会话控制栏按钮，由 PlayerView 透传） */
  onPrevTrack: () => void = () => {
  };
  /** 下一曲（播放会话控制栏按钮，由 PlayerView 透传） */
  onNextTrack: () => void = () => {
  };
  /** 挖孔/刘海避让（vp）：全屏时顶栏/底栏避让挖孔（由 PlayerView 传入） */
  cutoutSidePad: number = 0;
  cutoutTopPad: number = 0;
  @State mShowSeekPreview: boolean = false;
  @State mSeekPreviewText: string = "";
  private mPanStartPos: number = 0;
  private mPanTargetPos: number = 0;
  /** 竖向滑动调节目标：true=亮度（左半屏） false=播放器音量（右半屏） */
  private mGestureIsBrightness: boolean = true;
  /** 竖向滑动起始值（0.0-1.0） */
  private mGestureStartValue: number = 1.0;
  @State mGestureHintVisible: boolean = false;
  @State mGestureHintText: string = '';
  /** 防误触档位参数（null=关；每个触点序列开始时解析一次） */
  private mGuardParams: GestureGuardParams | null = null;
  /** 当前触点序列被判定为误触：整屏手势组的四个回调一律忽略 */
  private mGestureBlocked: boolean = false;
  /** 当前序列内已有拖动手势生效：生效后不再改判多指，避免中止正在进行的调节 */
  private mGestureActive: boolean = false;
  private mPrevUpX: number = -1;
  private mPrevUpY: number = -1;
  private mPrevUpMs: number = -1;
  private mLastUpX: number = -1;
  private mLastUpY: number = -1;
  private mLastUpMs: number = -1;
  /** 系统媒体音量当前刻度（0~mSysVolumeMax；-1=未初始化，越界值会被 AVVolumePanel 丢弃不设置），
   * 绑定隐藏 AVVolumePanel：本值变化即经面板设置系统媒体音量 */
  @State mSysVolume: number = -1;
  /** 仿系统音量条显隐（手势开始显示，松手 500ms 后隐藏） */
  @State mVolumeBarVisible: boolean = false;
  /** 音量条填充比例（0.0~1.0 = mSysVolume/mSysVolumeMax） */
  @State mVolumeFillRatio: number = 0.0;
  /** 本次手势起始系统音量（绝对刻度，每次手势开始实时读取，物理键/上手势改过不漂移） */
  private mVolGestureStart: number = 0;
  /** 系统最大媒体音量刻度（每次手势开始刷新，不硬编码 15） */
  private mSysVolumeMax: number = 0;
  /** 音量条 500ms 隐藏计时器句柄（-1 无） */
  private mVolumeHideTimer: number = -1;
  /** streamVolumeChange 订阅回调（off 需传同一引用，避免误删其他播放器实例的订阅） */
  private mVolStreamCb: (event: audio.StreamVolumeEvent) => void =
    (event: audio.StreamVolumeEvent) => {
      // 显示层永远锚定真实系统音量：面板设置被系统钳制/延迟时 UI 不漂移，
      // 物理音量键改动时（音量条可见期间）同样同步刷新
      if (event.volume < 0) {
        return;
      }
      // 物理音量键可能落到 MEDIA/MUSIC/MOVIE 等不同媒体流：按事件流刷新最大刻度再计算比例
      try {
        let vm: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
        let maxV: number = vm.getMaxVolumeByStream(event.streamUsage);
        if (maxV > 0) {
          this.mSysVolumeMax = maxV;
        }
      } catch (err) {
      }
      if (this.mSysVolumeMax <= 0) {
        return;
      }
      this.mSysVolume = event.volume;
      let ratio: number = event.volume / this.mSysVolumeMax;
      this.mVolumeFillRatio = ratio > 1.0 ? 1.0 : ratio;
      // 物理音量键等外部入口改变系统音量时，同样显示仿系统音量条
      this.showVolumeBarFromChange();
    };

  /** 初始化系统音量状态并订阅媒体流音量变化（MUSIC/MOVIE/AUDIOBOOK/GAME：全屏切换时系统可能落到不同媒体流） */
  aboutToAppear() {
    try {
      let volumeManager: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
      let maxVol: number = volumeManager.getMaxVolumeByStream(audio.StreamUsage.STREAM_USAGE_MOVIE);
      if (maxVol > 0) {
        this.mSysVolumeMax = maxVol;
      }
      let curVol: number = volumeManager.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MOVIE);
      if (curVol >= 0) {
        // 初始化为当前真实音量：首帧渲染经 AVVolumePanel 设置同值（无感知），避免 -1 之外的误设
        this.mSysVolume = curVol;
        this.mVolumeFillRatio = this.mSysVolumeMax > 0 ? curVol / this.mSysVolumeMax : 0.0;
      }
      volumeManager.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MUSIC, this.mVolStreamCb);
      volumeManager.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MOVIE, this.mVolStreamCb);
      volumeManager.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, this.mVolStreamCb);
      volumeManager.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_GAME, this.mVolStreamCb);
    } catch (err) {
      BLog.e('BiliPlayer init system volume state failed: ' + JSON.stringify(err));
    }
  }

  /** 取消音量变化订阅并清理音量条隐藏计时器 */
  aboutToDisappear() {
    try {
      audio.getAudioManager().getVolumeManager().off('streamVolumeChange', this.mVolStreamCb);
    } catch (err) {
      BLog.e('BiliPlayer unsubscribe streamVolumeChange failed: ' + JSON.stringify(err));
    }
    if (this.mVolumeHideTimer >= 0) {
      clearTimeout(this.mVolumeHideTimer);
      this.mVolumeHideTimer = -1;
    }
  }

  build() {
    Column() {
      // 隐藏 AVVolumePanel（常驻挂载、非条件渲染——官方 FAQ：未渲染时设置无效）：
      // mSysVolume 变化即经面板设置系统媒体音量；volumeParameter.position 屏外坐标
      // 隐藏系统音量提示 UI（官方要求隐藏系统面板时提供自定义面板，即下方仿系统音量条）
      AVVolumePanel({
        volumeLevel: this.mSysVolume,
        volumeParameter: { position: { x: -1, y: -1 } } as AVVolumePanelParameter
      })
        .width(1)
        .height(1)
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.None)
      if (this.mIsShowCtl) {
        Row() {
          Image($r('app.media.ic_player_back_bold'))
            .width(24)
            .height(24)
            .onClick(_ => {
              if (this.mIsFullScreen) {
                this.requestExitFullScreen();
              } else {
                this.onBackNavigate();
              }
            })

          Blank()

          Image($r('app.media.ic_player_setting_bold'))
            .width(24)
            .height(24)
            .onClick(_ => {
              this.onOpenSettings('menu');
              this.onCtlInteract();
            })
        }.padding({
          left: 8 + this.cutoutSidePad,
          right: 8 + this.cutoutSidePad,
          top: this.mIsFullScreen ? 8 + this.cutoutTopPad : 8,
          bottom: 8
        })
        .width('100%')
        .linearGradient({
          colors: [[theme.playerControlBg, 0.0], [Color.Transparent, 1.0]]
        })
      }
      Blank()
      if (this.mIsShowCtl) {
        Column() {
          // 控制行：位于进度条上方（上一曲/下一曲 + 播放键 + 弹幕输入 + 清晰度胶囊 + 播放模式 + 弹幕开关）
          Row() {
            if (this.playlistActive) {
              // 上一曲（有播放会话时显示）
              Image($r('app.media.ic_player_prev'))
                .width(28)
                .height(28)
                .margin({ right: 8 })
                .onClick(() => {
                  this.onPrevTrack();
                })
            }

            Image(this.mState == IPlayStatus.PLAY ? $r('app.media.ic_player_pause') :
            $r('app.media.ic_player_play'))
              .width(28)
              .height(28)
              .enabled(this.mState != IPlayStatus.INIT)
              .onClick(_ => {
                if (this.mState == IPlayStatus.PLAY) {
                  this.player.pause();
                } else {
                  this.player.play();
                }
              })

            if (this.playlistActive) {
              // 下一曲（有播放会话时显示）
              Image($r('app.media.ic_player_next'))
                .width(28)
                .height(28)
                .margin({ left: 8 })
                .onClick(() => {
                  this.onNextTrack();
                })
            }

            Blank()

            // 弹幕输入入口：点击拉起底部弹幕输入条
            Text('发个弹幕见证当下')
              .fontSize(12)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.mIsFullScreen ? 200 : 120 })
              .height(28)
              .padding({ left: 12, right: 12 })
              .borderRadius(14)
              .backgroundColor(theme.playerControlBg)
              .margin({ right: 8 })
              .onClick(() => {
                this.onRequestDanmakuInput();
              })

            // 清晰度胶囊：显示当前清晰度，点击弹出清晰度选择面板
            Text(this.qualityPillLabel())
              .fontSize(12)
              .fontColor('#FFFFFF')
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .height(28)
              .padding({ left: 10, right: 10 })
              .borderRadius(14)
              .backgroundColor(theme.playerControlBg)
              .margin({ right: 8 })
              .onClick(() => {
                this.onOpenSettings('quality');
                this.onCtlInteract();
              })

            // 播放模式按钮：四态循环点选（恒显），toast 提示当前模式
            Row() {
              Image(this.playModeIcon())
                .width(22)
                .height(22)
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(theme.playerControlBg)
            .margin({ right: 8 })
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              let next: PlayMode = PlaylistController.getInstance().cycleMode();
              this.getUIContext().getPromptAction().showToast({ message: playModeLabel(next) });
              this.onCtlInteract();
            })

            // 弹幕开关：圆形按钮加大热区，开/关状态背景与透明度区分
            Row() {
              Image(this.mIsShowDanmaku ? $r("app.media.ic_danmaku_switch_on") :
              $r("app.media.ic_danmaku_switch_off"))
                .width(22)
                .height(22)
                .fillColor('#FFFFFF')
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(theme.playerControlBg)
            .opacity(this.mIsShowDanmaku ? 1.0 : 0.7)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.mIsShowDanmaku = !this.mIsShowDanmaku;
              this.mDanmakuModel.setVisibility(this.mIsShowDanmaku);
            });
          }
          .padding({
            left: 8 + this.cutoutSidePad,
            right: 8 + this.cutoutSidePad,
            top: 4,
            bottom: 4
          })
          .width('100%')

          // 进度行：时间在最左，进度条铺满剩余宽度，全屏按钮在最右，贴播放器最底部
          Row() {
            Text(this.currentTime + ' / ' + this.totalTime)
              .fontSize(12)
              .margin({ right: 8 })
              .fontColor('#FFFFFF')

            Stack() {
              // 底层：完整轨道（theme.divider）；中层：缓冲进度；顶层：可交互 Slider（轨道透明）
              Progress({ value: 100, total: 100, type: ProgressType.Linear })
                .color(theme.divider)
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height(2)
              Progress({ value: this.bufferPercent, total: 100, type: ProgressType.Linear })
                .color('#B3FFFFFF')
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height(2)
              Slider({
                value: this.progressValue,
                min: 0,
                max: PROGRESS_MAX_VALUE,
                step: 1,
                style: SliderStyle.OutSet
              })
                .width('100%')
                .blockColor('#FFFFFF')
                .trackColor(Color.Transparent)
                .trackThickness(2)
                .selectedColor(theme.brandPrimary)
                .showSteps(true)
                .showTips(true)
                .enabled(this.slideEnable)
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.onCtlInteract();
                  this.player.pause();
                  this.showLoadIng();
                  // 手动 seek 覆盖换源挂起点：弹幕按下方 seek 对齐逻辑走
                  this.onUserSeekOverride();
                  let seekValue = value * (this.player.getDuration() / 100);
                  this.player.seekTo(seekValue);
                  if ((this.danmakuPn-1) * DANMAKU_TIME <= seekValue && this.danmakuPn * DANMAKU_TIME > seekValue ) {
                    this.mDanmakuModel.seekTo(seekValue - (this.danmakuPn-1) * DANMAKU_TIME);
                  } else {
                    this.danmakuPn = Math.floor(seekValue / DANMAKU_TIME) + 1;
                  }
                })
            }
            .layoutWeight(1)
            .height(24)

            if (!this.mIsFullScreen) {
              Image($r('app.media.ic_player_toggle_zoom'))
                .width(24)
                .height(24)
                .margin({ left: 8 })
                .onClick(() => {
                  this.requestEnterFullScreen();
                })
            } else {
              Image($r('app.media.ic_player_fullscreen_switch_halfscreen'))
                .width(24)
                .height(24)
                .margin({ left: 8 })
                .onClick(() => {
                  this.requestExitFullScreen();
                })
            }
          }
          .padding({
            left: 8 + this.cutoutSidePad,
            right: 8 + this.cutoutSidePad,
            top: 0,
            bottom: 4
          })
          .width('100%')
        }
        .width('100%')
        .linearGradient({
          colors: [[Color.Transparent, 0.0], [theme.playerControlBg, 1.0]]
        })
      }
      if (this.mShowSeekPreview) {
        Text(this.mSeekPreviewText)
          .fontSize(16)
          .fontColor('#FFFFFF')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(theme.playerControlBg)
          .borderRadius(8)
          .position({ x: '50%', y: '50%' })
          .translate({ x: '-50%', y: '-50%' })
      }
      if (this.mGestureHintVisible) {
        Text(this.mGestureHintText)
          .fontSize(14)
          .fontColor('#FFFFFF')
          .padding({ left: 20, right: 20, top: 10, bottom: 10 })
          .backgroundColor(theme.playerControlBg)
          .borderRadius(8)
          .position({ x: '50%', y: '50%' })
          .translate({ x: '-50%', y: '-50%' })
      }
      if (this.mVolumeBarVisible) {
        this.volumeGestureBar()
      }
    }.width('100%')
    .height('100%')
    // 触点序列裁决（防误触）：只记录按下点/触点数/接触面积，不消费事件
    .onTouch((event: TouchEvent) => {
      this.onGestureTouch(event);
    })
    // 手势互斥组：双击播/停、单击显隐控制栏、横向拖动快进快退、
    // 竖向拖动调节亮度（左半屏）/播放器音量（右半屏）；
    // 误触序列（边缘起手/掌根大面/多指）整段作废，拖动门槛 16vp 防手滑
    .gesture(GestureGroup(GestureMode.Exclusive,
      TapGesture({ count: 2 })
        .onAction(() => {
          if (this.mGestureBlocked) {
            return;
          }
          if (!this.mIsShowCtl && this.isDoubleTapMisfire()) {
            return;
          }
          this.togglePlayByTap();
        }),
      TapGesture({ count: 1 })
        .onAction(() => {
          if (this.mGestureBlocked) {
            return;
          }
          // 端屏期间不唤出控制栏：端屏层盖在控制栏之上，唤出后按钮不可点（死控件）
          if (this.replayVisible) {
            return;
          }
          this.mIsShowCtl = !this.mIsShowCtl;
        }),
      PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 16 })
        .onActionStart((event: GestureEvent) => {
          this.mGestureActive = true;
          if (this.mGestureBlocked) {
            return;
          }
          this.onPanStart(event);
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.mGestureBlocked) {
            return;
          }
          this.onPanUpdate(event);
        })
        .onActionEnd((event: GestureEvent) => {
          if (this.mGestureBlocked) {
            return;
          }
          this.onPanEnd(event);
        }),
      PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 16 })
        .onActionStart((event: GestureEvent) => {
          this.mGestureActive = true;
          if (this.mGestureBlocked) {
            return;
          }
          this.onVPanStart(event);
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.mGestureBlocked) {
            return;
          }
          this.onVPanUpdate(event);
        })
        .onActionEnd((event: GestureEvent) => {
          if (this.mGestureBlocked) {
            return;
          }
          this.onVPanEnd(event);
        })
    ))
  }

  /** 手机横屏判定（防误触只在横屏生效；本组件无窗口尺寸缓存，按屏幕朝向判） */
  private isPhoneLandscape(): boolean {
    let dis: display.Display = display.getDefaultDisplaySync();
    return deviceInfo.deviceType === 'phone' && dis.width > dis.height;
  }

  /** 读取防误触档位（设置页写入 AppStorage；关/未知 → null） */
  private gestureGuardParams(): GestureGuardParams | null {
    let setting: string = AppStorage.get<string>(MISTOUCH_GUARD_KEY) ?? '标准';
    return resolveGestureGuardParams(setting);
  }

  /**
   * 触点序列裁决：手机横屏下，左右边缘起手、掌根大面接触、或拖动生效前落下多指 → 整段作废。
   * 只记录不消费（不 return true、不 stopPropagation），控制栏按钮与进度条交互不受影响。
   */
  private onGestureTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (event.touches.length <= 1) {
        // 新序列：清空上一序列的裁决，按当前档位重新判定
        this.mGestureBlocked = false;
        this.mGestureActive = false;
        this.mGuardParams = this.gestureGuardParams();
        if (this.mGuardParams == null || !this.isPhoneLandscape()) {
          return;
        }
        let touch: TouchObject = event.touches[0];
        let winWvp: number = px2vp(display.getDefaultDisplaySync().width);
        let contactW: number = touch.width ?? 0;
        let contactH: number = touch.height ?? 0;
        if (isEdgeBlocked(this.mGuardParams, touch.windowX, winWvp)
          || isContactBlocked(this.mGuardParams, contactW, contactH)) {
          this.mGestureBlocked = true;
          BLog.i('BiliPlayer gesture blocked, x=' + Math.round(touch.windowX)
            + ', contact=' + Math.round(contactW) + 'x' + Math.round(contactH)
            + ', edgeDead=' + this.mGuardParams.edgeDeadVp
            + ', contactMax=' + this.mGuardParams.contactMaxVp);
        }
        return;
      }
      // 序列内追加手指：拖动尚未生效才作废；已生效的调节让它走完，避免进度/音量跳变
      if (!this.mGestureActive && this.mGuardParams != null && this.isPhoneLandscape()) {
        this.mGestureBlocked = true;
      }
      return;
    }
    if (event.type === TouchType.Up) {
      let changed: TouchObject[] = event.changedTouches;
      if (changed.length > 0) {
        this.mPrevUpX = this.mLastUpX;
        this.mPrevUpY = this.mLastUpY;
        this.mPrevUpMs = this.mLastUpMs;
        this.mLastUpX = changed[0].windowX;
        this.mLastUpY = changed[0].windowY;
        this.mLastUpMs = Date.now();
      }
      this.mGestureActive = false;
      return;
    }
    if (event.type === TouchType.Cancel) {
      this.mGestureBlocked = false;
      this.mGestureActive = false;
    }
  }

  /** 双击落点校验：两次落点相距过远视为两次独立接触；仅控制栏隐藏时启用（无控件点击污染落点记录） */
  private isDoubleTapMisfire(): boolean {
    let params: GestureGuardParams | null = this.mGuardParams;
    if (params == null || !this.isPhoneLandscape()) {
      return false;
    }
    if (this.mLastUpMs < 0 || this.mPrevUpMs < 0) {
      return false;
    }
    if (this.mLastUpMs - this.mPrevUpMs > 500) {
      return false;
    }
    return isDoubleTapTooFar(params, this.mPrevUpX, this.mPrevUpY, this.mLastUpX, this.mLastUpY);
  }

  // 双击切换播放/暂停
  private togglePlayByTap(): void {
    if (this.mState == IPlayStatus.PLAY) {
      this.player.pause();
    } else if (this.mState == IPlayStatus.PAUSE) {
      this.player.play();
    }
  }

  // 水平拖动慢速快进/快退（0.5 倍速），松手后执行 seek
  private onPanStart(event: GestureEvent): void {
    let duration: number = this.player.getDuration();
    if (duration <= 0) {
      return;
    }
    this.mPanStartPos = this.progressValue / 100 * duration;
    this.mPanTargetPos = this.mPanStartPos;
  }

  private onPanUpdate(event: GestureEvent): void {
    let duration: number = this.player.getDuration();
    if (duration <= 0) {
      return;
    }
    let dis = display.getDefaultDisplaySync();
    let ctlW: number = this.mIsFullScreen ? dis.height : dis.width;
    if (ctlW <= 0) {
      return;
    }
    let deltaMs: number = event.offsetX / ctlW * duration * 0.5;
    let target: number = this.mPanStartPos + deltaMs;
    if (target < 0) {
      target = 0;
    }
    if (target > duration) {
      target = duration;
    }
    this.mPanTargetPos = target;
    this.mSeekPreviewText = StringUtil.stringForTime(target) + " / " + StringUtil.stringForTime(duration);
    this.mShowSeekPreview = true;
  }

  private onPanEnd(event: GestureEvent): void {
    this.mShowSeekPreview = false;
    if (this.player.getDuration() <= 0) {
      return;
    }
    let seekValue: number = this.mPanTargetPos;
    // 手动 seek 覆盖换源挂起点：弹幕按下方 seek 对齐逻辑走
    this.onUserSeekOverride();
    this.player.pause();
    this.showLoadIng();
    this.player.seekTo(seekValue);
    if ((this.danmakuPn-1) * DANMAKU_TIME <= seekValue && this.danmakuPn * DANMAKU_TIME > seekValue ) {
      this.mDanmakuModel.seekTo(seekValue - (this.danmakuPn-1) * DANMAKU_TIME);
    } else {
      this.danmakuPn = Math.floor(seekValue / DANMAKU_TIME) + 1;
    }
  }

  /** 竖向滑动起始：按触点横坐标判定调节目标（左半屏亮度 / 右半屏系统媒体音量） */
  private onVPanStart(event: GestureEvent): void {
    let winW: number = 0;
    let win = WindowManager.getMainWindow();
    if (win != null) {
      try {
        winW = px2vp(win.getWindowProperties().windowRect.width);
      } catch (err) {
        winW = 0;
      }
    }
    let touchX: number = 0;
    if (event.fingerList != null && event.fingerList.length > 0) {
      // fingerList.globalX 已是 vp 单位，不可再做 px2vp 转换（双重换算会令触点恒落左半屏）
      touchX = event.fingerList[0].globalX;
    }
    this.mGestureIsBrightness = winW <= 0 || touchX < winW / 2;
    if (this.mGestureIsBrightness) {
      this.mGestureStartValue = WindowManager.getWindowBrightness();
      if (this.mGestureStartValue < 0) {
        this.mGestureStartValue = 1.0;
      }
      return;
    }
    // 音量分支：起点每次实时读取当前系统媒体音量（物理键/上手势改过不漂移），
    // 同时刷新最大音量刻度（不同机型不硬编码）；清除隐藏计时器并显示仿系统音量条
    try {
      let volumeManager: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
      let maxVol: number = volumeManager.getMaxVolumeByStream(audio.StreamUsage.STREAM_USAGE_MOVIE);
      if (maxVol > 0) {
        this.mSysVolumeMax = maxVol;
      }
      let curVol: number = volumeManager.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MOVIE);
      if (curVol < 0) {
        curVol = 0;
      }
      this.mVolGestureStart = curVol;
      this.mSysVolume = curVol;
      this.mVolumeFillRatio = this.mSysVolumeMax > 0 ? curVol / this.mSysVolumeMax : 0.0;
    } catch (err) {
      BLog.e('BiliPlayer read system volume failed: ' + JSON.stringify(err));
    }
    if (this.mVolumeHideTimer >= 0) {
      clearTimeout(this.mVolumeHideTimer);
      this.mVolumeHideTimer = -1;
    }
    this.mVolumeBarVisible = true;
  }

  /** 竖向滑动过程：上滑增大、下滑减小；亮度满程（约 350vp）对应 0-100%，
   * 音量满程（约 350vp）对应系统音量 0→最大 */
  private onVPanUpdate(event: GestureEvent): void {
    if (this.mGestureIsBrightness) {
      let target: number = this.mGestureStartValue - event.offsetY / GESTURE_VPAN_RANGE;
      if (target < 0.0) {
        target = 0.0;
      }
      if (target > 1.0) {
        target = 1.0;
      }
      WindowManager.setWindowBrightness(target);
      this.mGestureHintText = '亮度 ' + Math.round(target * 100) + '%';
      this.mGestureHintVisible = true;
      return;
    }
    // 音量分支：target01 = 起点/最大 − 偏移/满程（clamp 0~1），改写 mSysVolume 即经
    // 隐藏 AVVolumePanel 设置系统音量；填充比例同步刷新（streamVolumeChange 回调按真实值校正）
    if (this.mSysVolumeMax <= 0) {
      return;
    }
    let target01: number = this.mVolGestureStart / this.mSysVolumeMax
      - event.offsetY / GESTURE_VPAN_RANGE;
    if (target01 < 0.0) {
      target01 = 0.0;
    }
    if (target01 > 1.0) {
      target01 = 1.0;
    }
    this.mSysVolume = Math.round(target01 * this.mSysVolumeMax);
    this.mVolumeFillRatio = this.mSysVolume / this.mSysVolumeMax;
  }

  /** 竖向滑动结束：亮度隐藏文字提示；音量 500ms 后隐藏仿系统音量条 */
  private onVPanEnd(event: GestureEvent): void {
    if (this.mGestureIsBrightness) {
      this.mGestureHintVisible = false;
      return;
    }
    if (this.mVolumeHideTimer >= 0) {
      clearTimeout(this.mVolumeHideTimer);
    }
    this.mVolumeHideTimer = setTimeout(() => {
      this.mVolumeHideTimer = -1;
      this.mVolumeBarVisible = false;
    }, 500);
  }

  /** 系统媒体音量变化（物理音量键/其他入口）：显示仿系统音量条并重置 500ms 自动隐藏 */
  private showVolumeBarFromChange(): void {
    this.mVolumeBarVisible = true;
    if (this.mVolumeHideTimer >= 0) {
      clearTimeout(this.mVolumeHideTimer);
    }
    this.mVolumeHideTimer = setTimeout(() => {
      this.mVolumeHideTimer = -1;
      this.mVolumeBarVisible = false;
    }, 500);
  }

  /** 仿系统音量条：播放器右缘竖条容器（喇叭图标 + 自底向上填充轨道），
   * mVolumeBarVisible 驱动显隐；图标按音量分档（0→静音 / >0→正常） */
  @Builder
  volumeGestureBar() {
    Column({ space: 8 }) {
      Image(this.mSysVolume <= 0 ? $r('app.media.ic_volume_mute') : $r('app.media.ic_volume_normal'))
        .width(28)
        .height(28)
        .objectFit(ImageFit.Contain)
      Stack({ alignContent: Alignment.Bottom }) {
        // 半透明轨道（满高）
        Column()
          .width(6)
          .height('100%')
          .borderRadius(3)
          .backgroundColor('#4DFFFFFF')
        // 自底向上填充条：高度 = 音量比例 × 轨道高
        Column()
          .width(6)
          .height((Math.round(this.mVolumeFillRatio * 10000) / 100) + '%')
          .borderRadius(3)
          .backgroundColor('#FFFFFF')
      }
      .width(6)
      .layoutWeight(1)
    }
    .width(48)
    .height(200)
    .padding({ top: 12, bottom: 12 })
    .borderRadius(24)
    .backgroundColor(theme.playerControlBg)
    .alignItems(HorizontalAlign.Center)
    .position({ x: '100%', y: '50%' })
    .translate({ x: -(64 + this.cutoutSidePad), y: '-50%' })
  }

  /** 清晰度胶囊短标签：'高清 1080P' → '1080P'，自动档附带实际档位 */
  private qualityPillLabel(): string {
    if (this.mStoredQn <= 0) {
      if (this.mCurrentQn > 0) {
        return '自动(' + this.shortQualityLabel(this.mCurrentQn) + ')';
      }
      return '自动';
    }
    let qn: number = this.mCurrentQn > 0 ? this.mCurrentQn : this.mStoredQn;
    return this.shortQualityLabel(qn);
  }

  private shortQualityLabel(qn: number): string {
    let desc: string = this.qualityDescAt(qn);
    let tokens: string[] = desc.split(' ');
    for (let i = 0; i < tokens.length; i++) {
      let token: string = tokens[i];
      if (token.length > 0 && (token.search(/\d/) >= 0 || token === 'HDR' || token === '杜比视界')) {
        return token;
      }
    }
    return desc;
  }

  private qualityDescAt(qn: number): string {
    return describeQuality(qn, this.mAcceptQuality, this.mAcceptDesc);
  }

  /** 播放模式按钮图标：四档模式 → 对应 ic_play_mode_* 资源 */
  private playModeIcon(): Resource {
    if (this.playMode == PlayMode.LOOP_LIST) {
      return $r('app.media.ic_play_mode_loop_list');
    }
    if (this.playMode == PlayMode.LOOP_ONE) {
      return $r('app.media.ic_play_mode_loop_one');
    }
    if (this.playMode == PlayMode.NO_AUTO) {
      return $r('app.media.ic_play_mode_no_auto');
    }
    return $r('app.media.ic_play_mode_sequence');
  }

  private showLoadIng() {
    this.loadingVisible = true;
    this.replayVisible = false;
  }
}