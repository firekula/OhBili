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

import { PullToRefresh, PullToRefreshOpt } from '../widget/PullToRefresh'
import { pasteboard } from '@kit.BasicServicesKit';
import { ApiManager } from './../../network/ApiManager';
import { BLog } from './../../utils/BLog';
import { ReplyCursor, ReplyItem } from './../../model/response/ReplyResponse';
import { BaseVideo } from './../../model/response/Response';
import { ReplyItemView } from './ReplyItem';
import { DataSourceManager } from './../../model/DataSourceManager';
import { theme } from '../../theme/ThemeManager';

/** 评论列表骨架行 id（固定数量，静态灰块占位） */
const REPLY_SKELETON_IDS: number[] = [0, 1, 2, 3];

/** 下拉刷新进入阈值（vp）：手势净下移超过该值才允许库进入下拉刷新，过滤按压抖动 */
const REPLY_PULL_ENTER_THRESHOLD: number = 10;

@Component
export struct VideoReply {
  private scroller: Scroller = new Scroller();
  /** @Link 绑定父页当前视频：页内切歌换 vInfo 后刷新/加载/发评论/点赞自动跟随新视频；
   *  @Watch 在 vInfo 被整体替换时触发（@Link 同步驱动，与渲染依赖无关） */
  @Link @Watch('onVideoChanged') vInfo: BaseVideo;
  @Link mReplyFailed: boolean;
  @Link mReplyLoaded: boolean;
  /** 视频是否完全展开：false 时本次下拉手势只用于展开视频，不触发刷新 */
  @Prop headerExpanded: boolean = true;
  /** 评论列表代际：切歌换 vInfo 时 +1，翻转 build 的 if/else 分支强制销毁重建列表块 */
  @State listEpoch: number = 0;
  private type: number = 1;
  private sort: number = 0;
  @State data: any[] = [];
  @State next: number = 0;
  @StorageLink('replyCount') replyCount: number = 0;
  @StorageLink('replyItem') replyItem: ReplyItem | null = null;
  private refreshOpt = new PullToRefreshOpt();
  @State isEnd: boolean = false;
  /** 评论输入内容 */
  @State inputText: string = '';
  /** 回复目标评论（null=发表顶级评论） */
  @State replyTarget: ReplyItem | null = null;
  /** 评论发送中 */
  @State isSending: boolean = false;
  /** 本次手势起点 Y（Touch Down 记录）：净下移量用于刷新入口判定 */
  private gestureStartY: number = 0;

  private isListAtTop(): boolean {
    try {
      let offset = this.scroller.currentOffset();
      return offset == null || Math.round(offset.yOffset) <= 0;
    } catch (err) {
      return false;
    }
  }

  /**
   * 动态维护库的刷新开关（每次 Move 重新求值）。
   * 库仅在 FREE 态按"列表 offset==0 && 下拉增量>0 && enableRefresh"进入下拉刷新，
   * 进入 IS_PULL_DOWN 后不再校验位置；因此必须保证"外层页面(视频头)与评论列表
   * 都已回顶、且手势净下移超过阈值"时开关才为 true。先上滑再折返下拉时，
   * 折返段先由外层 Scroll/列表自身消费滚动，回顶前开关保持 false，
   * 只有回顶后的继续下拉才会计入刷新，避免未回顶就出现刷新拉动。
   */
  private updateRefreshGate(currentY: number): void {
    this.refreshOpt.enableRefresh = this.headerExpanded && this.isListAtTop()
      && (currentY - this.gestureStartY) > REPLY_PULL_ENTER_THRESHOLD;
  }

  aboutToAppear() {
    this.refreshOpt.enableRefresh = this.headerExpanded;
  }

