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
import {
  ApiManager,
  ApiResponse,
  BaseVideo,
  EmptyBaseVideo,
  extractChatText,
  MessageEntry,
  MessageFeedDataSource,
  MsgFeedAtResponse,
  MsgFeedLikeResponse,
  MsgFeedReplyResponse,
  NavHelper,
  SessionInfo,
  SessionListResponse,
  StringUtil,
  SysNoticeResponse,
  theme
} from '@ohos/common';

/** 子页签索引 */
let TAB_REPLY: number = 0;
let TAB_AT: number = 1;
let TAB_LIKE: number = 2;
let TAB_SYS: number = 3;
let TAB_DM: number = 4;

/**
 * 消息中心页：回复/@我/收到的赞/系统通知 四类消息流（游标分页）；
 * 未登录显示占位；进入页面刷新未读总数徽标（AppStorage ohBiliMsgUnreadTotal）。
 */
@Entry
@Component
struct MessagePage {
  /** 沉浸式避让：状态栏高度（vp），PhoneAbility 启动写入并随 avoidAreaChange 更新 */
  @StorageProp('ohBiliStatusBarPad') statusBarPad: number = 0;
  /** 沉浸式避让：导航条/三键栏高度（vp） */
  @StorageProp('ohBiliNavBarPad') navBarPad: number = 0;
  @StorageLink('isOhBiliLoggedIn') mLoggedIn: boolean = false;
  @StorageLink('ohBiliMsgUnreadTotal') mUnreadTotal: number = 0;
  @State mCurrentTab: number = TAB_REPLY;
  @State mReplyLoaded: boolean = false;
  @State mAtLoaded: boolean = false;
  @State mLikeLoaded: boolean = false;
  @State mSysLoaded: boolean = false;
  @State mDmLoaded: boolean = false;
  // 各 Tab 首屏错误态文案（空串表示无错误）
  @State mReplyError: string = '';
  @State mAtError: string = '';
  @State mLikeError: string = '';
  @State mSysError: string = '';
  @State mDmError: string = '';
  // 私信会话列表（TAB_DM，单页拉取）
  @State mDmSessions: SessionInfo[] = [];
  private mReplySource: MessageFeedDataSource = new MessageFeedDataSource();
  private mAtSource: MessageFeedDataSource = new MessageFeedDataSource();
  private mLikeSource: MessageFeedDataSource = new MessageFeedDataSource();
  private mSysSource: MessageFeedDataSource = new MessageFeedDataSource();
  // 游标分页状态（不驱动 UI）
  private mReplyId: number = 0;
  private mReplyEnd: boolean = false;
  private mReplyLoading: boolean = false;
  private mAtId: number = 0;
  private mAtEnd: boolean = false;
  private mAtLoading: boolean = false;
  private mLikeId: number = 0;
  private mLikeEnd: boolean = false;
  private mLikeLoading: boolean = false;
  private mSysEnd: boolean = false;
  private mSysLoading: boolean = false;

  aboutToAppear() {
    if (this.mLoggedIn) {
      this.loadReply(true);
    }
  }

  onPageShow() {
    this.refreshUnread();
  }

  /**
   * 刷新未读总数（徽标与 MoreServerView 共享 AppStorage 键）
   */
  private refreshUnread(): void {
    if (!this.mLoggedIn) {
      this.mUnreadTotal = 0;
      return;
    }
    ApiManager.getInstance().requestMsgFeedUnread().then((data) => {
      if (data == null) {
        return;
      }
      let total: number = (data.reply ?? 0) + (data.at ?? 0)
        + (data.like ?? 0) + (data.sys ?? 0);
      AppStorage.setOrCreate('ohBiliMsgUnreadTotal', total);
    }).catch(() => {
    });
  }

