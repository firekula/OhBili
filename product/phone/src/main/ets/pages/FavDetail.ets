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
import { ApiManager, BaseVideo, DataSourceManager, EmptyBaseVideo,
  EmptyStat, FavMedia, FavMediaDataSource, FavPageData, FavPager, FavSort,
  favSortLabel, isFavMediaInvalid, OhPageTitle, Owner, PlaylistController,
  PlaylistEntry, SpatialLayout, SpatialMaterial, Stat, StringUtil, theme } from '@ohos/common';

/** 收藏夹内容每页项数 */
let FAV_PAGE_SIZE: number = 20;

/** 排序菜单可选项（顺序即菜单展示顺序） */
const SORT_OPTIONS: FavSort[] = [FavSort.NEWEST_FAV, FavSort.OLDEST_FAV,
  FavSort.MOST_VIEW, FavSort.NEWEST_PUB];

/** 页面加载状态 */
enum LoadState {
  Loading,
  Error,
  Content
}

/**
 * 收藏夹内容页：FavPager 排序感知分页（最新/最早收藏、最多播放、最新投稿）；
 * 排序子栏（播放全部 + 已加载条数、排序菜单）；
 * 「播放全部」与单条点击经 PlaylistController 发起收藏夹连播会话后跳播放页；
 * 失效视频（attr 标记）置灰不可点击；行尾取消收藏（AlertDialog 二次确认，
 * favDeal delIds）同步列表镜像与播放会话；空态/错误态可重试。
 * 路由参数 { mediaId: number, title: string }。
 */
@Entry
@Component
struct FavDetail {
  private mediaId: number = router.getParams()['mediaId'];
  private title: string = router.getParams()['title'] ?? '';
  @State state: LoadState = LoadState.Loading;
  @State sort: FavSort = FavSort.NEWEST_FAV;
  @State hasMore: boolean = true;
  @State isRefreshing: boolean = false;
  /** 已加载条数（与 loadedMedias 镜像同步维护，子栏显示用） */
  @State loadedCount: number = 0;
  /** 排序感知分页器（loadFirst/refresh 重建，loadMore/会话接管读取） */
  private pager: FavPager | null = null;
  /** 已加载列表镜像（与 FavMediaDataSource 同步维护，会话发起与播放全部用） */
  private loadedMedias: FavMedia[] = [];
  /** 上拉加载更多锁 */
  private loadingMoreLock: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear() {
    if (this.mediaId == null || this.mediaId <= 0) {
      this.state = LoadState.Error;
      return;
    }
    this.loadFirst();
  }

  aboutToDisappear() {
    DataSourceManager.deleteFavMediaSource(this.mediaId.toString());
  }

  private pageNavStack: NavPathStack = new NavPathStack();

