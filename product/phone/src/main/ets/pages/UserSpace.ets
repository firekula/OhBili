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

import { ApiManager, BaseVideo, DataSourceManager, DynamicFeedResult, DynamicItem,
  DynamicItemView, EmptyBaseVideo, NavHelper, EmptyStat, OhPageTitle, Owner,
  parseDurationTextToSeconds, RecommendItemView, SlideTabBar, SpaceArcDataSource,
  SpaceArcItem, SpaceArcResult, SpaceDynamicDataSource, SpaceUserProfile, SpatialLayout, Stat,
  StringUtil, theme } from '@ohos/common'
import router from '@ohos.router';

/** 页面加载状态 */
enum LoadState {
  Loading,
  Error,
  Content
}

/** 已拉黑用户 mid 集合的 AppStorage 键（会话级记录，见 isBlockedStored 注释） */
const KEY_BLOCKED_MIDS: string = 'ohBiliBlockedMids';

/**
 * 通用用户空间页：资料头（头像/昵称/LV/签名 + 关注/粉丝/获赞）+ 投稿两列网格（分页）。
 * 路由参数 { mid: number }；用户不存在/请求失败展示错误态可重试。
 */
@Entry
@Component
struct UserSpace {
  private mid: number = router.getParams()['mid'];
  private scroller: Scroller = new Scroller();
  @State state: LoadState = LoadState.Loading;
  @State profile: SpaceUserProfile | null = null;
  @State navTitleText: string = '用户空间';
  /** 投稿首屏是否加载失败（资料头仍可展示） */
  @State arcFailed: boolean = false;
  /** 投稿自动重试进行中（首屏/刷新失败后的退避重试窗口） */
  @State arcRetrying: boolean = false;
  /** 当前用户与空间主的关系属性（2=已关注 6=互相关注；-1 未知/未登录） */
  @State relationAttr: number = -1;
  /** 是否已拉黑空间主（镜像模块级 blockedMids，@State 驱动按钮文案更新） */
  @State isBlocked: boolean = false;
  /** 投稿是否还有更多 */
  @State hasMore: boolean = true;
  /** 下拉刷新进行中（Refresh 组件状态） */
  @State isRefreshing: boolean = false;
  /** 上拉加载更多锁（防止滚动抖动重复请求） */
  private loadingMoreLock: boolean = false;
  /** 页面已销毁标记：阻止重试定时器回调在出栈后继续拉取 */
  private disposed: boolean = false;
  /** 当前分栏：0=投稿 1=动态（动态首屏随页面预载，切换即达） */
  @State spaceTab: number = 0;
  /** 跟手进度（槽位单位）：Tabs onGestureSwipe 逐帧更新，透传给 SlideTabBar 下划线 */
  @State swipeProgress: number = 0;
  /** 切换动画目标下标：松手吸附/回弹期间透传给 SlideTabBar，-1=无 */
  @State pendingIndex: number = -1;
  /** Tabs 内容区宽度（vp），onAreaChange 缓存，用于归一化跟手进度 */
  @State tabsWidth: number = 0;
  /** 动态分栏首屏加载中（含自动重试窗口） */
  @State dynLoading: boolean = true;
  /** 动态分栏首屏失败（自动重试已耗尽） */
  @State dynFailed: boolean = false;
  /** 动态分栏登录失效（业务码 -101）：直接置失效态，不进退避重试链 */
  @State dynLoginExpired: boolean = false;
  /** 动态是否还有更多 */
  @State dynHasMore: boolean = true;
  /** 动态下拉刷新进行中（Refresh 组件状态） */
  @State isDynRefreshing: boolean = false;
  /** 动态分栏是否已发起过首屏加载（切回已加载分栏不重拉首屏） */
  private dynLoadedOnce: boolean = false;
  /** 动态分页游标（首页空串） */
  private dynOffset: string = '';
  /** 动态上拉加载更多锁（防止滚动抖动重复请求） */
  private dynLoadingMoreLock: boolean = false;
  /** 动态分栏滚动器 */
  private dynScroller: Scroller = new Scroller();