  build() {
    Column() {
      // 列表代际条件渲染：切歌时 onVideoChanged 翻转 listEpoch，if/else 分支切换将
      // 整块销毁/重建 PullToRefresh 子树（条件渲染销毁/创建语义有保证），重建时
      // customList builder 重新执行，LazyForEach 重新求值
      // getReplySource(AppStorage.Get('bvid')) 换绑当前视频评论源。
      // 不能仅靠 @Link 替换触发：vInfo 在本组件渲染树零引用、AppStorage.Get 非响应式，
      // 且 PullToRefresh 与 LazyForEach 经 customList 在其 build 内一次性创建，
      // 父组件重渲染不会重新执行 customList。
      Stack({ alignContent: Alignment.Center }) {
        if (this.listEpoch % 2 === 0) {
          this.replyListBlock()
        } else {
          this.replyListBlock()
        }
        if (this.isReplyEmptyVisible()) {
          Column({ space: 10 }) {
            Text(this.mReplyFailed ? '评论加载失败' : '暂无评论')
              .fontSize(15)
              .fontColor(theme.textTertiary)
            if (this.mReplyFailed) {
              Button('重试')
                .fontSize(14)
                .width(160)
                .onClick(() => {
                  this.refreshReplies();
                })
            }
          }
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width('100%')
      .layoutWeight(1)
      // 底部评论输入栏（发评论/回复评论）
      Row() {
        // 回复目标 chip：点击取消回复态，回到发表顶级评论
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
    .width('100%')
    .height('100%')
    .background(theme.surface)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.gestureStartY = event.touches[0].y;
        // 先关开关，Move 中按"外层+列表回顶且净下移超阈值"再放开：
        // 一次手势内先上滑后折返下拉时，回顶前的折返段不得计入刷新拉动
        this.refreshOpt.enableRefresh = false;
      } else if (event.type === TouchType.Move) {
        this.updateRefreshGate(event.touches[0].y);
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.refreshOpt.enableRefresh = true;
      }
    })
  }

  /**
   * 页内切歌：父页整体替换 vInfo 时经 @Link @Watch 触发（非渲染依赖驱动）。
   * 翻转 listEpoch 使 build 的 if/else 分支切换，整块销毁重建 PullToRefresh 子树
   * （含 LazyForEach），列表重建时重新求值 getReplySource(AppStorage.Get('bvid'))
   * 换绑当前视频评论源；父页切歌流程先更新 'bvid' 键并经 loadVideoData 重建新源，
   * 本回调的重建渲染在切歌同步代码完成后的下一帧执行，届时源已就绪。
   * 同时重置分页/加载/回复目标，避免跨视频残留。
   */
  private onVideoChanged(): void {
    this.next = 0;
    this.isEnd = false;
    this.replyTarget = null;
    this.refreshOpt.enableLoadMore = true;
    this.listEpoch += 1;
  }

  private isReplyEmptyVisible(): boolean {
    return this.mReplyLoaded &&
      DataSourceManager.getReplySource(this.vInfo.bvid).totalCount() == 0;
  }

  /** 评论列表块（PullToRefresh）：listEpoch 条件渲染分支翻转时整体销毁重建以换绑评论源 */
  @Builder
  private replyListBlock() {
    PullToRefresh({
      // 必传项，列表组件所绑定的数据
      data: $data,
      // 必传项，需绑定传入主体布局内的列表或宫格组件
      scroller: this.scroller,
      refreshOpt: this.refreshOpt,
      // 必传项，自定义主体布局，内部有列表或宫格组件
      // 注意：@Builder 按引用传给子组件 @BuilderParam 后，构建器内 this 指向子组件，
      // 直接引用会导致 this.onReplyAction 等实例方法 undefined 崩溃，
      // 必须用箭头函数包裹转发，使构建器内 this 保持为本组件
      customList: (onItemClick: (item: any, index: number) => void,
                   onListStatus: (isListStart: boolean, isListEnd: boolean) => void): void => {
        this.getListView(onItemClick, onListStatus);
      },
      onItemClick: (item: any, index: number) => {
        BLog.i('IjkPlayer onItemClick index: ' + index);
        this.replyItem = item;
      },
      // 可选项，下拉刷新回调
      onRefresh: () => {
        return new Promise<string>((resolve) => {
          this.next = 0;
          ApiManager.getInstance()
            .requestReply(this.vInfo.bvid, 0, this.type, this.sort)
            .then((cursor: ReplyCursor) => {
              // 判空：接口失败/风控时 cursor 为 null，直接结束刷新（否则 loading 永不消失）；
              // 精选评论等模式无 all_count，缺失时保留原计数
              if (cursor != null) {
                if (cursor.all_count != undefined) {
                  this.replyCount = cursor.all_count;
                }
                this.next = cursor.next;
                this.refreshOpt.enableLoadMore = !cursor.is_end;
                this.isEnd = cursor.is_end;
              }
              this.mReplyFailed = cursor == null;
              this.mReplyLoaded = true;
              resolve('');
            })
            .catch((err: Error) => {
              BLog.e("VideoReply onRefresh err: " + err);
              this.mReplyFailed = true;
              this.mReplyLoaded = true;
              resolve('');
            });
        });
      },
      // 可选项，上拉加载更多回调
      onLoadMore: () => {
        return new Promise<string>((resolve) => {
          if (this.isEnd) {
            resolve('');
            return;
          }
          // 不预递增页码：失败时游标不前进，重试仍拉本页
          ApiManager.getInstance()
            .requestReply(this.vInfo.bvid, this.next, this.type, this.sort)
            .then((cursor: ReplyCursor) => {
              BLog.i("requestReply: next=" + this.next + ", cursor=" + JSON.stringify(cursor));
              if (cursor != null) {
                if (cursor.all_count != undefined) {
                  this.replyCount = cursor.all_count;
                }
                this.next = cursor.next;
                this.refreshOpt.enableLoadMore = !cursor.is_end;
                this.isEnd = cursor.is_end;
              }
              this.mReplyFailed = cursor == null;
              this.mReplyLoaded = true;
              resolve('');
            })
            .catch((err: Error) => {
              BLog.e("VideoReply onLoadMore err: " + err);
              this.mReplyFailed = true;
              this.mReplyLoaded = true;
              resolve('');
            });
        });
      },
      customLoad: null,
      customRefresh: null,
    })
    .layoutWeight(1)
  }

  /** 评论骨架行：32 圆头像灰块 + 右三条灰条，对齐 ReplyItemView 行高 */
  @Builder
  private replySkeletonRow() {
    Row() {
      Column()
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(theme.surfaceSoft)
      Column({ space: 8 }) {
        Column()
          .width('30%')
          .height(12)
          .borderRadius(4)
          .backgroundColor(theme.divider)
        Column()
          .width('90%')
          .height(12)
          .borderRadius(4)
          .backgroundColor(theme.surfaceSoft)
        Column()
          .width('55%')
          .height(12)
          .borderRadius(4)
          .backgroundColor(theme.surfaceSoft)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 10 })
    }
    .width('100%')
    .padding({ top: 14, bottom: 14 })
    .alignItems(VerticalAlign.Top)
  }

