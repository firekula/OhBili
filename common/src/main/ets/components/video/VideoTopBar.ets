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

import { pasteboard } from '@kit.BasicServicesKit';
import { BaseVideo } from './../../model/response/Response';
import { StringUtil } from './../../utils/StringUtil';
import { ApiManager } from './../../network/ApiManager';
import { NavHelper } from './../../utils/NavHelper';
import { PlayUrlResponse } from './../../model/response/PlayUrlResponse';
import { VideoPartsResponse } from './../../model/response/VideoPartsResponse';
import { CacheTask } from './../../model/CacheTask';
import { DownloadManager } from './../../utils/DownloadManager';
import { CoinDialog } from './CoinDialog';
import { FavFolderDialog, QualitySelectDialog } from './VideoDialogs';
import { DataSourceManager } from './../../model/DataSourceManager';
import { WatchLaterItem, WatchLaterResult } from './../../model/response/WatchLaterResponse';
import { theme } from '../../theme/ThemeManager';
import { SpatialMaterial } from '../../spatial/SpatialMaterial';
import { ResUtils } from '../../utils/ResUtils';

/**
 * 视频页统一操作行（7 个图标按钮）：
 * 点赞（可切换）/ 不喜欢（反馈 toast）/ 投币（弹窗）/ 收藏（收藏夹弹窗）/ 分享（复制链接）
 * / 稍后再看 / 缓存（清晰度选择 + 大小预估 + 入队下载）。
 * 点赞/投币状态由页面级 isLiked/isCoined 注入（@Link 双向），
 * 未登录点击引导登录；aid/cid 缺失时经 archive/stat、分P列表接口兜底解析。
 */
@Component
export struct VideoTopBar {
  @Link vInfo: BaseVideo;
  @Link isLiked: boolean;
  @Link isCoined: boolean;
  @State isFav: boolean = false;
  /** 已在稍后再看（初始经 toview 列表校验，点击可增删切换） */
  @State isWatchLater: boolean = false;
  /** 不喜欢（B站无公开点踩接口，仅本地切换反馈） */
  @State isDisliked: boolean = false;
  private dialogController: CustomDialogController = null;