  private switchTab(index: number): void {
    this.mCurrentTab = index;
    if (!this.mLoggedIn) {
      return;
    }
    if (index == TAB_REPLY && !this.mReplyLoaded) {
      this.loadReply(true);
    } else if (index == TAB_AT && !this.mAtLoaded) {
      this.loadAt(true);
    } else if (index == TAB_LIKE && !this.mLikeLoaded) {
      this.loadLike(true);
    } else if (index == TAB_SYS && !this.mSysLoaded) {
      this.loadSys(true);
    } else if (index == TAB_DM && !this.mDmLoaded) {
      this.loadDm();
    }
  }

  // ---------- 数据加载（游标分页） ----------

  private loadReply(first: boolean): void {
    if (this.mReplyLoading) {
      return;
    }
    this.mReplyLoading = true;
    ApiManager.getInstance().requestMsgFeedReply(first ? 0 : this.mReplyId, '')
      .then((resp: ApiResponse<MsgFeedReplyResponse>) => {
        this.mReplyLoading = false;
        this.mReplyLoaded = true;
        if (resp.code == -1 || resp.result == null) {
          this.mReplyError = '网络异常，请检查网络后重试';
          return;
        }
        if (resp.result.code != 0) {
          this.mReplyError = '加载失败（' + resp.result.code + ' ' + (resp.result.message ?? '') + '）';
          return;
        }
        if (resp.result.data == null) {
          return;
        }
        this.mReplyError = '';
        let data = resp.result.data;
        let items = data.items ?? [];
        let entries: MessageEntry[] = [];
        for (let i: number = 0; i < items.length; i++) {
          let item = items[i];
          let entry: MessageEntry = {
            key: 'r' + (item.id ?? 0) + '_' + i,
            avatar: item.user == null ? '' : (item.user.avatar ?? ''),
            title: item.user == null ? '' : (item.user.nickname ?? ''),
            time: 0,
            summary: item.item == null ? '' : (item.item.reply ?? ''),
            sourceTitle: item.item == null ? '' : (item.item.source_content ?? ''),
            bvid: this.extractBvid(item.item == null ? '' : (item.item.target_id ?? ''))
          };
          entries.push(entry);
        }
        if (first) {
          this.mReplySource.setData(entries);
        } else {
          this.mReplySource.appendData(entries);
        }
        if (data.cursor != null) {
          this.mReplyId = data.cursor.id ?? 0;
          this.mReplyEnd = data.cursor.is_end ?? true;
        } else {
          this.mReplyEnd = true;
        }
      }).catch(() => {
        this.mReplyLoading = false;
        this.mReplyLoaded = true;
      });
  }

  private loadAt(first: boolean): void {
    if (this.mAtLoading) {
      return;
    }
    this.mAtLoading = true;
    ApiManager.getInstance().requestMsgFeedAt(first ? 0 : this.mAtId, '')
      .then((resp: ApiResponse<MsgFeedAtResponse>) => {
        this.mAtLoading = false;
        this.mAtLoaded = true;
        if (resp.code == -1 || resp.result == null) {
          this.mAtError = '网络异常，请检查网络后重试';
          return;
        }
        if (resp.result.code != 0) {
          this.mAtError = '加载失败（' + resp.result.code + ' ' + (resp.result.message ?? '') + '）';
          return;
        }
        if (resp.result.data == null) {
          return;
        }
        this.mAtError = '';
        let data = resp.result.data;
        let items = data.items ?? [];
        let entries: MessageEntry[] = [];
        for (let i: number = 0; i < items.length; i++) {
          let item = items[i];
          let entry: MessageEntry = {
            key: 'a' + (item.id ?? 0) + '_' + i,
            avatar: item.user == null ? '' : (item.user.avatar ?? ''),
            title: item.user == null ? '' : (item.user.nickname ?? ''),
            time: item.item == null ? 0 : (item.item.at_time ?? 0),
            summary: item.item == null ? '' : (item.item.content ?? ''),
            sourceTitle: '',
            bvid: this.extractBvid(item.item == null ? '' : (item.item.target_id ?? ''))
          };
          entries.push(entry);
        }
        if (first) {
          this.mAtSource.setData(entries);
        } else {
          this.mAtSource.appendData(entries);
        }
        if (data.cursor != null) {
          this.mAtId = data.cursor.id ?? 0;
          this.mAtEnd = data.cursor.is_end ?? true;
        } else {
          this.mAtEnd = true;
        }
      }).catch(() => {
        this.mAtLoading = false;
        this.mAtLoaded = true;
      });
  }