  aboutToAppear() {
    if (this.mid == null || this.mid <= 0) {
      this.state = LoadState.Error;
      return;
    }
    this.isBlocked = this.isBlockedStored();
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (loggedIn && !this.isSelfSpace()) {
      this.refreshRelationAttr();
    }
    this.loadData();
    // 已登录才预载动态首屏（feed/space 需登录，仿 Moments 预取门槛）：
    // 未登录不预载，切到动态分栏时按需加载（Tabs.onChange），-101 走登录失效态
    if (loggedIn) {
      this.loadFirstDynamics();
    }
  }

  aboutToDisappear() {
    this.disposed = true;
    DataSourceManager.deleteSpaceArcSource(this.mid.toString());
    DataSourceManager.deleteSpaceDynamicSource(this.mid.toString());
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
          Text("加载中...")
            .fontSize(14)
            .fontColor(theme.textSecondary)
            .margin({ top: 12 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.state == LoadState.Error) {
        // 用户不存在或请求失败：错误态可重试，不白屏
        Column() {
          Text("空间加载失败").fontSize(16).fontColor(theme.textPrimary).fontWeight(FontWeight.Medium)
          Text("用户不存在或网络异常，请重试").fontSize(14).fontColor(theme.textSecondary).margin({ top: 12 })
          Button("重试").width(240).margin({ top: 16 }).onClick(() => {
            this.loadData();
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        this.ProfileHeader()
        // 「投稿｜动态」分栏：SlideTabBar 蓝线滑动动画 + Tabs 内容联动（TabContent 常驻，切栏不销毁数据）
        SlideTabBar({ tabTitles: ['投稿', '动态'], currentIndex: $spaceTab, swipeProgress: this.swipeProgress, pendingIndex: this.pendingIndex, titleFontSize: 14 })
        Tabs({ index: this.spaceTab }) {
          TabContent() {
            // 投稿区：Refresh + List + LazyForEach 内联于 build()：this 绑定正确
            // （@Builder 经 @BuilderParam 链传递后 this 指向宿主子组件，不可在此引用实例方法）
            // Refresh 统一包裹空态/重试态/失败态与列表：失败空态文案「下拉刷新重试」同样可达
            Refresh({ refreshing: $$this.isRefreshing }) {
              if (this.arcSource().totalCount() == 0) {
                // 无内容：重试中 LoadingProgress / 失败文案 / 暂无投稿
                // （Scroll 包裹以使 Refresh 下拉刷新手势在空态下同样生效）
                Scroll() {
                  Column() {
                    if (this.arcRetrying) {
                      LoadingProgress()
                        .width(36)
                        .height(36)
                      Text("加载中...")
                        .fontSize(14)
                        .fontColor(theme.textSecondary)
                        .margin({ top: 12 })
                    } else if (this.arcFailed) {
                      // 投稿首屏失败（自动重试已耗尽）：资料头下展示失败提示，下拉刷新重试
                      Text("投稿加载失败").fontSize(14).fontColor(theme.textSecondary)
                      Text("加载失败，下拉刷新重试")
                        .fontSize(14)
                        .fontColor(theme.textSecondary)
                        .margin({ top: 8 })
                    } else {
                      Text("暂无投稿").fontSize(14).fontColor(theme.textSecondary)
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: '100%' })
                  .justifyContent(FlexAlign.Center)
                }
                .width('100%')
                .height('100%')
                .scrollBar(BarState.Off)
              } else {
                List({ scroller: this.scroller }) {
                  LazyForEach(this.arcSource(), (item: SpaceArcItem, index: number) => {
                    if (index % 2 == 0) {
                      ListItem() {
                        Row() {
                          Column() {
                            RecommendItemView({ item: this.arcToBaseVideo(item) })
                          }.layoutWeight(1)
                          Column().width(8)
                          Column() {
                            if (index + 1 < this.arcSource().totalCount()) {
                              RecommendItemView({ item: this.arcToBaseVideo(this.arcSource().getData(index + 1)) })
                            }
                          }.layoutWeight(1)
                        }
                      }
                    } else {
                      ListItem() {
                        Column().width('100%').height(8)
                      }
                    }
                  }, item => item.bvid)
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
                .padding({ top: 8, bottom: 8, left: 16, right: 16 })
                .edgeEffect(EdgeEffect.None)
                .scrollBar(BarState.Off)
                .onReachEnd(() => {
                  this.loadMoreArchives();
                })
              }
            }
            .onRefreshing(() => {
              this.refreshArchives();
            })
            .width('100%')
            .height('100%')
          }
          TabContent() {
            // 动态区：结构与投稿区同构（Refresh 包裹空态/加载态/失败态与列表）
            Refresh({ refreshing: $$this.isDynRefreshing }) {
              if (this.dynSource().totalCount() == 0) {
                // 无内容：加载中 LoadingProgress / 失败文案 / 暂无动态
                // （Scroll 包裹以使 Refresh 下拉刷新手势在空态下同样生效）
                Scroll() {
                  Column() {
                    if (this.dynLoading) {
                      LoadingProgress()
                        .width(36)
                        .height(36)
                      Text("加载中...")
                        .fontSize(14)
                        .fontColor(theme.textSecondary)
                        .margin({ top: 12 })
                    } else if (this.dynLoginExpired) {
                      // 登录失效（-101）：引导重新登录，不进退避重试链（仿 Moments）
                      Text("登录已失效").fontSize(14).fontColor(theme.textSecondary)
                      Text("请重新登录后查看动态")
                        .fontSize(14)
                        .fontColor(theme.textSecondary)
                        .margin({ top: 8 })
                      Button("重新登录")
                        .width(160)
                        .margin({ top: 12 })
                        .onClick(() => {
                          router.pushUrl({ url: "pages/Login" })
                        })
                    } else if (this.dynFailed) {
                      // 动态首屏失败（自动重试已耗尽）：展示失败提示，下拉刷新重试
                      Text("动态加载失败").fontSize(14).fontColor(theme.textSecondary)
                      Text("加载失败，下拉刷新重试")
                        .fontSize(14)
                        .fontColor(theme.textSecondary)
                        .margin({ top: 8 })
                    } else {
                      Text("暂无动态").fontSize(14).fontColor(theme.textSecondary)
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: '100%' })
                  .justifyContent(FlexAlign.Center)
                }
                .width('100%')
                .height('100%')
                .scrollBar(BarState.Off)
              } else {
                List({ space: 8, scroller: this.dynScroller }) {
                  LazyForEach(this.dynSource(), (item: DynamicItem) => {
                    ListItem() {
                      DynamicItemView({ item: item })
                    }
                  }, (item: DynamicItem) => item.id_str)
                  if (!this.dynHasMore) {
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
                  this.loadMoreDynamics();
                })
              }
            }
            .onRefreshing(() => {
              this.refreshDynamics();
            })
            .width('100%')
            .height('100%')
          }
        }
        .barHeight(0)
        .width('100%')
        .layoutWeight(1)
        .onChange((index: number) => {
          // 左右滑动内容区同步分栏下标（SlideTabBar 经 spaceTab 联动动画）
          this.spaceTab = index;
          // 未预载（未登录进页）时切入动态分栏按需加载首屏
          if (index == 1 && !this.dynLoadedOnce) {
            this.loadFirstDynamics();
          }
        })
        .onAreaChange((oldArea: Area, newArea: Area) => {
          if (typeof newArea.width === 'number') {
            this.tabsWidth = newArea.width;
          }
        })
        .onGestureSwipe((index: number, event: TabsAnimationEvent) => {
          if (this.tabsWidth > 0) {
            this.swipeProgress = -event.currentOffset / this.tabsWidth;
          }
        })
        .onAnimationStart((index: number, targetIndex: number, event: TabsAnimationEvent) => {
          // 先设目标再清跟手：取消回弹时 targetIndex === index，下划线从拖拽位置动画返回
          this.pendingIndex = targetIndex;
          this.swipeProgress = 0;
        })
        .onAnimationEnd((index: number, event: TabsAnimationEvent) => {
          this.pendingIndex = -1;
          this.swipeProgress = 0;
        })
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
    OhPageTitle({ title: this.navTitleText, isBack: true })
  }

  /**
   * 资料头：头像/昵称/LV 徽标/签名 + 关注/粉丝/获赞三列（SpaceUserProfile 驱动）
   */
  @Builder
  private ProfileHeader() {
    Column() {
      Row() {
        Image(this.profileFace())
          .width(64)
          .height(64)
          .borderRadius(32)
          .objectFit(ImageFit.Cover)
          .alt($r('app.media.ic_comment_avatar_default'))
        Column() {
          Text(this.profileName())
            .fontSize(18)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
          Row() {
            if (this.profileLevel() > 0) {
              Text('LV' + this.profileLevel())
                .fontSize(10)
                .fontColor(theme.onBrand)
                .backgroundColor(theme.brandPrimary)
                .borderRadius(2)
                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            } else {
              // 等级未返回时占位
              Text('--')
                .fontSize(10)
                .fontColor(theme.textTertiary)
            }
          }.margin({ top: 4 })
        }
        .margin({ left: 12 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.profileSign())
        .fontSize(12)
        .fontColor(theme.textSecondary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 8 })
        .width('100%')
        .textAlign(TextAlign.Start)

      Row() {
        Column() {
          Text(StringUtil.generateCN(this.profileFollowing()))
            .fontSize(16)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
          Text("关注")
            .fontSize(11)
            .fontColor(theme.textTertiary)
            .margin({ top: 2 })
        }.layoutWeight(1)
        .onClick(() => {
          NavHelper.goFollowList(this.mid, 'follows');
        })

        Column() {
          Text(StringUtil.generateCN(this.profileFollower()))
            .fontSize(16)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
          Text("粉丝")
            .fontSize(11)
            .fontColor(theme.textTertiary)
            .margin({ top: 2 })
        }.layoutWeight(1)
        .onClick(() => {
          NavHelper.goFollowList(this.mid, 'fans');
        })

        Column() {
          Text(StringUtil.generateCN(this.profileLikeNum()))
            .fontSize(16)
            .fontColor(theme.textPrimary)
            .fontWeight(FontWeight.Medium)
          Text("获赞")
            .fontSize(11)
            .fontColor(theme.textTertiary)
            .margin({ top: 2 })
        }.layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 12 })

      if (!this.isSelfSpace()) {
        // 操作行：关注 / 私信 / 拉黑（自己的空间不展示）
        Row({ space: 8 }) {
          Button(this.isFollowed() ? '已关注' : '+关注')
            .fontSize(14)
            .fontColor(theme.onBrand)
            .height(32)
            .layoutWeight(1)
            .backgroundColor(this.isFollowed() ? theme.tabInactive : theme.brandPrimary)
            .onClick(() => {
              this.onFollowClick();
            })
          Button('私信')
            .fontSize(14)
            .fontColor(theme.textMid)
            .height(32)
            .layoutWeight(1)
            .backgroundColor(theme.surfaceSoft)
            .onClick(() => {
              NavHelper.goChat(this.mid, this.profileName());
            })
          Button(this.isBlocked ? '取消拉黑' : '拉黑')
            .fontSize(14)
            .fontColor(theme.textMid)
            .height(32)
            .layoutWeight(1)
            .backgroundColor(theme.surfaceSoft)
            .onClick(() => {
              this.onBlockClick();
            })
        }
        .width('100%')
        .margin({ top: 12 })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(theme.surface)
  }

  /**
   * 并行拉取资料与投稿首屏
   */
  private async loadData(): Promise<void> {
    this.state = LoadState.Loading;
    let profilePromise: Promise<SpaceUserProfile | null> =
      ApiManager.getInstance().requestSpaceInfo(this.mid);
    let arcPromise: Promise<SpaceArcResult> =
      ApiManager.getInstance().requestSpaceArchives(this.mid, true);
    let profile: SpaceUserProfile | null = null;
    let arcResult: SpaceArcResult = new SpaceArcResult(false, false);
    try {
      profile = await profilePromise;
    } catch (err) {
      profile = null;
    }
    try {
      arcResult = await arcPromise;
    } catch (err) {
      arcResult = new SpaceArcResult(false, false);
    }
    this.profile = profile;
    this.navTitleText = profile == null || profile.name == null || profile.name === '' ? '用户空间' : profile.name;
    this.hasMore = arcResult.hasMore;
    if (profile == null && !arcResult.success) {
      // 用户不存在/请求失败：错误态
      this.state = LoadState.Error;
      return;
    }
    this.state = LoadState.Content;
    if (!arcResult.success) {
      // 投稿首屏失败：不直接置失败态，走自动退避重试链
      this.startArchiveRetry();
    }
  }

  /**
   * 启动投稿自动重试链（已有重试链进行中则不重复启动）
   */
  private startArchiveRetry(): void {
    if (this.arcRetrying || this.disposed) {
      return;
    }
    this.retryArchivesWithBackoff(1);
  }

  /**
   * 投稿失败自动重试：递增退避（500/1000/2000ms），超过 3 次置失败态；
   * 重试期间 arcRetrying 稳定展示 LoadingProgress，不与失败态来回闪烁
   */
  private retryArchivesWithBackoff(attempt: number): void {
    if (attempt > 3) {
      this.arcRetrying = false;
      this.arcFailed = true;
      return;
    }
    this.arcRetrying = true;
    setTimeout(() => {
      if (this.disposed) {
        return;
      }
      ApiManager.getInstance().requestSpaceArchives(this.mid, true)
        .then((result: SpaceArcResult) => {
          if (this.disposed) {
            return;
          }
          if (result.success) {
            this.arcRetrying = false;
            this.arcFailed = false;
            this.hasMore = result.hasMore;
            return;
          }
          this.retryArchivesWithBackoff(attempt + 1);
        }).catch(() => {
          if (this.disposed) {
            return;
          }
          this.retryArchivesWithBackoff(attempt + 1);
        });
    }, 500 << (attempt - 1));
  }

  /**
   * 下拉刷新：重新加载第一页投稿；失败走自动重试链，isRefreshing 正常复位
   */
  private refreshArchives(): void {
    ApiManager.getInstance().requestSpaceArchives(this.mid, true).then((result: SpaceArcResult) => {
      this.isRefreshing = false;
      if (result.success) {
        this.arcFailed = false;
        this.arcRetrying = false;
        this.hasMore = result.hasMore;
        return;
      }
      this.startArchiveRetry();
    }).catch(() => {
      this.isRefreshing = false;
      this.startArchiveRetry();
    });
  }

  /**
   * 上拉加载更多：pn 分页追加；翻尽后展示"没有更多了"且不再请求
   */
  private async loadMoreArchives(): Promise<void> {
    if (this.loadingMoreLock || !this.hasMore) {
      return;
    }
    this.loadingMoreLock = true;
    try {
      let result: SpaceArcResult =
        await ApiManager.getInstance().requestSpaceArchives(this.mid, false);
      this.hasMore = result.hasMore;
    } catch (err) {
      // 网络异常时静默，下次触底重试
    } finally {
      this.loadingMoreLock = false;
    }
  }

  /** 动态分栏数据源（按 mid 隔离） */
  private dynSource(): SpaceDynamicDataSource {
    return DataSourceManager.getSpaceDynamicSource(this.mid.toString());
  }

  /**
   * 动态首屏加载：首页 offset 空串，刷新清空重填
   */
  private loadFirstDynamics(): void {
    this.dynLoadedOnce = true;
    this.dynLoading = true;
    this.dynFailed = false;
    this.fetchFirstDynamics();
  }

  private async fetchFirstDynamics(): Promise<void> {
    let result: DynamicFeedResult;
    try {
      result = await ApiManager.getInstance().requestSpaceDynamics(this.mid, '', true);
    } catch (err) {
      this.startDynamicRetry();
      return;
    }
    if (this.disposed) {
      return;
    }
    if (result.success) {
      this.dynLoading = false;
      this.dynFailed = false;
      this.dynLoginExpired = false;
      this.dynHasMore = result.hasMore;
      this.dynOffset = result.nextOffset;
      return;
    }
    if (result.loginExpired) {
      // 登录失效（-101）：直接置失效态，不进退避重试链（与 Moments 一致）
      this.dynLoading = false;
      this.dynLoginExpired = true;
      return;
    }
    // 失败走自动退避重试链（与投稿一致）
    this.startDynamicRetry();
  }

  /**
   * 启动动态自动重试链
   */
  private startDynamicRetry(): void {
    if (this.disposed) {
      return;
    }
    this.retryDynamicsWithBackoff(1);
  }

  /**
   * 动态失败自动重试：递增退避（500/1000/2000ms），超过 3 次置失败态；
   * 重试期间 dynLoading 稳定展示 LoadingProgress，不与失败态来回闪烁（与投稿一致）
   */
  private retryDynamicsWithBackoff(attempt: number): void {
    if (attempt > 3) {
      this.dynLoading = false;
      this.dynFailed = true;
      return;
    }
    this.dynLoading = true;
    setTimeout(() => {
      if (this.disposed) {
        return;
      }
      ApiManager.getInstance().requestSpaceDynamics(this.mid, '', true)
        .then((result: DynamicFeedResult) => {
          if (this.disposed) {
            return;
          }
          if (result.success) {
            this.dynLoading = false;
            this.dynFailed = false;
            this.dynLoginExpired = false;
            this.dynHasMore = result.hasMore;
            this.dynOffset = result.nextOffset;
            return;
          }
          if (result.loginExpired) {
            // 重试途中登录失效：终止退避链，置失效态
            this.dynLoading = false;
            this.dynLoginExpired = true;
            return;
          }
          this.retryDynamicsWithBackoff(attempt + 1);
        }).catch(() => {
          if (this.disposed) {
            return;
          }
          this.retryDynamicsWithBackoff(attempt + 1);
        });
    }, 500 << (attempt - 1));
  }

  /**
   * 下拉刷新动态：重新加载第一页；失败走自动重试链，isDynRefreshing 正常复位
   */
  private refreshDynamics(): void {
    ApiManager.getInstance().requestSpaceDynamics(this.mid, '', true).then((result: DynamicFeedResult) => {
      this.isDynRefreshing = false;
      if (result.success) {
        this.dynLoading = false;
        this.dynFailed = false;
        this.dynLoginExpired = false;
        this.dynHasMore = result.hasMore;
        this.dynOffset = result.nextOffset;
        return;
      }
      if (result.loginExpired) {
        // 登录失效（-101）：置失效态引导重新登录，不进退避重试链
        this.dynLoading = false;
        this.dynLoginExpired = true;
        return;
      }
      this.startDynamicRetry();
    }).catch(() => {
      this.isDynRefreshing = false;
      this.startDynamicRetry();
    });
  }

  /**
   * 上拉加载更多动态：offset 游标续拉；翻尽后展示"没有更多了"且不再请求
   */
  private async loadMoreDynamics(): Promise<void> {
    if (this.dynLoadingMoreLock || !this.dynHasMore) {
      return;
    }
    this.dynLoadingMoreLock = true;
    try {
      let result: DynamicFeedResult =
        await ApiManager.getInstance().requestSpaceDynamics(this.mid, this.dynOffset, false);
      if (result.success) {
        this.dynHasMore = result.hasMore;
        this.dynOffset = result.nextOffset;
      }
    } catch (err) {
      // 网络异常时静默，下次触底重试
    } finally {
      this.dynLoadingMoreLock = false;
    }
  }

  /**
   * 关注/取关（仿 VideoRelated onFollowClick：
   * 未登录引导登录、22002 容错、-101 重新登录；成功后刷新 relationAttr）
   */
  private onFollowClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    let act: number = this.isFollowed() ? 2 : 1;
    ApiManager.getInstance().modifyUserRelation(this.mid, act).then((code: number) => {
      if (code == 0) {
        this.showToast(act == 1 ? '关注成功' : '已取消关注');
        this.refreshRelationAttr();
        return;
      }
      if ((code == 22002 || code == 22014) && act == 1) {
        // 22002/22014：已关注该用户（重复关注），视为成功
        this.refreshRelationAttr();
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
  }

  /**
   * 拉黑/取消拉黑：AlertDialog 二次确认后调 modifyUserRelation（act 6=拉黑 7=取消）
   */
  private onBlockClick(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    let blocking: boolean = !this.isBlocked;
    AlertDialog.show({
      title: blocking ? '拉黑用户' : '取消拉黑',
      message: blocking ? '确定拉黑该用户吗？拉黑后将无法互相关注和私信。'
        : '确定取消拉黑该用户吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: blocking ? '拉黑' : '取消拉黑',
        fontColor: theme.brandPrimary,
        action: () => {
          this.confirmBlock(blocking ? 6 : 7);
        }
      }
    });
  }

  /**
   * 确认后执行拉黑/取消拉黑，成功 toast 并本地记录拉黑态（服务端 x/relation 不回显黑名单）
   */
  private confirmBlock(act: number): void {
    ApiManager.getInstance().modifyUserRelation(this.mid, act).then((code: number) => {
      if (code == 0) {
        this.setBlockedStored(act == 6);
        this.isBlocked = act == 6;
        this.showToast(act == 6 ? '已拉黑' : '已取消拉黑');
        this.refreshRelationAttr();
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
  }

  /**
   * 重新查询当前用户与空间主的关系属性（进页/操作成功后刷新按钮态）
   */
  private refreshRelationAttr(): void {
    ApiManager.getInstance().requestRelationAttribute(this.mid).then((attr: number) => {
      this.relationAttr = attr;
    }).catch(() => {
      // 查询失败保持现状
    });
  }

  /**
   * 是否为自己的空间（自己的空间不展示关注/私信/拉黑操作行）
   */
  private isSelfSpace(): boolean {
    let selfMid: string = AppStorage.get<string>('ohBiliDedeUserId') ?? '';
    return selfMid !== '' && this.mid.toString() === selfMid;
  }

  /**
   * 是否已关注空间主（attribute 2=已关注 6=互相关注，均为已关注态）
   */
  private isFollowed(): boolean {
    return this.relationAttr == 2 || this.relationAttr == 6;
  }

  /**
   * 是否已拉黑空间主：B站 x/relation 不暴露黑名单状态（attribute 仅反映关注关系），
   * 拉黑态以 AppStorage 会话级记录弥补；应用重启后服务端无从查询，按钮回退展示「拉黑」。
   * 注：@Entry 页模块级变量随页面销毁重建而重置，须用 AppStorage 跨页面实例保存。
   */
  private isBlockedStored(): boolean {
    let raw: string = AppStorage.get<string>(KEY_BLOCKED_MIDS) ?? '';
    if (raw === '') {
      return false;
    }
    return raw.split(',').indexOf(this.mid.toString()) >= 0;
  }

  /**
   * 记录/清除拉黑态（AppStorage 逗号分隔 mid 串）
   */
  private setBlockedStored(blocked: boolean): void {
    let raw: string = AppStorage.get<string>(KEY_BLOCKED_MIDS) ?? '';
    let parts: string[] = raw === '' ? [] : raw.split(',');
    let midStr: string = this.mid.toString();
    let idx: number = parts.indexOf(midStr);
    if (blocked && idx < 0) {
      parts.push(midStr);
    } else if (!blocked && idx >= 0) {
      parts.splice(idx, 1);
    }
    AppStorage.setOrCreate(KEY_BLOCKED_MIDS, parts.join(','));
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private arcSource(): SpaceArcDataSource {
    return DataSourceManager.getSpaceArcSource(this.mid.toString());
  }

  private navTitle(): string {
    let name: string = this.profileName();
    return name === '' ? '用户空间' : name;
  }

  private profileName(): string {
    return this.profile == null ? '' : this.profile.name;
  }

  private profileFace(): string {
    return this.profile == null ? '' : this.profile.face;
  }

  private profileSign(): string {
    if (this.profile == null) {
      return '';
    }
    let sign: string = this.profile.sign;
    return sign === '' ? '这个人很懒，什么都没写' : sign;
  }

  private profileLevel(): number {
    return this.profile == null ? 0 : this.profile.level;
  }

  private profileFollowing(): number {
    return this.profile == null ? 0 : this.profile.following;
  }

  private profileFollower(): number {
    return this.profile == null ? 0 : this.profile.follower;
  }

  private profileLikeNum(): number {
    return this.profile == null ? 0 : this.profile.likeNum;
  }

  /**
   * SpaceArcItem → BaseVideo 映射（复用 RecommendItemView 渲染投稿网格）
   */
  private arcToBaseVideo(item: SpaceArcItem): BaseVideo {
    let video: BaseVideo = EmptyBaseVideo(item.bvid);
    video.title = item.title ?? '';
    video.pic = item.pic ?? '';
    video.desc = item.description ?? '';
    video.pubdate = item.created ?? 0;
    video.duration = parseDurationTextToSeconds(item.length ?? '');
    let owner: Owner = {
      mid: this.mid,
      name: item.author ?? '',
      face: this.profileFace()
    };
    video.owner = owner;
    let stat: Stat = EmptyStat();
    stat.view = item.play ?? 0;
    video.stat = stat;
    // 充电专属标志透传：空间投稿 is_charging_arc==1 → 卡片/详情页角标消费
    if ((item.is_charging_arc ?? 0) == 1) {
      video.isElecExclusive = true;
    }
    return video;
  }
}
