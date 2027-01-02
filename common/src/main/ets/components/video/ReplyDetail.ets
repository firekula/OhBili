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

import { PullToRefresh, PullToRefreshOpt } from '../widget/PullToRefresh';
import { pasteboard } from '@kit.BasicServicesKit';
import { BaseVideo } from './../../model/response/Response';
import { DataSourceManager } from './../../model/DataSourceManager';
import { ReplyItemView } from './ReplyItem';
import { ReplyItem } from './../../model/response/ReplyResponse';
import { ApiManager } from './../../network/ApiManager';
import { BLog } from './../../utils/BLog';
import { theme } from '../../theme/ThemeManager';
import { ReplyPage } from './../../model/response/ReplyDetailResponse';

/** 下拉刷新进入阈值（vp）：手势净下移超过该值才允许库进入下拉刷新，过滤按压抖动 */
const REPLY_DETAIL_PULL_ENTER_THRESHOLD: number = 10;

@Component
export struct ReplyDetailView {
  private vInfo: BaseVideo;
  @StorageLink('replyItem') replyItem: ReplyItem = null;
  scroller: Scroller = new Scroller();
  @State data: any[] = [];
  private refreshOpt = new PullToRefreshOpt();
  @State isEnd: boolean = false;
  @State pn: number = 1;
  @State isLoading: boolean = false;
  /** 加载更多进行中：防止 PullToRefresh 连续触发导致同一页重复追加 */
  private loadingMore: boolean = false;
  /** 下拉刷新进行中：刷新会重置数据源，期间禁止加载更多避免并发追加 */
  private refreshing: boolean = false;
  /** 回复输入内容 */
  @State inputText: string = '';
  /** 回复目标（默认回复根评论） */
  @State replyTarget: ReplyItem = null;
  /** 回复发送中 */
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

  aboutToAppear() {
    this.isLoading = true;
    DataSourceManager.getReplyDetailSource().setData([this.replyItem])
    ApiManager.getInstance()
      .requestReplyDetail(this.vInfo.bvid, this.replyItem.rpid, this.pn, 1)
      .then((cursor: ReplyPage) => {
        // 判空：接口失败时 cursor 为 null，必须结束 loading（否则永远"数据加载中"）
        let isEnd: boolean = cursor == null ? true : cursor.num * cursor.size >= cursor.count;
        if (cursor != null) {
          this.pn = cursor.num;
        }
        this.refreshOpt.enableLoadMore = !isEnd;
        this.isEnd = isEnd;
        this.isLoading = false;
      })
      .catch((err: Error) => {
        BLog.e("ReplyDetail aboutToAppear err: " + err);
        this.isLoading = false;
      });
  }