  private loadLike(first: boolean): void {
    if (this.mLikeLoading) {
      return;
    }
    this.mLikeLoading = true;
    ApiManager.getInstance().requestMsgFeedLike(first ? 0 : this.mLikeId, '')
      .then((resp: ApiResponse<MsgFeedLikeResponse>) => {
        this.mLikeLoading = false;
        this.mLikeLoaded = true;
        if (resp.code == -1 || resp.result == null) {
          this.mLikeError = '网络异常，请检查网络后重试';
          return;
        }
        if (resp.result.code != 0) {
          this.mLikeError = '加载失败（' + resp.result.code + ' ' + (resp.result.message ?? '') + '）';
          return;
        }
        if (resp.result.data == null) {
          return;
        }
        this.mLikeError = '';
        let data = resp.result.data;
        let items = data.items ?? [];
        let entries: MessageEntry[] = [];
        for (let i: number = 0; i < items.length; i++) {
          let item = items[i];
          let entry: MessageEntry = {
            key: 'l' + (item.id ?? 0) + '_' + i,
            avatar: item.user == null ? '' : (item.user.avatar ?? ''),
            title: item.user == null ? '' : (item.user.nickname ?? ''),
            time: item.item == null ? 0 : (item.item.like_time ?? 0),
            summary: '',
            sourceTitle: item.item == null ? '' : (item.item.title ?? ''),
            bvid: this.extractBvid(item.item == null ? '' : (item.item.target_id ?? ''))
          };
          entries.push(entry);
        }
        if (first) {
          this.mLikeSource.setData(entries);
        } else {
          this.mLikeSource.appendData(entries);
        }
        if (data.cursor != null) {
          this.mLikeId = data.cursor.id ?? 0;
          this.mLikeEnd = data.cursor.is_end ?? true;
        } else {
          this.mLikeEnd = true;
        }
      }).catch(() => {
        this.mLikeLoading = false;
        this.mLikeLoaded = true;
      });
  }

  private loadSys(first: boolean): void {
    if (this.mSysLoading) {
      return;
    }
    this.mSysLoading = true;
    ApiManager.getInstance().requestSysNotices('')
      .then((resp: ApiResponse<SysNoticeResponse>) => {
        this.mSysLoading = false;
        this.mSysLoaded = true;
        if (resp.code == -1 || resp.result == null) {
          this.mSysError = '网络异常，请检查网络后重试';
          return;
        }
        if (resp.result.code != 0) {
          this.mSysError = '加载失败（' + resp.result.code + ' ' + (resp.result.message ?? '') + '）';
          return;
        }
        if (resp.result.data == null) {
          return;
        }
        this.mSysError = '';
        let items = resp.result.data.notify_list ?? [];
        let entries: MessageEntry[] = [];
        for (let i: number = 0; i < items.length; i++) {
          let item = items[i];
          let entry: MessageEntry = {
            key: 's' + (item.id ?? '') + '_' + i,
            avatar: item.cover ?? '',
            title: item.title ?? '',
            time: item.time ?? 0,
            summary: item.content ?? '',
            sourceTitle: '',
            bvid: ''
          };
          entries.push(entry);
        }
        if (first) {
          this.mSysSource.setData(entries);
        } else {
          this.mSysSource.appendData(entries);
        }
        // 系统通知单页拉取，翻页游标暂不支持（单页 20 条）
        this.mSysEnd = true;
      }).catch(() => {
        this.mSysLoading = false;
        this.mSysLoaded = true;
      });
  }

