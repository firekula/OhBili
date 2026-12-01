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
import { PlayerView } from '@ohos/common';
import { SlideTabBar } from '@ohos/common';
import { theme } from '@ohos/common';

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
  @StorageLink('replyCount') @Watch('onCountUpdated') replyCount: number = 0;
  @State tabTitle: ResourceStr[] = [$r('app.string.video_overview'), $r('app.string.video_reply', 0)];
  @StorageLink('replyItem') @Watch('onReplyUpdated') replyItem: ReplyItem = null;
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
  /** 沉浸式布局下状态栏/导航条避让高度（vp），非全屏时以 padding 避让 */
  @State statusBarPad: number = 0;
  @State navBarPad: number = 0;
  /** 沉浸式布局是否已应用（每页仅一次，防 onPageShow 重复触发） */
  private immersiveApplied: boolean = false;
  /** 延迟应用沉浸式的定时器 id（页面销毁时清理，防止快速返回后误触发） */
  private immersiveTimer: number = -1;

  aboutToAppear() {
    // 全屏态推入的视频页（关联视频在横屏全屏下顶入）保持横屏窗口不回竖；
    // 非全屏进入则启用跟随系统自动旋转：传感器转屏 → 窗口旋转 →
    // PlayerView.onWindowSizeChange 自动进/退全屏（原 lockPortrait 导致旋转无响应）
    if (!this.playerFullScreen) {
      WindowManager.enableAutoRotation();
    }
    // 视频页沉浸式改为延迟应用（onPageShow + 转场动画时长后）：
    // aboutToAppear 立即改窗口布局会让底部首页在转场开始前重排（列表跳回顶部）
    // 叠栈计数：仅最后一个视频页销毁时才退出沉浸式，避免上层视频页返回时破坏下层沉浸状态
    let cnt: number = AppStorage.get<number>('videoPageCount') ?? 0;
    AppStorage.setOrCreate('videoPageCount', cnt + 1);
    // 任意入口续播：异步合成 startAt（云端/本地），完成前置位 resumeChecked 再创建 PlayerView
    this.composeResumeStart();
    this.replyItem = null;
    if (this.vInfo.stat.reply != undefined) {
      this.replyCount = this.vInfo.stat.reply;
    } else {
      ApiManager.getInstance().requestArchiveStat(this.vInfo.bvid)
        .then((response: ArchiveStatResponse) => {
          if (response.data != null) {
            BLog.i("requestArchiveStat stat: " + JSON.stringify(response.data));
            this.vInfo.stat = response.data;
            this.replyCount = response.data.reply;
          }
        });
    }
    if (this.vInfo.desc == undefined) {
      ApiManager.getInstance().requestArchiveDesc(this.vInfo.bvid)
        .then((desc: string) => {
          this.vInfo.desc = desc;
        });
    }
    this.pageState = "aboutToAppear";
    DataSourceManager.setReplyMapSource(this.vInfo.bvid);
    DataSourceManager.setRelatedMapSource(this.vInfo.bvid);
    DataSourceManager.getReplySource(this.vInfo.bvid).setData([]);
    DataSourceManager.getRelatedSource(this.vInfo.bvid).setData([
    EmptyBaseVideo("VideoInfoView"),
    EmptyBaseVideo("VideoTopBar")]);
    ApiManager.getInstance().requestRelated(this.vInfo.bvid);
    ApiManager.getInstance().requestUserCardInfo(this.vInfo.owner.mid).then(response => {
      this.fansCount = response.data.follower;
      this.archiveCount = response.data.archive_count;
      this.isFollowing = response.data.following;
    })
    ApiManager.getInstance()
      .requestReply(this.vInfo.bvid, 0, 1, 0)
      .then((cursor: ReplyCursor) => {
        // 评论接口失败/被风控时 cursor 为 null，需判空避免未处理异常
        if (cursor != null) {
          this.replyCount = cursor.all_count;
        }
      })
      .catch((err: Error) => {
        BLog.e("requestReply initial failed: " + err);
      });
    this.loadLikeCoinState();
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
   * 以上情形直接放行创建播放器（行为与既往一致）；其余入口登录态查云端 last_play
   * （x/player/wbi/v2），未登录或接口失败回落本地历史（HistoryLocalStore），
   * 命中阈值时合成 startAt 并 toast「已从上次位置继续播放」。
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
    try {
      let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
      if (loggedIn) {
        let info: PlayerV2Info | null = await ApiManager.getInstance().requestLastPlay(bvid, cid);
        if (info != null) {
          // 云端成功：仅按云端阈值判定，不回落本地（登录态下云端 last_play 为权威进度）；
          // 已看完（片尾 30s 内）跳过续播从头播、不 toast（实测 B 站不清空完播进度，
          // 直接续播会 seek 到片尾立即播完）
          if (info.lastPlayTime > 5 && (info.lastPlayCid == cid || info.lastPlayCid == 0)
            && !this.isWatchedToEnd(info.lastPlayTime)) {
            this.applyResume(info.lastPlayTime);
          }
        } else {
          // 接口失败：本地历史兜底
          await this.composeFromLocalHistory(bvid, cid);
        }
      } else {
        // 未登录：本地历史兜底
        await this.composeFromLocalHistory(bvid, cid);
      }
    } catch (err) {
      BLog.w("composeResumeStart err=" + err);
    }
    this.resumeChecked = true;
  }

  /**
   * 本地历史续播兜底：未登录或云端接口失败时以本机观看记录合成续播进度；
   * 已看完（片尾 30s 内）跳过续播从头播、不 toast
   */
  private async composeFromLocalHistory(bvid: string, cid: number): Promise<void> {
    let entry: LocalHistoryEntry | null = await HistoryLocalStore.get(bvid);
    if (entry != null && entry.progress > 5 && entry.cid == cid
      && !this.isWatchedToEnd(entry.progress)) {
      this.applyResume(entry.progress);
    }
  }

  /**
   * 完播判定：续播进度落在片尾 30s 内（或超过片长）视为已看完。
   * 实测（2026-11-30 模拟器）：B 站对完播条目不清空 last_play_time（返回片长毫秒值）、
   * 本地 HistoryLocalStore 亦保留片尾钳制值，直接续播会 seek 到片尾立即播完；
   * 时长不可得（0/无法解析）时不过滤，保持正常续播
   */
  private isWatchedToEnd(startAt: number): boolean {
    let durationSec: number = this.parseDurationSec(this.vInfo.duration);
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

  /**
   * 应用续播进度（合成 startAt 供 PlayerView prepared 后 seek）并提示
   */
  private applyResume(startAt: number): void {
    this.startAt = startAt;
    this.showToast('已从上次位置继续播放');
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  /**
   * 延迟应用沉浸式布局：等待路由转场动画（约 400ms）结束后再改窗口布局，
   * 避免转场期间窗口尺寸变化导致下层页面（首页列表）可见跳动；
   * padding 初始为 0（普通窗口布局下内容本就从状态栏下方开始），
   * 沉浸式生效后再设为避让高度，视频画面在屏幕上的位置保持不变。
   */
  private applyImmersiveLayout() {
    if (this.immersiveApplied || this.immersiveTimer >= 0) {
      return;
    }
    this.immersiveTimer = setTimeout(() => {
      this.immersiveTimer = -1;
      if (this.pageState === "aboutToDisappear") {
        return;
      }
      this.immersiveApplied = true;
      // 视频页沉浸式：窗口全屏布局 + 透明系统栏，系统栏显示/隐藏不再引起窗口尺寸跳变
      WindowManager.setLayoutFullScreen(true, WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE,
        WindowManager.COLOR_TRANSPARENT, theme.textPrimary);
      this.statusBarPad = px2vp(WindowManager.getStatusBarAvoidHeight());
      this.navBarPad = px2vp(WindowManager.getNavBarAvoidHeight());
    }, 450);
  }

  onPageShow() {
    this.pageState = "onPageShow";
    AppStorage.SetOrCreate('bvid', this.vInfo.bvid);
    // 沉浸式延迟到转场动画结束后应用（aboutToAppear 过早，首页会先重排）
    this.applyImmersiveLayout();
    // 多视频页叠栈时 replyCount 为全局共享键，回到本页时以本页数据恢复，
    // 避免 A 页评论数显示成 B 页的（同时驱动 VideoReply 重建绑定本页弹幕/评论源）
    if (this.vInfo.stat.reply != undefined) {
      this.replyCount = this.vInfo.stat.reply;
    }
  }

  onPageHide() {
    this.pageState = "onPageHide";
  }

  onBackPress() {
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
    // 清理未触发的沉浸式延迟定时器（快速进出页面场景）
    if (this.immersiveTimer >= 0) {
      clearTimeout(this.immersiveTimer);
      this.immersiveTimer = -1;
    }
    // 叠栈计数：仅最后一个视频页销毁时恢复系统栏与退出沉浸式布局
    let cnt: number = AppStorage.get<number>('videoPageCount') ?? 1;
    AppStorage.setOrCreate('videoPageCount', cnt - 1);
    if (cnt - 1 <= 0) {
      // 离开视频页栈兜底恢复系统栏与退出沉浸式布局（全屏状态下页面直接销毁的场景）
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
    Column() {
      if (this.resumeChecked) {
        PlayerView({ cid: this.vInfo.cid, bvid: this.vInfo.bvid, pageState: $pageState,
          startAt: this.startAt, localPath: this.localPath, videoTitle: this.vInfo.title ?? '',
          aid: this.vInfo.aid ?? 0 })
      } else {
        // 续播检查期间占位：尺寸/底色与 PlayerView 根节点一致，避免检查完成后布局跳动
        Column() {
        }
        .width('100%')
        .aspectRatio(16 / 9)
        .backgroundColor(theme.playerBg)
      }
      if (this.isPortrait && !this.playerFullScreen) {
        if (this.replyItem != null) {
          Column() {
            ReplyDetailView({ vInfo: this.vInfo })
          }.layoutWeight(1)
        } else {
          Column() {
            SlideTabBar({
              tabTitles: this.tabTitle,
              currentIndex: $currentIndex,
              titleFontSize: 14,
              barHeightVp: 40
            })
            Tabs({ index: this.currentIndex }) {
              TabContent() {
                VideoOverview({ vInfo: $vInfo, isFollowing: $isFollowing, fansCount: $fansCount, archiveCount: $archiveCount, isLiked: $isLiked, isCoined: $isCoined })
              }

              TabContent() {
                VideoReply({ vInfo: this.vInfo })
              }
            }.barHeight(0).onChange((index) => {
              if (this.replyItem == null) {
                BLog.i("onChange: " + index);
                this.currentIndex = index
              }
            }).layoutWeight(1)
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
    }
    .width('100%').height('100%')
    // 沉浸式布局：非全屏时内容避让状态栏/导航条，全屏时铺满窗口
    .padding({
      top: this.playerFullScreen ? 0 : this.statusBarPad,
      bottom: this.playerFullScreen ? 0 : this.navBarPad
    })
  }
}
