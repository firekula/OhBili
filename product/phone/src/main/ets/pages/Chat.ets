/**
 * Copyright (c) 2023 Wathinst <wxz@xkzhineng.com>
 * OhBili is licensed under Mulan PSL v2.
 * You can use this software according to the terms and conditions of the Mulan PSL v2.
 * You may obtain a copy of Mulan PSL v2 at:
 * http://license.coscl.org.cn/MulanPSL2/
 * THIS SOFTWARE IS PROVIDED ON AN "AS IS" BASIS, WITHOUT WARRANTIES OF ANY KIND,
 * EITHER EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO NON-INFRINGEMENT,
 * MERCHANTABILITY OR FIT FOR A PARTICULAR PURPOSE.
 * See the Mulan PSL v2 for more details.
 */

import router from '@ohos.router';
import {
  ApiManager,
  ApiResponse,
  BLog,
  ChatImageInfo,
  ChatMessage,
  ChatMessagesResponse,
  NavHelper,
  extractChatEmote,
  extractChatImage,
  extractChatText,
  OhPageTitle,
  ReplyTextParser,
  ReplyTextSegment,
  SpatialLayout,
  theme
} from '@ohos/common';

/** 页面加载状态 */
enum LoadState {
  Loading,
  Error,
  Content
}

/** 私信会话页路由参数（router.getParams 单次转型后按类型访问） */
interface ChatRouteParams {
  mid?: number
  name?: string
}

/** 轮询间隔（毫秒） */
const CHAT_POLL_INTERVAL: number = 10000;
/** 每次拉取条数 */
const CHAT_PAGE_SIZE: number = 20;

/**
 * 私信会话页：与单个用户的历史消息流 + 文本收发。
 * 消息气泡：本人（sender_uid 等于本机 mid）右侧品牌色底白字，
 * 对方左侧白底灰字；10s 轮询重拉最新；下拉刷新重拉首屏。
 * 路由参数 { mid: number, name: string }。
 */
@Entry
@Component
struct ChatPage {
  private routeParams: ChatRouteParams | null = router.getParams() as ChatRouteParams;
  private talkerId: number = this.routeParams == null ? 0 : (this.routeParams.mid ?? 0);
  private chatTitle: string = this.routeParams == null ? '' : (this.routeParams.name ?? '');
  /** 本机登录 mid（气泡左右侧判定） */
  private selfMid: string = AppStorage.get<string>('ohBiliDedeUserId') ?? '';
  private scroller: Scroller = new Scroller();
  private pollTimer: number = -1;
  /** 向上翻页游标（最新一页响应的 min_seqno；>0 且 hasMore 时可拉更早历史） */
  private historyCursor: number = 0;
  /** 服务端更早方向是否还有历史（翻尽置 false 停翻） */
  private historyHasMore: boolean = false;
  /** 触顶加载历史防重入锁（含前插后视口校正窗口，校正完成后才释放） */
  private loadingOlder: boolean = false;
  /** 首次滚底完成后才允许触顶翻页（避免初始布局在顶部时误触发） */
  private historyArmed: boolean = false;
  @State state: LoadState = LoadState.Loading;
  @State msgs: ChatMessage[] = [];
  @State inputText: string = '';
  @State isRefreshing: boolean = false;
  @State sending: boolean = false;
  /** 用户视口是否位于消息列表底部（轮询滚底判定，onScrollIndex 维护） */
  @State isNearBottom: boolean = true;

  aboutToAppear() {
    if (this.talkerId == null || this.talkerId <= 0) {
      this.state = LoadState.Error;
      return;
    }
    this.loadMessages(true, true);
    this.pollTimer = setInterval(() => {
      this.loadMessages(false, false);
    }, CHAT_POLL_INTERVAL);
  }