  /**
   * 目标 id 解析：仅 bvid（BV 开头）可跳视频页，aid 等解析不出则空串
   */
  private extractBvid(targetId: string): string {
    if (targetId != null && targetId.length > 2 && targetId.startsWith('BV')) {
      return targetId;
    }
    return '';
  }

  /**
   * 私信会话列表（session_svr/get_sessions，需登录；单页 20 条不分页）
   */
  private loadDm(): void {
    ApiManager.getInstance().requestSessionList()
      .then((resp: ApiResponse<SessionListResponse>) => {
        this.mDmLoaded = true;
        if (resp.code == -1 || resp.result == null) {
          this.mDmError = '网络异常，请检查网络后重试';
          return;
        }
        if (resp.result.code != 0) {
          this.mDmError = '加载失败（' + resp.result.code + ' ' + (resp.result.message ?? '') + '）';
          return;
        }
        if (resp.result.data == null) {
          return;
        }
        this.mDmError = '';
        this.mDmSessions = resp.result.data.session_list ?? [];
      }).catch(() => {
        this.mDmLoaded = true;
      });
  }

  /** 私信会话展示名：account_info.name → group_name → '用户 '+talker_id */
  private dmDisplayName(session: SessionInfo): string {
    if (session.account_info != null && (session.account_info.name ?? '') !== '') {
      return session.account_info.name ?? '';
    }
    if ((session.group_name ?? '') !== '') {
      return session.group_name ?? '';
    }
    return '用户 ' + (session.talker_id ?? 0);
  }

  /** 私信会话头像：account_info.pic_url → group_cover */
  private dmDisplayAvatar(session: SessionInfo): string {
    if (session.account_info != null && (session.account_info.pic_url ?? '') !== '') {
      return session.account_info.pic_url ?? '';
    }
    return session.group_cover ?? '';
  }

  /**
   * 私信会话时间：get_sessions 返回的 session_ts 时间单位为微秒级
   * （参考实现 BiliPai 同样按 >1e10 即 /1e6 归一到秒），timeStampToAgoDate
   * 入参为秒，这里对秒/毫秒/微秒三档做防御性归一化（秒级值原样保留）
   */
  private dmSessionTime(session: SessionInfo): string {
    let ts: number = session.session_ts ?? 0;
    if (ts > 100000000000000) {
      ts = ts / 1000000;
    } else if (ts > 100000000000) {
      ts = ts / 1000;
    }
    return StringUtil.timeStampToAgoDate(ts);
  }

  private loadMoreCurrent(): void {
    if (this.mCurrentTab == TAB_REPLY && !this.mReplyEnd) {
      this.loadReply(false);
    } else if (this.mCurrentTab == TAB_AT && !this.mAtEnd) {
      this.loadAt(false);
    } else if (this.mCurrentTab == TAB_LIKE && !this.mLikeEnd) {
      this.loadLike(false);
    }
  }

  /**
   * 条目点击：可解析出 bvid 则跳视频页
   */
  private onEntryClick(entry: MessageEntry): void {
    if (entry.bvid.length == 0) {
      return;
    }
    let video: BaseVideo = EmptyBaseVideo(entry.bvid);
    router.pushUrl({ url: 'pages/Video', params: { vInfo: video } });
  }

  // ---------- 布局 ----------

  @Builder
  tabBarText(title: string, index: number) {
    Text(title)
      .fontSize(15)
      .fontWeight(this.mCurrentTab === index ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.mCurrentTab === index ? theme.brandPrimary : theme.textSecondary)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .border({ width: { bottom: this.mCurrentTab === index ? 2 : 0 }, color: theme.brandPrimary })
      .onClick(() => {
        this.switchTab(index);
      })
  }