  aboutToAppear(): void {
    // 已登录：拉取稍后再看列表校验当前视频是否已在列表（同时刷新稍后再看页数据源）
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      return;
    }
    ApiManager.getInstance().requestWatchLater().then((result: WatchLaterResult) => {
      if (!result.success || this.vInfo == null) {
        return;
      }
      let items: WatchLaterItem[] = DataSourceManager.getWatchLaterSource().getAllData();
      for (let i = 0; i < items.length; i++) {
        if (items[i].bvid === this.vInfo.bvid) {
          this.isWatchLater = true;
          return;
        }
      }
    });
  }

  build() {
    Row() {
      // 点赞
      Column() {
        Image(this.isLiked ? $r('app.media.ic_topbar_liked_bold') : $r('app.media.ic_topbar_like_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(this.isLiked ? theme.brandPrimary : theme.textPrimary)))
        Text(StringUtil.generateCN(this.vInfo.stat.like))
          .fontSize(11)
          .maxLines(1)
          .fontColor(this.isLiked ? theme.brandPrimary : theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.onLikeClick();
      })

      // 不喜欢（B站无公开点踩接口，本地切换选中态 + 反馈）
      Column() {
        Image(this.isDisliked ? $r('app.media.ic_topbar_disliked_bold') : $r('app.media.ic_topbar_dislike_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(this.isDisliked ? theme.brandPrimary : theme.textPrimary)))
        Text($r('app.string.dislike'))
          .fontSize(11)
          .maxLines(1)
          .fontColor(this.isDisliked ? theme.brandPrimary : theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        if (this.isDisliked) {
          this.isDisliked = false;
          this.showToast('已取消不喜欢');
        } else {
          this.isDisliked = true;
          this.showToast('已收到反馈，将减少此类内容推荐');
        }
      })

      // 投币
      Column() {
        Image(this.isCoined ? $r('app.media.ic_topbar_coined_bold') : $r('app.media.ic_topbar_coin_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(this.isCoined ? theme.brandPrimary : theme.textPrimary)))
        Text(StringUtil.generateCN(this.vInfo.stat.coin == undefined ? 0 : this.vInfo.stat.coin))
          .fontSize(11)
          .maxLines(1)
          .fontColor(this.isCoined ? theme.brandPrimary : theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.onCoinClick();
      })

      // 收藏
      Column() {
        Image(this.isFav ? $r('app.media.ic_topbar_favorited_bold') : $r('app.media.ic_topbar_favorite_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(this.isFav ? theme.brandPrimary : theme.textPrimary)))
        Text(StringUtil.generateCN(this.vInfo.stat.favorite == undefined ? 0 : this.vInfo.stat.favorite))
          .fontSize(11)
          .maxLines(1)
          .fontColor(this.isFav ? theme.brandPrimary : theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.onFavClick();
      })

      // 分享（复制视频链接）
      Column() {
        Image($r('app.media.ic_topbar_share_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(theme.textPrimary)))
        Text(StringUtil.generateCN(this.vInfo.stat.share == undefined ? 0 : this.vInfo.stat.share))
          .fontSize(11)
          .maxLines(1)
          .fontColor(theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.onShareClick();
      })

      // 稍后再看
      Column() {
        Image($r('app.media.ic_topbar_watchlater_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(this.isWatchLater ? theme.brandPrimary : theme.textPrimary)))
        Text('稍后再看')
          .fontSize(11)
          .maxLines(1)
          .fontColor(this.isWatchLater ? theme.brandPrimary : theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.onWatchLaterClick();
      })

      // 缓存
      Column() {
        Image($r('app.media.ic_topbar_cache_bold'))
          .width(24)
          .height(24)
          .colorFilter(new ColorFilter(ResUtils.tintMatrix(theme.textPrimary)))
        Text('缓存')
          .fontSize(11)
          .maxLines(1)
          .fontColor(theme.textPrimary)
          .margin({ top: 8 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.onCacheClick();
      })
    }.width('100%').padding({ left: 12, right: 12, top: 16, bottom: 16 })
  }

  /**
   * 点赞点击：未登录引导登录；已赞再点取消（like=2），成功后同步计数与选中态
   */
  private onLikeClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      let like: number = this.isLiked ? 2 : 1;
      ApiManager.getInstance().likeVideo(aid, like).then((code: number) => {
        if (code == 0) {
          if (like == 1) {
            this.isLiked = true;
            this.vInfo.stat.like = this.vInfo.stat.like + 1;
          } else {
            this.isLiked = false;
            this.vInfo.stat.like = Math.max(0, this.vInfo.stat.like - 1);
          }
          return;
        }
        if (code == 65006 && like == 1) {
          // 65006：已点赞，视为成功
          this.isLiked = true;
          return;
        }
        if (code == -101) {
          this.showToast('登录已失效，请重新登录');
          NavHelper.goLogin();
          return;
        }
        this.showToast('操作失败，请重试');
      }).catch(() => {
        this.showToast('操作失败，请重试');
      });
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  /**
   * 投币点击：未登录引导登录；已投过提示；否则弹投币弹窗
   */
  private onCoinClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    if (this.isCoined) {
      this.showToast('已经投过币啦');
      return;
    }
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      this.openCoinDialog(aid);
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  /**
   * 打开投币弹窗（每次点击重建，传入最新 aid）
   */
  private openCoinDialog(aid: number): void {
    this.dialogController = new CustomDialogController({
      builder: CoinDialog({
        aid: aid,
        onResult: (multiply: number, liked: boolean) => {
          if (multiply > 0 && !this.isCoined) {
            this.isCoined = true;
            this.vInfo.stat.coin = (this.vInfo.stat.coin ?? 0) + multiply;
          }
          if (liked && !this.isLiked) {
            this.isLiked = true;
            this.vInfo.stat.like = this.vInfo.stat.like + 1;
          }
        }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Bottom,
      systemMaterial: SpatialMaterial.dialog()
    });
    this.dialogController.open();
  }

  /**
   * 收藏点击：未登录引导登录；已登录解析 aid 后打开收藏夹多选弹窗
   */
  private onFavClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      this.openFavDialog(aid);
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  /**
   * 打开收藏夹多选弹窗（每次点击重建，传入最新 aid）
   */
  private openFavDialog(aid: number): void {
    this.dialogController = new CustomDialogController({
      builder: FavFolderDialog({
        aid: aid,
        onResult: (fav: boolean) => {
          this.isFav = fav;
        }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Bottom,
      systemMaterial: SpatialMaterial.dialog()
    });
    this.dialogController.open();
  }

  /**
   * 分享点击：复制【标题】+视频链接到剪贴板
   */
  private onShareClick(): void {
    let link: string = 'https://www.bilibili.com/video/' + this.vInfo.bvid;
    let title: string = this.vInfo.title ?? '';
    let text: string = title !== '' ? '【' + title + '】' + link : link;
    let systemPasteboard = pasteboard.getSystemPasteboard();
    let pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    systemPasteboard.setData(pasteData);
    this.showToast('分享文案已复制');
  }

  /**
   * 稍后再看点击：未登录引导登录；已登录解析 aid 后按当前状态加入/移除切换
   */
  private onWatchLaterClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    this.resolveAid().then((aid: number) => {
      if (aid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      if (this.isWatchLater) {
        ApiManager.getInstance().removeWatchLater(aid).then((ok: boolean) => {
          if (ok) {
            this.isWatchLater = false;
            this.showToast('已从稍后再看移除');
          } else {
            this.showToast('移除失败，请重试');
          }
        }).catch(() => {
          this.showToast('移除失败，请重试');
        });
        return;
      }
      ApiManager.getInstance().addWatchLater(aid).then((ok: boolean) => {
        if (ok) {
          this.isWatchLater = true;
          this.showToast('已加入稍后再看');
        } else {
          this.showToast('加入稍后再看失败，请重试');
        }
      }).catch(() => {
        this.showToast('加入稍后再看失败，请重试');
      });
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  /**
   * 缓存点击：解析 cid 后弹清晰度选择弹窗
   */
  private onCacheClick(): void {
    this.resolveCid().then((cid: number) => {
      if (cid <= 0) {
        this.showToast('视频信息获取失败，请重试');
        return;
      }
      this.openCacheDialog(cid);
    }).catch(() => {
      this.showToast('视频信息获取失败，请重试');
    });
  }

  /**
   * 打开清晰度选择弹窗（每次点击重建，传入 cid）
   */
  private openCacheDialog(cid: number): void {
    this.dialogController = new CustomDialogController({
      builder: QualitySelectDialog({
        bvid: this.vInfo.bvid,
        cid: cid,
        onSelected: (qn: number, qualityDesc: string) => {
          this.confirmCacheSize(cid, qn, qualityDesc);
        }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Bottom,
      systemMaterial: SpatialMaterial.dialog()
    });
    this.dialogController.open();
  }

  /**
   * 选定清晰度后：请求该 qn 的 playurl，以 durl.size 预估大小二次确认（AlertDialog），
   * 确认后构造 CacheTask 入队下载。
   */
  private confirmCacheSize(cid: number, qn: number, qualityDesc: string): void {
    ApiManager.getInstance().requestPlayUrl(this.vInfo.bvid, cid, qn)
      .then((response: PlayUrlResponse) => {
        if (response == null || response.data == null
          || response.data.durl == null || response.data.durl.length == 0) {
          this.showToast('获取下载地址失败，请重试');
          return;
        }
        let size: number = 0;
        response.data.durl.forEach(durl => {
          size += durl.size ?? 0;
        });
        let url: string = response.data.durl[0].url.replace(/\\u0026/g, '&');
        AlertDialog.show({
          title: '缓存视频',
          message: '清晰度：' + qualityDesc + '\n预计大小：' + this.formatBytes(size) + '\n确定开始缓存吗？',
          primaryButton: {
            value: '取消',
            action: () => {
            }
          },
          secondaryButton: {
            value: '开始缓存',
            fontColor: theme.brandPrimary,
            action: () => {
              this.enqueueCacheTask(cid, qn, qualityDesc, url, size);
            }
          }
        });
      }).catch(() => {
        this.showToast('获取下载地址失败，请重试');
      });
  }

  /**
   * 构造 CacheTask 并入下载队列（同 id 去重）
   */
  private enqueueCacheTask(cid: number, qn: number, qualityDesc: string, url: string, size: number): void {
    let task: CacheTask = new CacheTask();
    task.id = this.vInfo.bvid + '_' + cid + '_' + qn;
    task.bvid = this.vInfo.bvid;
    task.cid = cid;
    task.aid = this.vInfo.aid ?? 0;
    task.title = this.vInfo.title ?? '';
    task.cover = this.vInfo.pic ?? '';
    task.upName = this.vInfo.owner == null ? '' : (this.vInfo.owner.name ?? '');
    task.quality = qn;
    task.qualityDesc = qualityDesc;
    task.totalBytes = size;
    task.localDir = 'offline/' + task.id;
    task.fileName = 'video.mp4';
    task.createTime = Math.floor(Date.now() / 1000);
    let ok: boolean = DownloadManager.getInstance().enqueue(task, url);
    if (ok) {
      this.showToast('已加入缓存队列');
    } else {
      this.showToast('该视频已在缓存列表中');
    }
  }

  /**
   * 解析视频 aid：BaseVideo.aid 缺失时经 archive/stat 接口兜底获取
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

  /**
   * 解析视频 cid：BaseVideo.cid 缺失时经分P列表接口兜底取第一P
   */
  private async resolveCid(): Promise<number> {
    if (this.vInfo != null && this.vInfo.cid != null && this.vInfo.cid > 0) {
      return this.vInfo.cid;
    }
    let response: VideoPartsResponse =
      await ApiManager.getInstance().requestPageList(this.vInfo.bvid);
    if (response != null && response.data != null && response.data.length > 0) {
      let cid: number = response.data[0].cid;
      if (this.vInfo != null) {
        this.vInfo.cid = cid;
      }
      return cid;
    }
    return 0;
  }

  /**
   * 字节数格式化（B/KB/MB/GB）
   */
  private formatBytes(bytes: number): string {
    if (bytes < 0) {
      bytes = 0;
    }
    if (bytes < 1024) {
      return bytes + 'B';
    }
    if (bytes < 1024 * 1024) {
      return (bytes / 1024).toFixed(1) + 'KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return (bytes / 1024 / 1024).toFixed(1) + 'MB';
    }
    return (bytes / 1024 / 1024 / 1024).toFixed(2) + 'GB';
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }
}