  /** 是否可发送：有内容、非发送中 */
  private canSend(): boolean {
    return !this.isSending && this.inputText.trim().length > 0;
  }

  private onSendClick(): void {
    if (!this.canSend()) {
      return;
    }
    let message: string = this.inputText.trim();
    this.isSending = true;
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.isSending = false;
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      let root: number = this.replyTarget != null ? this.replyTarget.rpid : 0;
      let parent: number = root;
      ApiManager.getInstance()
        .requestReplyAdd(aid, root, parent, message)
        .then((ok: boolean) => {
          this.isSending = false;
          if (ok) {
            this.inputText = '';
            this.replyTarget = null;
            this.showToast('评论成功');
            this.refreshReplies();
          } else {
            this.showToast('评论失败，请重试');
          }
        })
        .catch((err: Error) => {
          BLog.e("VideoReply onSendClick err: " + err);
          this.isSending = false;
          this.showToast('评论失败，请重试');
        });
    }).catch(() => {
      this.isSending = false;
      this.showToast('视频信息获取失败，请重试');
    });
  }

  /**
   * 解析视频 aid：BaseVideo.aid 缺失时（如首页推荐入口）经 view 接口兜底获取并缓存回 vInfo
   */
  private async resolveAid(): Promise<number> {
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

  /** 重新拉取第一页评论（发送成功后刷新列表） */
  private refreshReplies(): void {
    ApiManager.getInstance()
      .requestReply(this.vInfo.bvid, 0, this.type, this.sort)
      .then((cursor: ReplyCursor) => {
        if (cursor != null) {
          if (cursor.all_count != undefined) {
            this.replyCount = cursor.all_count;
          }
          this.next = cursor.next;
          this.refreshOpt.enableLoadMore = !cursor.is_end;
          this.isEnd = cursor.is_end;
        }
        this.mReplyFailed = cursor == null;
        this.mReplyLoaded = true;
      })
      .catch(() => {
        this.mReplyFailed = true;
        this.mReplyLoaded = true;
      });
  }

  /** 评论点赞/点踩（乐观更新，失败回滚） */
  private onReplyAction(item: ReplyItem, action: number): void {
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      let prevAction: number = item.action ?? 0;
      let prevLike: number = item.like;
      // 乐观更新本地状态（点赞数只在"是否点赞"状态翻转时增减：点赞+1，取消点赞/转点踩-1）
      if (action === 1 && prevAction !== 1) {
        item.like = prevLike + 1;
      } else if (action !== 1 && prevAction === 1) {
        item.like = prevLike - 1;
      }
      // 请求动作 0=取消赞 1=赞 2=踩 3=取消踩 → 模型值 0=无 1=赞 2=踩（取消后归 0）
      item.action = (action === 1 || action === 2) ? action : 0;
      DataSourceManager.getReplySource(this.vInfo.bvid).notifyDataReload();
      ApiManager.getInstance()
        .requestReplyAction(aid, item.rpid, action)
        .then((ok: boolean) => {
          if (!ok) {
            this.rollbackReplyAction(item, prevAction, prevLike);
            this.showToast('操作失败，请重试');
          }
        })
        .catch(() => {
          this.rollbackReplyAction(item, prevAction, prevLike);
          this.showToast('操作失败，请重试');
        });
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  private rollbackReplyAction(item: ReplyItem, prevAction: number, prevLike: number): void {
    item.action = prevAction;
    item.like = prevLike;
    DataSourceManager.getReplySource(this.vInfo.bvid).notifyDataReload();
  }

  /** 分享评论：复制内容到剪贴板 */
  private onShareReply(item: ReplyItem): void {
    let systemPasteboard = pasteboard.getSystemPasteboard();
    let pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.content.message);
    systemPasteboard.setData(pasteData);
    this.showToast('评论已复制');
  }

  /** 删除自己的评论（AlertDialog 二次确认后调用 x/v2/reply/del） */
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
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      ApiManager.getInstance()
        .requestReplyDel(aid, item.rpid)
        .then((ok: boolean) => {
          if (ok) {
            DataSourceManager.getReplySource(this.vInfo.bvid).removeData(item);
            if (this.replyTarget === item) {
              this.replyTarget = null;
            }
            this.replyCount = Math.max(0, this.replyCount - 1);
            this.showToast('已删除');
          } else {
            this.showToast('删除失败，请重试');
          }
        })
        .catch(() => {
          this.showToast('删除失败，请重试');
        });
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  @Builder
  private getListView(onItemClick: (item: any, index: number) => void,
                      onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {
    List({ scroller: this.scroller }) {
      if (!this.mReplyLoaded) {
        ForEach(REPLY_SKELETON_IDS, (id: number) => {
          ListItem() {
            this.replySkeletonRow()
          }
        }, (id: number) => 'replySk_' + id)
      }
      LazyForEach(DataSourceManager.getReplySource(AppStorage.Get('bvid')), (item: ReplyItem, index: number) => {
        ListItem() {
          ReplyItemView({
            item: item, isShowReply: true, onItemClick: () => {
              onItemClick(item, index);
            },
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
      // 键值含 action/like：点赞/点踩乐观更新后键值变化触发该项重建（键值不变则 LazyForEach 不刷新）
      }, item => item.rpid + '-' + item.action + '-' + item.like)
    }
    .width('100%')
    .height('100%')
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .padding({ left: 16, right: 16 })
    .divider({ strokeWidth: 1, color: theme.divider })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    .onScrollIndex((start, end) => {
      // 库用 isListStart 做刷新入口短路：首个可见项为 0 不代表已回顶
      // （首项部分可见时 offset 仍 >0），必须同时回顶才放行，避免提前进入刷新
      onListStatus(start == 0 && this.isListAtTop(),
        end == DataSourceManager.getReplySource(AppStorage.Get('bvid')).totalCount() - 1)
    })
  }
}
