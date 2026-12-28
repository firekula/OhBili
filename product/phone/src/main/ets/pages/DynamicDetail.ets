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
import { pasteboard } from '@kit.BasicServicesKit';
import { ApiManager, BLog, DataSourceManager, DynamicItem, DynamicItemView, NavHelper, OhPageTitle,
  ReplyCursor, ReplyItem, ReplyItemView, ReplyDataSource, SpatialLayout, StringUtil, theme } from '@ohos/common';

/** 动态详情页路由参数 */
interface DynamicDetailRouteParams {
  dynamic?: DynamicItem;
}

/** 路由参数缺失时的空动态：id_str 为空，页面展示空态且不发起评论请求 */
function EmptyDynamicItem(): DynamicItem {
  let empty: DynamicItem = { id_str: '' };
  return empty;
}

/**
 * 动态详情页：动态内容（详情模式，隐藏互动底栏）+ 评论计数头 + 评论列表（游标分页）+
 * 底部评论输入栏。评论支持点赞/点踩（乐观更新，失败回滚）、回复、分享复制、删除本人评论。
 * 路由参数 { dynamic: DynamicItem }；oid 由动态 id_str 提供（19 位 id 全程按字符串处理）。
 */
@Entry
@Component
struct DynamicDetail {
  private pageNavStack: NavPathStack = new NavPathStack();
  private routeParams: DynamicDetailRouteParams | null = router.getParams() as DynamicDetailRouteParams;
  /** 路由参数：缺失/非法时页面展示空态，不发起评论请求 */
  private dynamic: DynamicItem = this.routeParams == null
    ? EmptyDynamicItem()
    : (this.routeParams.dynamic ?? EmptyDynamicItem());
  private scroller: Scroller = new Scroller();
  /** 下一页游标（0=第一页；由接口 cursor.next 更新） */
  @State next: number = 0;
  @State isEnd: boolean = false;
  @State isLoading: boolean = false;
  /** 回复目标评论（null=发表顶级评论） */
  @State replyTarget: ReplyItem | null = null;
  @State inputText: string = '';
  @State isSending: boolean = false;
  /** 评论总数：cursor.all_count 优先，缺失时回退动态模块计数 */
  @State replyCount: number = 0;
  /** 下拉刷新中（评论第一页重拉） */
  @State isRefreshing: boolean = false;
  /** 首屏评论加载失败（列表为空时可点击重试） */
  @State loadFailed: boolean = false;
  /** 评论请求进行中收到发送成功：待请求结束后补刷第一页，避免刷新被加载态吞掉 */
  private mPendingRefresh: boolean = false;
  /** 页面已销毁：异步回调首行守卫，不再写 @State / replySource() / toast */
  private mDestroyed: boolean = false;

  aboutToAppear(): void {
    if (!this.hasDynamic()) {
      return;
    }
    this.replyCount = this.statCommentCount();
    DataSourceManager.setReplyMapSource(this.oid());
    DataSourceManager.getReplySource(this.oid()).setData([]);
    this.loadReplies(0);
  }

  aboutToDisappear(): void {
    this.mDestroyed = true;
    if (this.hasDynamic()) {
      DataSourceManager.deleteReplyMapSource(this.oid());
    }
  }

