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
  ChatMessage,
  ChatMessagesResponse,
  extractChatText,
  OhNavBar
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
 * 消息气泡：本人（sender_uid 等于本机 mid）右侧 #fb7299 白字，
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
  @State state: LoadState = LoadState.Loading;
  @State msgs: ChatMessage[] = [];
  @State inputText: string = '';
  @State isRefreshing: boolean = false;
  @State sending: boolean = false;

  aboutToAppear() {
    if (this.talkerId == null || this.talkerId <= 0) {
      this.state = LoadState.Error;
      return;
    }
    this.loadMessages(true);
    this.pollTimer = setInterval(() => {
      this.loadMessages(false);
    }, CHAT_POLL_INTERVAL);
  }

  aboutToDisappear() {
    if (this.pollTimer > 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  /**
   * 拉取会话消息：接口按时间逆序返回，反转为正序渲染；
   * first（首屏/下拉刷新）失败置错误态，轮询失败静默保留现有消息。
   */
  private loadMessages(first: boolean): void {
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
        this.msgs = ordered;
        this.scrollToBottom();
      }).catch(() => {
        this.isRefreshing = false;
        if (first) {
          this.state = LoadState.Error;
        }
      });
  }

  /** 等列表布局完成后滚到底部（最新消息） */
  private scrollToBottom(): void {
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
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
          this.loadMessages(false);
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
    this.loadMessages(true);
  }

  private showToastMsg(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  build() {
    Column() {
      OhNavBar({ title: this.chatTitle, isBack: true })

      if (this.state == LoadState.Loading) {
        Column() {
          LoadingProgress()
            .width(36)
            .height(36)
          Text('加载中...')
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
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
            .fontColor($r('app.color.text_primary'))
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
            .fontColor($r('app.color.text_secondary'))
          Text('打个招呼吧~')
            .fontSize(12)
            .fontColor($r('app.color.text_faint'))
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
        }
        .onRefreshing(() => {
          this.loadMessages(true);
        })
        .width('100%')
        .layoutWeight(1)

        this.inputBar()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }

  /** 底部输入行：输入框 + 发送按钮 */
  @Builder
  private inputBar() {
    Row() {
      TextInput({ text: this.inputText, placeholder: '发个消息呗~' })
        .layoutWeight(1)
        .height(40)
        .fontSize(14)
        .backgroundColor($r('app.color.surface'))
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
    .backgroundColor($r('app.color.surface'))
    .border({ width: { top: 0.5 }, color: $r('app.color.border') })
  }

  /**
   * 消息气泡：本人右侧 #fb7299 白字圆角，对方左侧白底灰字
   */
  @Builder
  private bubbleRow(msg: ChatMessage) {
    Row() {
      if (this.isSelfMsg(msg)) {
        Blank()
        Text(extractChatText(msg))
          .fontSize(15)
          .fontColor(Color.White)
          .backgroundColor('#fb7299')
          .borderRadius(10)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .constraintSize({ maxWidth: '72%' })
      } else {
        Text(extractChatText(msg))
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.surface'))
          .borderRadius(10)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .constraintSize({ maxWidth: '72%' })
        Blank()
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 4, bottom: 4 })
  }
}