  build() {
    Navigation(this.pageNavStack) {
      Column() {
      if (this.state == LoadState.Content) {
        this.SortBar()
      }

      if (this.state == LoadState.Loading) {
        Column() {
          LoadingProgress()
            .width(36)
            .height(36)
          Text("加载中...")
            .fontSize(14)
            .fontColor(theme.textSecondary)
            .margin({ top: 12 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.state == LoadState.Error) {
        Column() {
          Text("收藏夹加载失败").fontSize(16).fontColor(theme.textPrimary).fontWeight(FontWeight.Medium)
          Text("登录已失效或网络异常，请重试").fontSize(14).fontColor(theme.textSecondary).margin({ top: 12 })
          Button("重试").width(240).margin({ top: 16 }).onClick(() => {
            this.loadFirst();
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.source().totalCount() == 0) {
        // 空态
        Column() {
          Text("收藏夹是空的").fontSize(16).fontColor(theme.textPrimary).fontWeight(FontWeight.Medium).margin({ top: 48 })
          Text("收藏喜欢的视频到这里吧").fontSize(14).fontColor(theme.textSecondary).margin({ top: 12 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.isRefreshing }) {
          List({ scroller: this.scroller }) {
            LazyForEach(this.source(), (item: FavMedia, index: number) => {
              ListItem() {
                this.MediaRow(item, index)
              }
            }, (item: FavMedia, index: number) => (item.bvid ?? '') + '_' + (item.id ?? 0))
            if (!this.hasMore) {
              ListItem() {
                Text("没有更多了")
                  .fontSize(12)
                  .fontColor(theme.textTertiary)
                  .margin({ top: 4, bottom: 4 })
              }
            }
          }
          .width('100%')
          .height('100%')
          .padding({ top: 8, bottom: 8, left: 12, right: 12 })
          .edgeEffect(EdgeEffect.None)
          .scrollBar(BarState.Off)
          .onReachEnd(() => {
            this.loadMore();
          })
        }
        .onRefreshing(() => {
          this.refresh();
        })
        .width('100%')
        .layoutWeight(1)
      }
    }.width('100%').height('100%').backgroundColor(theme.pageBg)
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
    OhPageTitle({ title: this.title === '' ? '收藏夹' : this.title, isBack: true })
  }

  /**
   * 排序子栏：左侧「播放全部」（播放图标 + 文案 + 已加载条数），
   * 右侧排序入口（当前排序标签 + 下箭头，bindMenu 四项，当前项 ✓）。
   */
  @Builder
  private SortBar() {
    Row() {
      Row({ space: 6 }) {
        Stack() {
          Circle({ width: 18, height: 18 }).fill(theme.brandPrimary)
          Image($r('app.media.ic_player_play'))
            .width(10)
            .height(10)
            .objectFit(ImageFit.Contain)
        }
        .width(18)
        .height(18)

        Text('播放全部')
          .fontSize(13)
          .fontColor(theme.brandPrimary)
          .fontWeight(FontWeight.Medium)
        Text(String(this.loadedCount))
          .fontSize(12)
          .fontColor(theme.textSecondary)
      }
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.onPlayAll();
      })

      Blank()

      Row({ space: 4 }) {
        Text(favSortLabel(this.sort))
          .fontSize(13)
          .fontColor(theme.textSecondary)
        Image($r('app.media.ic_arrow_down'))
          .width(12)
          .height(12)
          .objectFit(ImageFit.Contain)
      }
      .alignItems(VerticalAlign.Center)
      .bindMenu(this.SortMenuBuilder, { systemMaterial: SpatialMaterial.menu() })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  /** 排序菜单：四项（最新收藏/最早收藏/最多播放/最新投稿），当前项高亮 + ✓ */
  @Builder
  private SortMenuBuilder() {
    Column() {
      ForEach(SORT_OPTIONS, (sortOpt: FavSort) => {
        Row() {
          Text(favSortLabel(sortOpt))
            .fontSize(14)
            .fontColor(sortOpt === this.sort ? theme.brandPrimary : theme.textPrimary)
          Blank()
          if (sortOpt === this.sort) {
            Text('✓')
              .fontSize(14)
              .fontColor(theme.brandPrimary)
          }
        }
        .width('100%')
        .height(44)
        .padding({ left: 12, right: 12 })
        .onClick(() => {
          this.onSelectSort(sortOpt);
        })
      }, (sortOpt: FavSort) => String(sortOpt))
    }
    .width(150)
  }

  /**
   * 收藏视频行：封面 + 标题/UP/收藏时间 + 行尾取消收藏；
   * 失效视频（attr bit9/bvid 缺失）置灰不可点击。
   */
  @Builder
  private MediaRow(item: FavMedia, index: number) {
    Row() {
      Stack() {
        Image(item.cover ?? '')
          .width(136)
          .height(84)
          .borderRadius(6)
          .objectFit(ImageFit.Cover)
          .backgroundColor(theme.border)
        if (isFavMediaInvalid(item)) {
          // 失效视频角标
          Text('已失效')
            .fontSize(10)
            .fontColor('#FFFFFF')
            .backgroundColor(theme.playerControlBg)
            .borderRadius(4)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .position({ x: 6, y: 6 })
        }
      }
      .width(136)
      .height(84)

      Column() {
        Text(item.title ?? '')
          .fontSize(14)
          .fontColor(isFavMediaInvalid(item) ? theme.textTertiary : theme.textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Start)
        Blank()
        Text(item.upper == null ? '' : (item.upper.name ?? ''))
          .fontSize(12)
          .fontColor(theme.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.favTimeText(item))
          .fontSize(11)
          .fontColor(theme.textTertiary)
          .margin({ top: 4 })
      }
      .layoutWeight(1)
      .height(84)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 10, right: 8 })

      if (!isFavMediaInvalid(item)) {
        Text("取消收藏")
          .fontSize(12)
          .fontColor(theme.textTertiary)
          .padding({ left: 8, right: 4, top: 8, bottom: 8 })
          .onClick(() => {
            this.confirmUnfav(item, index);
          })
      }
    }
    .width('100%')
    .padding(10)
    .borderRadius(8)
    .backgroundColor(theme.surface)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onItemClick(item, index);
    })
  }

  /**
   * 首屏加载（第一页，按当前排序）
   */
  private loadFirst(): void {
    this.state = LoadState.Loading;
    this.hasMore = true;
    let pager: FavPager = new FavPager(this.mediaId, this.sort, FAV_PAGE_SIZE);
    pager.firstPage()
      .then((result: FavPageData | null) => {
        if (result == null) {
          this.state = LoadState.Error;
          return;
        }
        this.pager = pager;
        this.loadedMedias = result.medias;
        this.loadedCount = result.medias.length;
        this.source().setData(result.medias);
        this.hasMore = pager.morePages();
        this.state = LoadState.Content;
      })
      .catch(() => {
        this.state = LoadState.Error;
      });
  }

  /**
   * 下拉刷新：按当前排序重载第一页；失败保留当前列表与分页进度；
   * await 期间排序切换/重载已替换分页器时丢弃过期刷新结果。
   */
  private refresh(): void {
    let oldPager: FavPager | null = this.pager;
    let pager: FavPager = new FavPager(this.mediaId, this.sort, FAV_PAGE_SIZE);
    pager.firstPage()
      .then((result: FavPageData | null) => {
        if (this.pager !== oldPager) {
          // 分页器已被替换（排序切换/重载重建）：丢弃过期刷新结果
          this.isRefreshing = false;
          return;
        }
        if (result != null) {
          this.pager = pager;
          this.loadedMedias = result.medias;
          this.loadedCount = result.medias.length;
          this.source().setData(result.medias);
          this.hasMore = pager.morePages();
        }
        this.isRefreshing = false;
      })
      .catch(() => {
        this.isRefreshing = false;
      });
  }

  /**
   * 上拉加载更多：pager.nextPage() 追加；翻尽后不再请求；
   * 网络异常（morePages 仍为 true）静默，下次触底重试；
   * await 期间排序切换/刷新重建了分页器时丢弃过期页，避免污染新列表。
   */
  private async loadMore(): Promise<void> {
    if (this.loadingMoreLock || !this.hasMore || this.state != LoadState.Content) {
      return;
    }
    let pager: FavPager | null = this.pager;
    if (pager == null) {
      return;
    }
    this.loadingMoreLock = true;
    try {
      let result: FavPageData | null = await pager.nextPage();
      if (this.pager !== pager) {
        // 分页器已被替换（排序切换/刷新重建）：丢弃过期页
        return;
      }
      if (result == null) {
        if (!pager.morePages()) {
          this.hasMore = false;
        }
        return;
      }
      this.source().addAllData(result.medias);
      for (let i: number = 0; i < result.medias.length; i++) {
        this.loadedMedias.push(result.medias[i]);
      }
      this.loadedCount += result.medias.length;
      this.hasMore = pager.morePages();
    } catch (err) {
      // 网络异常时静默，下次触底重试
    } finally {
      this.loadingMoreLock = false;
    }
  }

  /**
   * 排序菜单点选：切换排序并按新排序重载第一页
   */
  private onSelectSort(sort: FavSort): void {
    if (sort === this.sort) {
      return;
    }
    this.sort = sort;
    this.loadFirst();
  }

  /**
   * 播放全部：列表空 toast；从已加载列表头部起找第一个有效条目起播
   * （全部失效 toast），会话接管后跳播放页。
   */
  private onPlayAll(): void {
    if (this.loadedMedias.length === 0) {
      this.showToast('收藏夹是空的');
      return;
    }
    let startIndex: number = -1;
    for (let i: number = 0; i < this.loadedMedias.length; i++) {
      if (!isFavMediaInvalid(this.loadedMedias[i])) {
        startIndex = i;
        break;
      }
    }
    if (startIndex < 0) {
      this.showToast('暂无可播放的视频');
      return;
    }
    this.startSessionAndPlay(startIndex);
  }

  /**
   * 条目点击：失效视频不可点击；有效条目从点击下标起接管连播会话后跳播放页
   */
  private onItemClick(item: FavMedia, index: number): void {
    if (isFavMediaInvalid(item)) {
      return;
    }
    this.startSessionAndPlay(index);
  }

  /**
   * 发起收藏夹连播会话并跳播放页：
   * 已加载列表转 PlaylistEntry 后 startFavSession（分页进度经 pager 续传），
   * 跳转参数与单视频播放一致（vInfo 为起点条目构造的 BaseVideo）。
   */
  private startSessionAndPlay(startIndex: number): void {
    let pager: FavPager | null = this.pager;
    if (pager == null || startIndex < 0 || startIndex >= this.loadedMedias.length) {
      return;
    }
    let entries: PlaylistEntry[] = [];
    for (let i: number = 0; i < this.loadedMedias.length; i++) {
      entries.push(this.toPlaylistEntry(this.loadedMedias[i]));
    }
    PlaylistController.getInstance().startFavSession(this.title, this.mediaId, this.sort, entries, startIndex,
      pager.lastLoadedPn(), pager.morePages(), pager.totalCount());
    router.pushUrl({
      url: 'pages/Video',
      params: { vInfo: this.buildBaseVideo(this.loadedMedias[startIndex]) }
    });
  }

  /**
   * FavMedia → PlaylistEntry（收藏条目 cid=0，起播时经 view 接口解析；
   * invalid 用 isFavMediaInvalid 结果）
   */
  private toPlaylistEntry(item: FavMedia): PlaylistEntry {
    let entry: PlaylistEntry = new PlaylistEntry();
    entry.bvid = item.bvid ?? '';
    entry.title = item.title ?? '';
    entry.cover = item.cover ?? '';
    entry.aid = item.id ?? 0;
    entry.cid = 0;
    entry.durationSec = item.duration ?? 0;
    entry.invalid = isFavMediaInvalid(item);
    return entry;
  }

  /**
   * FavMedia → BaseVideo（跳播放页参数构造）
   */
  private buildBaseVideo(item: FavMedia): BaseVideo {
    let video: BaseVideo = EmptyBaseVideo(item.bvid ?? '');
    video.title = item.title ?? '';
    video.pic = item.cover ?? '';
    video.aid = item.id ?? 0;
    video.desc = item.intro ?? '';
    video.duration = StringUtil.parseSecondToVideoDuration(item.duration ?? 0);
    let owner: Owner = {
      mid: item.upper == null ? 0 : (item.upper.mid ?? 0),
      name: item.upper == null ? '' : (item.upper.name ?? ''),
      face: item.upper == null ? '' : (item.upper.face ?? '')
    };
    video.owner = owner;
    let stat: Stat = EmptyStat();
    if (item.cnt_info != null) {
      stat.view = item.cnt_info.play ?? 0;
      stat.danmaku = item.cnt_info.danmaku ?? 0;
    }
    video.stat = stat;
    return video;
  }

  /**
   * 取消收藏二次确认（FR-008）：favDeal 从当前夹移除
   */
  private confirmUnfav(item: FavMedia, index: number): void {
    let aid: number = item.id ?? 0;
    if (aid <= 0) {
      return;
    }
    AlertDialog.show({
      title: '取消收藏',
      message: '确定将该视频移出此收藏夹吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '移出',
        fontColor: theme.danger,
        action: () => {
          this.doUnfav(item, index);
        }
      }
    });
  }

  private doUnfav(item: FavMedia, index: number): void {
    let aid: number = item.id ?? 0;
    let delIds: number[] = [this.mediaId];
    ApiManager.getInstance().favDeal(aid, [], delIds).then((ok: boolean) => {
      if (ok) {
        this.source().deleteData(index);
        if (index >= 0 && index < this.loadedMedias.length) {
          this.loadedMedias.splice(index, 1);
          this.loadedCount--;
        }
        if (PlaylistController.getInstance().sessionFavMediaId() === this.mediaId) {
          PlaylistController.getInstance().removeEntry(item.bvid ?? '');
        }
      } else {
        this.showToast('取消收藏失败，请重试');
      }
    }).catch(() => {
      this.showToast('取消收藏失败，请重试');
    });
  }

  private source(): FavMediaDataSource {
    return DataSourceManager.getFavMediaSource(this.mediaId.toString());
  }

  /**
   * 收藏时间文案
   */
  private favTimeText(item: FavMedia): string {
    let favTime: number = item.fav_time ?? 0;
    if (favTime <= 0) {
      return '';
    }
    return StringUtil.timeStampToAgoDate(favTime) + '收藏';
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }
}