  @Builder
  messageList(source: MessageFeedDataSource) {
    if (source.totalCount() == 0) {
      Column() {
        if (this.isCurrentLoaded()) {
          if (this.currentError().length > 0) {
            Text(this.currentError())
              .fontSize(14)
              .fontColor(theme.textSecondary)
              .textAlign(TextAlign.Center)
              .padding({ left: 32, right: 32 })
            Button('重试')
              .margin({ top: 16 })
              .fontSize(14)
              .height(36)
              .padding({ left: 24, right: 24 })
              .onClick(() => {
                this.retryCurrent();
              })
          } else {
            Text('暂无消息')
              .fontSize(14)
              .fontColor(theme.textSecondary)
          }
        } else {
          LoadingProgress().width(36).height(36)
        }
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      List() {
        LazyForEach(source, (entry: MessageEntry) => {
          ListItem() {
            Row() {
              Image(entry.avatar.length > 0 ? entry.avatar : $r('app.media.ic_comment_avatar_default'))
                .width(40)
                .height(40)
                .borderRadius(20)
                .objectFit(ImageFit.Cover)
              Column() {
                Row() {
                  Text(entry.title)
                    .fontSize(14)
                    .fontColor(theme.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (entry.time > 0) {
                    Text(StringUtil.timeStampToAgoDate(entry.time))
                      .fontSize(11)
                      .fontColor(theme.textFaint)
                      .margin({ left: 8 })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (entry.summary.length > 0) {
                  Text(entry.summary)
                    .fontSize(13)
                    .fontColor(theme.textSecondary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 3 })
                }
                if (entry.sourceTitle.length > 0) {
                  Text(entry.sourceTitle)
                    .fontSize(12)
                    .fontColor(theme.textFaint)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 3 })
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .margin({ left: 10 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => {
              this.onEntryClick(entry);
            })
          }
        }, (entry: MessageEntry) => entry.key)
      }
      .width('100%')
      .height('100%')
      .divider({ strokeWidth: 0.5, color: theme.divider, startMargin: 66, endMargin: 16 })
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
      .onReachEnd(() => {
        this.loadMoreCurrent();
      })
    }
  }

  /**
   * 私信会话列表（TAB_DM）：三态 Loading/Error/Content，点击进 Chat 会话页
   */
  @Builder
  dmList() {
    if (this.mDmSessions.length == 0) {
      Column() {
        if (this.mDmLoaded) {
          if (this.mDmError.length > 0) {
            Text(this.mDmError)
              .fontSize(14)
              .fontColor(theme.textSecondary)
              .textAlign(TextAlign.Center)
              .padding({ left: 32, right: 32 })
            Button('重试')
              .margin({ top: 16 })
              .fontSize(14)
              .height(36)
              .padding({ left: 24, right: 24 })
              .onClick(() => {
                this.retryCurrent();
              })
          } else {
            Text('暂无私信')
              .fontSize(14)
              .fontColor(theme.textSecondary)
          }
        } else {
          LoadingProgress().width(36).height(36)
        }
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      List() {
        ForEach(this.mDmSessions, (session: SessionInfo) => {
          ListItem() {
            this.dmRow(session)
          }
        }, (session: SessionInfo) => (session.talker_id ?? 0).toString() + '_'
          + (session.session_ts ?? 0).toString())
      }
      .width('100%')
      .height('100%')
      .divider({ strokeWidth: 0.5, color: theme.divider, startMargin: 66, endMargin: 16 })
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
    }
  }

  /**
   * 私信会话行：头像 + 名称/最后一条消息摘要 + 未读红点；点击进会话页
   */
  @Builder
  private dmRow(session: SessionInfo) {
    Row() {
      Image(this.dmDisplayAvatar(session).length > 0 ? this.dmDisplayAvatar(session)
        : $r('app.media.ic_comment_avatar_default'))
        .width(40)
        .height(40)
        .borderRadius(20)
        .objectFit(ImageFit.Cover)
      Column() {
        Row() {
          Text(this.dmDisplayName(session))
            .fontSize(14)
            .fontColor(theme.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if ((session.session_ts ?? 0) > 0) {
            Text(this.dmSessionTime(session))
              .fontSize(11)
              .fontColor(theme.textFaint)
              .margin({ left: 8 })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (session.last_msg != null) {
          Text(extractChatText(session.last_msg))
            .fontSize(13)
            .fontColor(theme.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 10 })

      if ((session.unread_count ?? 0) > 0) {
        Text((session.unread_count ?? 0).toString())
          .fontSize(10)
          .fontColor(theme.onBrand)
          .backgroundColor(theme.brandPrimary)
          .borderRadius(9)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .margin({ left: 8 })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .onClick(() => {
      NavHelper.goChat(session.talker_id ?? 0, this.dmDisplayName(session));
    })
  }

  private isCurrentLoaded(): boolean {
    if (this.mCurrentTab == TAB_REPLY) {
      return this.mReplyLoaded;
    }
    if (this.mCurrentTab == TAB_AT) {
      return this.mAtLoaded;
    }
    if (this.mCurrentTab == TAB_LIKE) {
      return this.mLikeLoaded;
    }
    if (this.mCurrentTab == TAB_DM) {
      return this.mDmLoaded;
    }
    return this.mSysLoaded;
  }

  /**
   * 当前 Tab 错误文案（首屏失败时非空，驱动错误态 UI）
   */
  private currentError(): string {
    if (this.mCurrentTab == TAB_REPLY) {
      return this.mReplyError;
    }
    if (this.mCurrentTab == TAB_AT) {
      return this.mAtError;
    }
    if (this.mCurrentTab == TAB_LIKE) {
      return this.mLikeError;
    }
    if (this.mCurrentTab == TAB_DM) {
      return this.mDmError;
    }
    return this.mSysError;
  }

  /**
   * 错误态重试：清空错误后重新拉取当前 Tab 首屏
   */
  private retryCurrent(): void {
    if (this.mCurrentTab == TAB_REPLY) {
      this.mReplyError = '';
      this.loadReply(true);
    } else if (this.mCurrentTab == TAB_AT) {
      this.mAtError = '';
      this.loadAt(true);
    } else if (this.mCurrentTab == TAB_LIKE) {
      this.mLikeError = '';
      this.loadLike(true);
    } else if (this.mCurrentTab == TAB_DM) {
      this.mDmError = '';
      this.loadDm();
    } else {
      this.mSysError = '';
      this.loadSys(true);
    }
  }

  build() {
    Column() {
      if (!this.mLoggedIn) {
        Column() {
          Image($r('app.media.ic_comment_avatar_default'))
            .width(64)
            .height(64)
            .borderRadius(32)
          Text('登录后查看消息')
            .fontSize(15)
            .fontColor(theme.textPrimary)
            .margin({ top: 16 })
          Button('去登录')
            .margin({ top: 16 })
            .onClick(() => {
              NavHelper.goLogin();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Row() {
          this.tabBarText('回复', TAB_REPLY)
          this.tabBarText('@我', TAB_AT)
          this.tabBarText('收到的赞', TAB_LIKE)
          this.tabBarText('系统通知', TAB_SYS)
          this.tabBarText('私信', TAB_DM)
        }
        .width('100%')
        .padding({ left: 8 })
        .border({ width: { bottom: 0.5 }, color: theme.border })

        if (this.mCurrentTab == TAB_REPLY) {
          this.messageList(this.mReplySource)
        } else if (this.mCurrentTab == TAB_AT) {
          this.messageList(this.mAtSource)
        } else if (this.mCurrentTab == TAB_LIKE) {
          this.messageList(this.mLikeSource)
        } else if (this.mCurrentTab == TAB_DM) {
          this.dmList()
        } else {
          this.messageList(this.mSysSource)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(theme.surface)
    .padding({ top: this.statusBarPad, bottom: this.navBarPad })
  }
}