  aboutToDisappear() {
    if (this.pollTimer > 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  /**
   * 拉取最新一页：接口按时间逆序返回，反转为正序渲染。
   * first（首屏/重试）整页替换并滚底；非首次按 msg_seqno 合并新增消息
   * （保留已加载的历史，不破坏阅读位置），仅当 forceBottom（发送后）
   * 或用户本就在底部（新消息到达）时滚底，阅读历史时静默更新。
   */
  private loadMessages(first: boolean, forceBottom: boolean): void {
    ApiManager.getInstance().requestChatMessages(this.talkerId, CHAT_PAGE_SIZE)
      .then((resp: ApiResponse<ChatMessagesResponse>) => {
        this.isRefreshing = false;
        if (resp.code == -1 || resp.result == null || resp.result.code != 0
          || resp.result.data == null) {
          BLog.e("loadMessages failed, code=" + resp.code
            + ", bizCode=" + (resp.result == null ? -1 : resp.result.code));
          if (first) {
            this.state = LoadState.Error;
          }
          return;
        }
        this.state = LoadState.Content;
        let messages: ChatMessage[] = resp.result.data.messages ?? [];
        let ordered: ChatMessage[] = [];
        for (let i: number = messages.length - 1; i >= 0; i--) {
          ordered.push(messages[i]);
        }
        if (first || this.msgs.length == 0) {
          this.msgs = ordered;
          this.historyCursor = resp.result.data.min_seqno ?? 0;
          this.historyHasMore = (resp.result.data.has_more ?? 0) == 1 && this.historyCursor > 0;
          this.scrollToBottom(true);
          return;
        }
        let appended: ChatMessage[] = this.mergeNewMessages(ordered);
        if (appended.length > 0) {
          this.msgs = this.msgs.concat(appended);
        }
        if (forceBottom || this.isNearBottom) {
          this.scrollToBottom(false);
        }
      }).catch(() => {
        this.isRefreshing = false;
        if (first) {
          this.state = LoadState.Error;
        }
      });
  }

  /**
   * 触顶加载更早历史：end_seqno=当前游标（最新一页响应的 min_seqno），
   * 返回更早一页；按 msg_seqno 去重后前插，scrollToIndex 对齐原首条
   * 保留阅读位置；空页/翻尽置 historyHasMore=false 停翻。
   */
  private loadOlderMessages(): void {
    if (this.state != LoadState.Content || this.loadingOlder || !this.historyArmed
      || !this.historyHasMore || this.historyCursor <= 0) {
      return;
    }
    this.loadingOlder = true;
    let cursor: number = this.historyCursor;
    ApiManager.getInstance().requestChatMessages(this.talkerId, CHAT_PAGE_SIZE, cursor)
      .then((resp: ApiResponse<ChatMessagesResponse>) => {
        if (resp.code == -1 || resp.result == null || resp.result.code != 0
          || resp.result.data == null) {
          BLog.e("loadOlder failed, code=" + resp.code
            + ", bizCode=" + (resp.result == null ? -1 : resp.result.code));
          this.loadingOlder = false;
          return;
        }
        let messages: ChatMessage[] = resp.result.data.messages ?? [];
        let older: ChatMessage[] = [];
        for (let i: number = messages.length - 1; i >= 0; i--) {
          older.push(messages[i]);
        }
        let fresh: ChatMessage[] = this.mergeNewMessages(older);
        let newCursor: number = resp.result.data.min_seqno ?? 0;
        if (fresh.length == 0) {
          // 服务端返回空页/全部重复：翻尽停翻
          this.historyHasMore = false;
          this.loadingOlder = false;
          return;
        }
        this.msgs = fresh.concat(this.msgs);
        this.historyCursor = newCursor;
        this.historyHasMore = (resp.result.data.has_more ?? 0) == 1
          && newCursor > 0 && newCursor < cursor;
        // 等前插布局完成后把原首条对齐回视口顶部，再释放防重入锁
        setTimeout(() => {
          this.scroller.scrollToIndex(fresh.length, false, ScrollAlign.START);
          this.loadingOlder = false;
        }, 50);
      }).catch(() => {
        this.loadingOlder = false;
      });
  }

  /**
   * 按 msg_seqno 过滤掉已在列表中的消息，返回新增部分
   * @param candidates 候选消息（正序）
   */
  private mergeNewMessages(candidates: ChatMessage[]): ChatMessage[] {
    let existing: Set<number> = new Set<number>();
    for (let i: number = 0; i < this.msgs.length; i++) {
      existing.add(this.msgs[i].msg_seqno ?? 0);
    }
    let fresh: ChatMessage[] = [];
    for (let i: number = 0; i < candidates.length; i++) {
      let seqno: number = candidates[i].msg_seqno ?? 0;
      if (!existing.has(seqno)) {
        fresh.push(candidates[i]);
        existing.add(seqno);
      }
    }
    return fresh;
  }

  /**
   * 等列表布局完成后滚到底部（最新消息）；
   * armHistory 为 true 时（首屏）滚底完成后才开启触顶翻页。
   */
  private scrollToBottom(armHistory: boolean): void {
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
      if (armHistory) {
        this.historyArmed = true;
      }
    }, 100);
  }