  build() {
    Navigation(this.pageNavStack) {
      Column() {
        if (!this.hasDynamic()) {
          this.InvalidState()
        } else {
          Refresh({ refreshing: $$this.isRefreshing }) {
            List({ scroller: this.scroller }) {
              ListItem() {
                this.HeaderBlock()
              }
              LazyForEach(this.replySource(), (item: ReplyItem, index: number) => {
                ListItem() {
                  ReplyItemView({
                    item: item,
                    onAction: (target: ReplyItem, action: number) => {
                      this.onReplyAction(target, action);
                    },
                    onReply: (target: ReplyItem) => {
                      this.replyTarget = target;
                    },
                    onShare: (target: ReplyItem) => {
                      this.onShareReply(target);
                    },
                    onDelete: (target: ReplyItem) => {
                      this.onDeleteReply(target);
                    }
                  })
                }
              // 键值含 action/like：点赞/点踩乐观更新后键值变化触发该项重建
              }, (item: ReplyItem) => item.rpid + '-' + (item.action ?? 0) + '-' + item.like)
              ListItem() {
                this.ListFooter()
              }
            }
            .width('100%')
            .height('100%')
            .padding({ top: 8, bottom: 8, left: 12, right: 12 })
            .divider({ strokeWidth: 1, color: theme.divider })
            .edgeEffect(EdgeEffect.None)
            .scrollBar(BarState.Off)
            .onReachEnd(() => {
              this.loadReplies(this.next);
            })
          }
          .onRefreshing(() => {
            this.loadReplies(0);
          })
          .width('100%')
          .layoutWeight(1)

          this.InputBar()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(theme.pageBg)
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
    OhPageTitle({ title: '动态详情', isBack: true })
  }

  /** 列表首项：动态内容（详情模式）+ 评论计数 */
  @Builder
  private HeaderBlock() {
    Column() {
      DynamicItemView({ item: this.dynamic, detailMode: true })
      Row() {
        Text('评论 ' + this.replyCountText())
          .fontSize(15)
          .fontColor(theme.textPrimary)
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .padding({ top: 16, bottom: 8, left: 4, right: 4 })
    }
    .width('100%')
  }

  /** 列表尾项：加载中 / 首屏失败重试 / 空评论 / 没有更多 */
  @Builder
  private ListFooter() {
    Column() {
      if (this.isLoading) {
        Row() {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(theme.brandPrimary)
          Text('加载中...')
            .fontSize(12)
            .fontColor(theme.textTertiary)
            .margin({ left: 6 })
        }
        .justifyContent(FlexAlign.Center)
      } else if (this.loadFailed) {
        Text('评论加载失败，点击重试')
          .fontSize(13)
          .fontColor(theme.brandPrimary)
          .onClick(() => {
            this.loadReplies(0);
          })
      } else if (this.replySource().totalCount() == 0) {
        Text('还没有评论，快来抢沙发吧')
          .fontSize(13)
          .fontColor(theme.textTertiary)
      } else if (this.isEnd) {
        Text('没有更多评论了')
          .fontSize(12)
          .fontColor(theme.textTertiary)
      }
    }
    .width('100%')
    .padding({ top: 12, bottom: 24 })
    .alignItems(HorizontalAlign.Center)
  }

  /** 底部输入栏：回复目标 chip + 输入框 + 发送（样式对齐 VideoReply） */
  @Builder
  private InputBar() {
    Row() {
      if (this.replyTarget != null) {
        Row() {
          Text('回复 @' + this.replyTarget.member.uname)
            .fontSize(12)
            .fontColor(theme.brandPrimary)
            .maxLines(1)
          Image($r('app.media.ic_close'))
            .width(14)
            .height(14)
            .fillColor(theme.placeholder)
            .margin({ left: 6 })
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(theme.surfaceSoft)
        .borderRadius(14)
        .margin({ right: 8 })
        .onClick(() => {
          this.replyTarget = null;
        })
      }
      TextInput({
        text: this.inputText,
        placeholder: this.replyTarget != null
          ? '回复 @' + this.replyTarget.member.uname + ':'
          : '发条友善的评论吧'
      })
        .layoutWeight(1)
        .height(36)
        .fontSize(14)
        .fontColor(theme.textPrimary)
        .placeholderColor(theme.placeholder)
        .placeholderFont({ size: 14 })
        .backgroundColor(theme.surfaceSoft)
        .borderRadius(18)
        .padding({ left: 14, right: 14 })
        .onChange((value: string) => {
          this.inputText = value;
        })

      Text(this.isSending ? '发送中' : '发送')
        .fontSize(14)
        .fontColor(this.canSend() ? theme.brandPrimary : theme.placeholder)
        .fontWeight(FontWeight.Medium)
        .margin({ left: 12 })
        .onClick(() => {
          this.onSendClick();
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(theme.surface)
  }

  /** 动态参数缺失/非法时的空态 */
  @Builder
  private InvalidState() {
    Column() {
      Text('动态不存在或已删除')
        .fontSize(16)
        .fontColor(theme.textPrimary)
        .fontWeight(FontWeight.Medium)
      Text('返回上一页刷新后重试')
        .fontSize(14)
        .fontColor(theme.textSecondary)
        .margin({ top: 12 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  private hasDynamic(): boolean {
    return this.dynamic != null && this.dynamic.id_str != null && this.dynamic.id_str.length > 0;
  }

  /** 动态 id（19 位字符串，禁止 Number 转换） */
  private oid(): string {
    return this.hasDynamic() ? this.dynamic.id_str : '';
  }

  /** 动态模块评论计数（接口缺失时归零） */
  private statCommentCount(): number {
    if (this.dynamic == null || this.dynamic.modules == null
      || this.dynamic.modules.module_stat == null || this.dynamic.modules.module_stat.comment == null) {
      return 0;
    }
    return this.dynamic.modules.module_stat.comment.count ?? 0;
  }

  private replyCountText(): string {
    return StringUtil.generateCN(this.replyCount);
  }

  private replySource(): ReplyDataSource {
    return DataSourceManager.getReplySource(this.oid());
  }

  /**
   * 加载评论：next=0 拉第一页（重置列表），next>0 追加下一页；
   * 加载中/已翻尽时忽略，避免 onReachEnd 重复触发。
   * 下拉刷新与 onReachEnd 共用此入口：无论发起与否、成功或失败，
   * isRefreshing 都要在本次调用结束前归位，避免刷新动画悬挂。
   */
  private loadReplies(next: number): void {
    if (!this.hasDynamic() || this.isLoading) {
      this.isRefreshing = false;
      return;
    }
    if (next > 0 && this.isEnd) {
      this.isRefreshing = false;
      return;
    }
    this.isLoading = true;
    this.loadFailed = false;
    ApiManager.getInstance()
      .requestDynamicReply(this.oid(), next, 0)
      .then((cursor: ReplyCursor) => {
        if (this.mDestroyed) {
          return;
        }
        this.isLoading = false;
        this.isRefreshing = false;
        if (cursor != null) {
          this.next = cursor.next ?? 0;
          this.isEnd = cursor.is_end ?? true;
          if (cursor.all_count != undefined) {
            this.replyCount = cursor.all_count;
          }
        } else {
          this.onLoadRepliesFailed(next);
        }
        this.flushPendingRefresh();
      })
      .catch((err: Error) => {
        if (this.mDestroyed) {
          return;
        }
        BLog.e('DynamicDetail requestDynamicReply err: ' + err);
        this.isLoading = false;
        this.isRefreshing = false;
        this.onLoadRepliesFailed(next);
        this.flushPendingRefresh();
      });
  }

  /** 发送成功时若有评论请求在飞，请求结束后补刷第一页（仅一次） */
  private flushPendingRefresh(): void {
    if (!this.mPendingRefresh) {
      return;
    }
    this.mPendingRefresh = false;
    this.loadReplies(0);
  }

  private onLoadRepliesFailed(next: number): void {
    if (next == 0 && this.replySource().totalCount() == 0) {
      this.loadFailed = true;
    } else if (next > 0) {
      this.showToast('评论加载失败，请重试');
    }
  }

  /** 是否可发送：有内容、非发送中 */
  private canSend(): boolean {
    return !this.isSending && this.inputText.trim().length > 0;
  }

  private onSendClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    if (!this.canSend()) {
      return;
    }
    let message: string = this.inputText.trim();
    let root: number = this.replyTarget != null ? this.replyTarget.rpid : 0;
    let parent: number = root;
    this.isSending = true;
    ApiManager.getInstance()
      .requestReplyAdd(this.oid(), root, parent, message, 11)
      .then((ok: boolean) => {
        if (this.mDestroyed) {
          return;
        }
        this.isSending = false;
        if (ok) {
          this.inputText = '';
          this.replyTarget = null;
          this.showToast('评论成功');
          if (this.isLoading) {
            this.mPendingRefresh = true;
          } else {
            this.loadReplies(0);
          }
        } else {
          this.showToast('评论失败，请重试');
        }
      })
      .catch((err: Error) => {
        if (this.mDestroyed) {
          return;
        }
        BLog.e('DynamicDetail requestReplyAdd err: ' + err);
        this.isSending = false;
        this.showToast('评论失败，请重试');
      });
  }

  /** 评论点赞/点踩：乐观更新本地计数与状态，失败回滚 */
  private onReplyAction(item: ReplyItem, action: number): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    let prevAction: number = item.action ?? 0;
    let prevLike: number = item.like;
    if (action === 1 && prevAction !== 1) {
      item.like = prevLike + 1;
    } else if (action !== 1 && prevAction === 1) {
      item.like = prevLike - 1;
    }
    // 请求动作 0=取消赞 1=赞 2=踩 3=取消踩 → 模型值 0=无 1=赞 2=踩
    item.action = (action === 1 || action === 2) ? action : 0;
    this.replySource().notifyDataReload();
    ApiManager.getInstance()
      .requestReplyAction(this.oid(), item.rpid, action, 11)
      .then((ok: boolean) => {
        if (this.mDestroyed) {
          return;
        }
        if (!ok) {
          this.rollbackReplyAction(item, prevAction, prevLike);
          this.showToast('操作失败，请重试');
        }
      })
      .catch((err: Error) => {
        if (this.mDestroyed) {
          return;
        }
        BLog.e('DynamicDetail requestReplyAction err: ' + err);
        this.rollbackReplyAction(item, prevAction, prevLike);
        this.showToast('操作失败，请重试');
      });
  }

  private rollbackReplyAction(item: ReplyItem, prevAction: number, prevLike: number): void {
    item.action = prevAction;
    item.like = prevLike;
    this.replySource().notifyDataReload();
  }

  /** 分享评论：复制【评论】内容 + 动态短链 */
  private onShareReply(item: ReplyItem): void {
    let text: string = '【评论】' + item.content.message + ' https://t.bilibili.com/' + this.oid();
    let systemPasteboard = pasteboard.getSystemPasteboard();
    let pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    systemPasteboard.setData(pasteData);
    this.showToast('评论已复制');
  }

  /** 删除本人评论（长按菜单入口，二次确认后请求删除） */
  private onDeleteReply(item: ReplyItem): void {
    AlertDialog.show({
      title: '删除评论',
      message: '删除后不可恢复，确定删除这条评论吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: theme.danger,
        action: () => {
          this.doDeleteReply(item);
        }
      }
    });
  }

  private doDeleteReply(item: ReplyItem): void {
    ApiManager.getInstance()
      .requestReplyDel(this.oid(), item.rpid, 11)
      .then((ok: boolean) => {
        if (this.mDestroyed) {
          return;
        }
        if (ok) {
          this.replySource().removeData(item);
          if (this.replyTarget === item) {
            this.replyTarget = null;
          }
          this.replyCount = Math.max(0, this.replyCount - 1);
          this.showToast('已删除');
        } else {
          this.showToast('删除失败，请重试');
        }
      })
      .catch((err: Error) => {
        if (this.mDestroyed) {
          return;
        }
        BLog.e('DynamicDetail requestReplyDel err: ' + err);
        this.showToast('删除失败，请重试');
      });
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }
}