  build() {
    Column() {
      Row() {
        Text("评论详情").fontSize(16).fontColor(theme.textPrimary)
          .fontWeight(FontWeight.Medium)
          .padding({ left: 16, right: 16 })
        Blank()
        Image($r('app.media.ic_close'))
          .width(48).height(48)
          .padding(12)
          .onClick(() => {
            this.replyItem = null;
          })
      }.width('100%').border({ width: { bottom: 0.5 }, color: theme.border })

      if (this.isLoading) {
        Text('数据加载中···')
          .width('100%').layoutWeight(1)
          .fontSize(14).textAlign(TextAlign.Center)
      } else {
        Column() {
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
            // 可选项，下拉刷新回调
            onRefresh: () => {
              return new Promise<string>((resolve) => {
                if (this.replyItem == null || this.refreshing) {
                  resolve('');
                  return;
                }
                this.refreshing = true;
                this.pn = 1;
                DataSourceManager.getReplyDetailSource().setData([this.replyItem]);
                ApiManager.getInstance()
                  .requestReplyDetail(this.vInfo.bvid, this.replyItem.rpid, this.pn, 1)
                  .then((cursor: ReplyPage) => {
                    if (cursor != null) {
                      let isEnd = cursor.num * cursor.size >= cursor.count;
                      this.refreshOpt.enableLoadMore = !isEnd;
                      this.isEnd = isEnd;
                    }
                    this.refreshing = false;
                    resolve('');
                  })
                  .catch((err: Error) => {
                    BLog.e("ReplyDetail onRefresh err: " + err);
                    this.refreshing = false;
                    resolve('');
                  });
              });
            },
            // 可选项，上拉加载更多回调
            onLoadMore: () => {
              return new Promise<string>((resolve) => {
                if (this.isEnd || this.replyItem == null || this.isLoading
                  || this.refreshing || this.loadingMore) {
                  resolve('');
                  return;
                }
                this.loadingMore = true;
                // 不预递增页码：失败时页码不前进
                ApiManager.getInstance()
                  .requestReplyDetail(this.vInfo.bvid, this.replyItem.rpid, this.pn + 1, 1)
                  .then((cursor: ReplyPage) => {
                    if (cursor != null) {
                      this.pn = cursor.num;
                      let isEnd = cursor.num * cursor.size >= cursor.count;
                      this.refreshOpt.enableLoadMore = !isEnd;
                      this.isEnd = isEnd;
                    }
                    this.loadingMore = false;
                    resolve('');
                  })
                  .catch((err: Error) => {
                    BLog.e("ReplyDetail onLoadMore err: " + err);
                    this.loadingMore = false;
                    resolve('');
                  });
              });
            },
            customLoad: null,
            customRefresh: null,
          }).layoutWeight(1)

          // 底部回复输入栏（楼中楼回复）
          Row() {
            // 回复目标 chip：点击取消选中目标，回到回复根评论
            if (this.replyTarget != null && this.replyItem != null
              && this.replyTarget.rpid !== this.replyItem.rpid) {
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
              // 关闭面板瞬间 replyItem 被置 null 而组件仍会 rerender 一次，
              // placeholder 计算必须判空，否则 "Cannot read property member of null" 闪退
              placeholder: this.getReplyPlaceholder()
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
        }.layoutWeight(1)
      }
    }.width('100%').height('100%')
    .onTouch((event: TouchEvent) => {
      // 动态维护库的刷新开关：先上滑再折返下拉时，回顶前的折返段不得计入刷新拉动
      if (event.type === TouchType.Down) {
        this.gestureStartY = event.touches[0].y;
        this.refreshOpt.enableRefresh = false;
      } else if (event.type === TouchType.Move) {
        this.refreshOpt.enableRefresh = this.isListAtTop()
          && (event.touches[0].y - this.gestureStartY) > REPLY_DETAIL_PULL_ENTER_THRESHOLD;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.refreshOpt.enableRefresh = true;
      }
    })
  }

  /** 是否可发送：有内容、非发送中 */
  private canSend(): boolean {
    return !this.isSending && this.inputText.trim().length > 0;
  }

  /**
   * 底部输入框占位文案（关闭中 replyItem 可能为 null，必须判空）
   */
  private getReplyPlaceholder(): string {
    if (this.replyItem == null) {
      return '';
    }
    if (this.replyTarget != null && this.replyTarget.rpid !== this.replyItem.rpid) {
      return '回复 @' + this.replyTarget.member.uname + ':';
    }
    return '回复 ' + this.replyItem.member.uname + ':';
  }