  /** 发送文本：成功后清空输入并重拉，失败 toast「发送失败」 */
  private sendMsg(): void {
    let text: string = this.inputText.trim();
    if (text.length == 0 || this.sending) {
      return;
    }
    this.sending = true;
    ApiManager.getInstance().sendChatMsg(this.talkerId, text)
      .then((ok: boolean) => {
        this.sending = false;
        if (ok) {
          this.inputText = '';
          // 发送后主动刷新并滚底（展示自己刚发出的消息）
          this.loadMessages(false, true);
        } else {
          this.showToastMsg('发送失败');
        }
      }).catch(() => {
        this.sending = false;
        this.showToastMsg('发送失败');
      });
  }

  /** 消息是否为本机发送（右侧气泡判定） */
  private isSelfMsg(msg: ChatMessage): boolean {
    if (this.selfMid === '') {
      return false;
    }
    return (msg.sender_uid ?? 0).toString() === this.selfMid;
  }

  private retryLoad(): void {
    this.state = LoadState.Loading;
    this.loadMessages(true, true);
  }

  private showToastMsg(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
      if (this.state == LoadState.Loading) {
        Column() {
          LoadingProgress()
            .width(36)
            .height(36)
          Text('加载中...')
            .fontSize(14)
            .fontColor(theme.textSecondary)
            .margin({ top: 12 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.state == LoadState.Error) {
        // 未登录/请求失败：错误态可重试，不白屏
        Column() {
          Text('加载失败或需要登录')
            .fontSize(16)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
          Button('重试')
            .width(240)
            .margin({ top: 16 })
            .onClick(() => {
              this.retryLoad();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.msgs.length == 0) {
        // 空会话：不打扰式占位（输入栏仍可用）
        Column() {
          Text('暂无消息')
            .fontSize(14)
            .fontColor(theme.textSecondary)
          Text('打个招呼吧~')
            .fontSize(12)
            .fontColor(theme.textFaint)
            .margin({ top: 6 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)

        this.inputBar()
      } else {
        Refresh({ refreshing: $$this.isRefreshing }) {
          List({ scroller: this.scroller }) {
            ForEach(this.msgs, (msg: ChatMessage) => {
              ListItem() {
                this.bubbleRow(msg)
              }
            }, (msg: ChatMessage) => (msg.msg_key ?? 0).toString() + '_'
              + (msg.timestamp ?? 0).toString())
          }
          .width('100%')
          .height('100%')
          .padding({ top: 8, bottom: 8 })
          .edgeEffect(EdgeEffect.None)
          .scrollBar(BarState.Off)
          .onScrollIndex((first: number, last: number) => {
            this.isNearBottom = last >= this.msgs.length - 2;
          })
          .onReachStart(() => {
            this.loadOlderMessages();
          })
        }
        .onRefreshing(() => {
          // 下拉刷新按合并语义重拉最新（保留已加载历史，滚底遵循底部判定）
          this.loadMessages(false, false);
        })
        .width('100%')
        .layoutWeight(1)

        this.inputBar()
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
    OhPageTitle({ title: this.chatTitle, isBack: true })
  }

  /** 底部输入行：输入框 + 发送按钮 */
  @Builder
  private inputBar() {
    Row() {
      TextInput({ text: this.inputText, placeholder: '发个消息呗~' })
        .layoutWeight(1)
        .height(40)
        .fontSize(14)
        .backgroundColor(theme.surface)
        .borderRadius(20)
        .padding({ left: 14, right: 14 })
        .onChange((value: string) => {
          this.inputText = value;
        })
        .onSubmit(() => {
          this.sendMsg();
        })
      Button('发送')
        .margin({ left: 8 })
        .height(40)
        .fontSize(14)
        .padding({ left: 16, right: 16 })
        .enabled(this.inputText.trim().length > 0 && !this.sending)
        .onClick(() => {
          this.sendMsg();
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .background(theme.surface)
    .border({ width: { top: 0.5 }, color: theme.border })
  }

  private chatSegments(msg: ChatMessage): ReplyTextSegment[] {
    return ReplyTextParser.parse(extractChatText(msg), extractChatEmote(msg));
  }

  private chatImageUrl(msg: ChatMessage): string {
    let image: ChatImageInfo | null = extractChatImage(msg);
    return image != null ? image.url : '';
  }

  private chatImageHeight(msg: ChatMessage): number {
    let image: ChatImageInfo | null = extractChatImage(msg);
    if (image == null || image.width <= 0 || image.height <= 0) {
      return 180;
    }
    let v: number = 180 * image.height / image.width;
    return Math.max(90, Math.min(240, v));
  }

  /** 文本气泡：解析 [xxx] 表情为内联图片，支持默认表情兜底 */
  @Builder
  private chatTextBubble(msg: ChatMessage, self: boolean) {
    Text() {
      ForEach(this.chatSegments(msg), (seg: ReplyTextSegment) => {
        if (seg.emoteUrl.length > 0) {
          ImageSpan(seg.emoteUrl)
            .width(seg.emoteBig ? 24 : 18)
            .height(seg.emoteBig ? 24 : 18)
            .verticalAlign(ImageSpanAlignment.CENTER)
            .objectFit(ImageFit.Contain)
        } else {
          Span(seg.text)
        }
      }, (seg: ReplyTextSegment) => seg.key)
    }
    .fontSize(15)
    .fontColor(self ? theme.onBrand : theme.textPrimary)
    .backgroundColor(self ? theme.brandPrimary : theme.surface)
    .borderRadius(10)
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .constraintSize({ maxWidth: '72%' })
  }

  /**
   * 消息气泡：本人右侧品牌色底白字圆角，对方左侧白底灰字；图片消息渲染缩略图
   */
  @Builder
  private bubbleRow(msg: ChatMessage) {
    Row() {
      if (this.isSelfMsg(msg)) {
        Blank()
        if (this.chatImageUrl(msg).length > 0) {
          Image(this.chatImageUrl(msg))
            .width(180)
            .height(this.chatImageHeight(msg))
            .borderRadius(10)
            .objectFit(ImageFit.Cover)
            .backgroundColor(theme.surface)
            .onClick(() => {
              NavHelper.goGallery([this.chatImageUrl(msg)], 0);
            })
        } else {
          this.chatTextBubble(msg, true)
        }
      } else {
        if (this.chatImageUrl(msg).length > 0) {
          Image(this.chatImageUrl(msg))
            .width(180)
            .height(this.chatImageHeight(msg))
            .borderRadius(10)
            .objectFit(ImageFit.Cover)
            .backgroundColor(theme.surface)
            .onClick(() => {
              NavHelper.goGallery([this.chatImageUrl(msg)], 0);
            })
        } else {
          this.chatTextBubble(msg, false)
        }
        Blank()
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 4, bottom: 4 })
  }
}