  private onSendClick(): void {
    if (!this.canSend() || this.replyItem == null) {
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
      let target: ReplyItem = this.replyTarget != null ? this.replyTarget : this.replyItem;
      let root: number = this.replyItem.rpid;
      let parent: number = target.rpid;
      ApiManager.getInstance()
        .requestReplyAdd(aid, root, parent, message)
        .then((ok: boolean) => {
          this.isSending = false;
          if (ok) {
            this.inputText = '';
            this.replyTarget = null;
            this.showToast('回复成功');
            // 刷新楼中楼列表并更新根评论回复数（面板可能已被关闭，整块判空）
            if (this.replyItem != null) {
              this.replyItem.rcount = (this.replyItem.rcount ?? 0) + 1;
              this.pn = 1;
              DataSourceManager.getReplyDetailSource().setData([this.replyItem]);
              ApiManager.getInstance()
                .requestReplyDetail(this.vInfo.bvid, this.replyItem.rpid, this.pn, 1)
                .then((cursor: ReplyPage) => {
                  if (cursor != null) {
                    let isEnd = cursor.num * cursor.size >= cursor.count;
                    this.refreshOpt.enableLoadMore = !isEnd;
                    this.isEnd = isEnd;
                  }
                })
                .catch(() => {
                });
            }
          } else {
            this.showToast('回复失败，请重试');
          }
        })
        .catch((err: Error) => {
          BLog.e("ReplyDetail onSendClick err: " + err);
          this.isSending = false;
          this.showToast('回复失败，请重试');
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
      DataSourceManager.getReplyDetailSource().notifyDataReload();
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
    DataSourceManager.getReplyDetailSource().notifyDataReload();
  }

  /** 分享评论：复制内容到剪贴板 */
  private onShareReply(item: ReplyItem): void {
    let systemPasteboard = pasteboard.getSystemPasteboard();
    let pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.content.message);
    systemPasteboard.setData(pasteData);
    this.showToast('评论已复制');
  }

  /** 删除自己的评论（根评论删除后整个楼中楼关闭；子回复从列表移除并扣减计数） */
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
    if (this.replyItem == null) {
      return;
    }
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      ApiManager.getInstance()
        .requestReplyDel(aid, item.rpid)
        .then((ok: boolean) => {
          if (!ok) {
            this.showToast('删除失败，请重试');
            return;
          }
          this.showToast('已删除');
          if (item.rpid === this.replyItem.rpid) {
            // 删除的是根评论：同步移除主列表中的该评论，整个楼中楼关闭
            DataSourceManager.getReplySource(this.vInfo.bvid).removeData(item);
            this.replyItem = null;
          } else {
            // 删除的是子回复：从楼中楼列表移除并扣减根评论回复数
            DataSourceManager.getReplyDetailSource().removeData(item);
            if (this.replyTarget === item) {
              this.replyTarget = null;
            }
            if (this.replyItem != null) {
              this.replyItem.rcount = Math.max(0, (this.replyItem.rcount ?? 0) - 1);
            }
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
  private getListView(_, onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {
    List({ scroller: this.scroller }) {
      LazyForEach(DataSourceManager.getReplyDetailSource(), (item: ReplyItem, index: number) => {
        ListItem() {
          if (index == 0) {
            Column() {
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
              }).padding({ left: 16, right: 16 })
              Flex().width('100%').height(16).backgroundColor(theme.pageBg)
              Row() {
                Text("相关回复共" + item.rcount + "条")
                  .fontSize(14).fontColor(theme.textSecondary)
                Blank()
              }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
            }
          } else {
            Column() {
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
              }).padding({ left: 16, right: 16 })
              Flex().width('100%').height(0.5)
                .backgroundColor(theme.divider)
              if (index == DataSourceManager.getReplyDetailSource().totalCount() - 1 && this.isEnd) {
                Row() {
                  Text("已经到尽头了")
                    .fontSize(14).fontColor(theme.textSecondary)
                    .width('100%').textAlign(TextAlign.Center)
                }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
              }
            }
          }
        }
      // 键值含 action/like：点赞/点踩乐观更新后键值变化触发该项重建（键值不变则 LazyForEach 不刷新）
      }, item => item.rpid + "-" + item.action + "-" + item.like)
    }
    .width('100%')
    .height('100%')
    .divider({ strokeWidth: 1, color: theme.divider })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    .onScrollIndex((start, end) => {
      // 首个可见项为 0 不代表已回顶（首项部分可见时 offset 仍 >0），须同时回顶才放行
      onListStatus(start == 0 && this.isListAtTop(),
        end == DataSourceManager.getReplyDetailSource().totalCount() - 1)
    })
  }
}
