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

import { ApiManager } from '@ohos/common'
import { RecommendItem, BaseVideo } from '@ohos/common';
import { DataSourceManager } from '@ohos/common';
import { RecommendItemView } from '@ohos/common';
import { HomePullToRefresh } from '@ohos/common';
import { HomeQuickActionBridge } from '@ohos/common';
import { StringUtil } from '@ohos/common';
import { SpatialLayout } from '@ohos/common';
import { theme } from '@ohos/common';
import promptAction from '@ohos.promptAction';

/**
 * 推荐流「不感兴趣」：从当前推荐列表移除该视频，并 fire-and-forget 云端上报。
 * 注意：customList 以引用方式传入 HomePullToRefresh，构建器内 this 不是本组件
 * （同 Moments.ets 先例），不可调用组件方法，故移除逻辑放在模块级函数。
 */
function hideFromRecommend(vInfo: BaseVideo): void {
  let source = DataSourceManager.getRecommendSource();
  let all: BaseVideo[] = source.getAllData();
  let remain: BaseVideo[] = [];
  all.forEach((v: BaseVideo) => {
    if (v.bvid !== vInfo.bvid) {
      remain.push(v);
    }
  });
  source.setData(remain);
  promptAction.showToast({ message: '已减少此类内容推荐' });
  // 推荐流响应无 aid 字段，由 bvid 离线推导 av 号作云端 dislike 的 id
  let aid: number = vInfo.aid ?? StringUtil.bv2av(vInfo.bvid ?? '');
  ApiManager.getInstance().reportFeedDislike(aid, 1).catch(() => {});
}

/**
 * 推荐流「不看该 UP 的视频」：从当前推荐列表移除该 UP 的全部视频，并 fire-and-forget 云端上报。
 * （同 hideFromRecommend，须为模块级函数，构建器内方可安全调用）
 */
function hideUpFromRecommend(vInfo: BaseVideo): void {
  let mid: number = vInfo.owner == null ? 0 : vInfo.owner.mid;
  let source = DataSourceManager.getRecommendSource();
  let all: BaseVideo[] = source.getAllData();
  let remain: BaseVideo[] = [];
  all.forEach((v: BaseVideo) => {
    if (v.owner == null || v.owner.mid !== mid) {
      remain.push(v);
    }
  });
  let removed: number = all.length - remain.length;
  source.setData(remain);
  promptAction.showToast({ message: removed > 0 ? ('已隐藏该 UP 的 ' + removed + ' 个视频') : '已隐藏该 UP 的视频' });
  // 同 hideFromRecommend：推荐流无 aid，由 bvid 推导 av 号
  let aid: number = vInfo.aid ?? StringUtil.bv2av(vInfo.bvid ?? '');
  ApiManager.getInstance().reportFeedDislike(aid, 4).catch(() => {});
}

/**
 * customList 构建器内 this 不是本组件（同 Moments.ets 先例），
 * 滚动接近底部时的静默预加载经模块级持有者回调到组件方法。
 */
interface RecommendPrefetchTarget {
  onNearEnd: (end: number) => void;
}

let recommendPrefetchTarget: RecommendPrefetchTarget | null = null;

@Component
export struct RecommendView {
  private scroller: Scroller = new Scroller();
  @State isRefreshing: boolean = false
  @State freshIdx: number = 1;
  @State data: any[] = [];
  /** 预加载互斥：旧请求未返回时不再叠加请求 */
  private isLoadingMore: boolean = false;
  /** 最近一次可见的末尾下标（预加载完成后判断是否仍需补页） */
  private lastVisibleEnd: number = -1;

  aboutToAppear(): void {
    // 登记首页右下角快捷操作：返回顶部 / 首屏刷新（点击时经桥取用）
    HomeQuickActionBridge.get().registerRecommend(this.scroller, () => {
      this.refreshFirstPage(() => {
      });
    });
    // customList 构建器内不可用 this，预加载回调改经模块级持有者转交
    recommendPrefetchTarget = {
      onNearEnd: (end: number) => {
        this.requestMoreIfNeeded(end);
      }
    };
  }

  build() {
    Column() {
      HomePullToRefresh({
        // 必传项，列表组件所绑定的数据
        data: $data,
        // 必传项，需绑定传入主体布局内的列表或宫格组件
        scroller: this.scroller,
        // 必传项，自定义主体布局，内部有列表或宫格组件
        customList: this.getListView,
        // 关闭库内置上拉加载：改由列表滚动接近底部时静默预加载
        enableBuiltInLoadMore: false,
        // 可选项，下拉刷新回调
        onRefresh: () => {
          return new Promise<string>((resolve, reject) => {
            this.refreshFirstPage(() => {
              resolve('');
            });
          });
        },
        customLoad: null,
        customRefresh: null,
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(theme.pageBg)
  }

  /** 首屏刷新：推荐流按 fresh_idx 换一批（isFresh=true 覆盖数据源），完成后回顶并回调收尾 */
  private refreshFirstPage(done: () => void): void {
    this.freshIdx++;
    ApiManager.getInstance().requestRecommend(this.freshIdx, true).then((resp: boolean) => {
      this.scrollToTopAfterRefresh();
      done();
    }).catch(() => {
      done();
    });
  }

  /** 刷新/换一批后数据源整体替换，列表需同步回到顶部（与手势刷新位置一致） */
  private scrollToTopAfterRefresh(): void {
    // 等 LazyForEach 按新数据完成一轮布局再回顶，避免被旧偏移覆盖
    setTimeout(() => {
      try {
        this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
      } catch (err) {
        try {
          this.scroller.scrollEdge(Edge.Top);
        } catch (inner) {
        }
      }
    }, 50);
  }

  /**
   * 接近列表尾部（不足 8 条）时静默预加载下一页，正常滚动不会看到加载占位。
   * 追加完成后若视口仍接近尾部（首屏未填满/用户停在底部），继续补一页；
   * 以“总条数是否增长”防止空响应时无限请求。
   */
  private requestMoreIfNeeded(end: number): void {
    this.lastVisibleEnd = end;
    if (this.isLoadingMore) {
      return;
    }
    const total: number = DataSourceManager.getRecommendSource().totalCount();
    if (total <= 0 || end < total - 8) {
      return;
    }
    this.isLoadingMore = true;
    this.freshIdx++;
    ApiManager.getInstance().requestRecommend(this.freshIdx, false).then((ok: boolean) => {
      this.isLoadingMore = false;
      if (!ok) {
        return;
      }
      const newTotal: number = DataSourceManager.getRecommendSource().totalCount();
      if (newTotal > total && this.lastVisibleEnd >= newTotal - 8) {
        setTimeout(() => {
          this.requestMoreIfNeeded(this.lastVisibleEnd);
        }, 50);
      }
    }).catch(() => {
      this.isLoadingMore = false;
    });
  }

  @Builder
  private getListView(_, onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {

    List({ scroller: this.scroller }) {
      LazyForEach(DataSourceManager.getRecommendSource(), (item: RecommendItem, index: number) => {
        if (index % 2 == 0) {
          ListItem() {
            Row() {
              Flex() {
                RecommendItemView({
                  item: item,
                  showDislikeMenu: true,
                  onDislike: (v: BaseVideo) => {
                    hideFromRecommend(v);
                  },
                  onDislikeUp: (v: BaseVideo) => {
                    hideUpFromRecommend(v);
                  }
                })
              }.layoutWeight(1)
              Flex().width(8).height(8)
              Flex() {
                if (index + 1 < DataSourceManager.getRecommendSource().totalCount() ){
                  RecommendItemView({
                    item: DataSourceManager.getRecommendSource().getData(index + 1),
                    showDislikeMenu: true,
                    onDislike: (v: BaseVideo) => {
                      hideFromRecommend(v);
                    },
                    onDislikeUp: (v: BaseVideo) => {
                      hideUpFromRecommend(v);
                    }
                  })
                }
              }.layoutWeight(1)
            }
          }
        } else {
          ListItem() {
            Flex().width('100%').height(8)
          }
        }
      }, (item: RecommendItem, index: number) => {
        // 配对布局键值：偶数位 ListItem 的内容 = 本卡 + 同行伙伴（getData(index+1)）。
        // 仅以 bvid 作键时，移除卡片后 LazyForEach 按原键复用旧节点
        // （原奇数位卡复用成 8px 占位条 → 伙伴卡消失；原偶数位行保留已移除的伙伴），
        // 键中并入伙伴 bvid 后，配对关系一变键即变，强制该行重建，剩余卡正确重新配对
        if (index % 2 != 0) {
          return (item.bvid ?? '') + '|s';
        }
        let partner: BaseVideo = DataSourceManager.getRecommendSource().getData(index + 1);
        return (item.bvid ?? '') + '|' + (partner == null ? 'end' : (partner.bvid ?? ''));
      })
    }
    .width('100%')
    .padding({ top: 8, left: 16, right: 16, bottom: 16 })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    .contentEndOffset(SpatialLayout.TAB_BAR_INSET)
    .onScrollIndex((start, end) => {
      onListStatus(start == 0,
        end == DataSourceManager.getRecommendSource().totalCount() - 1)
      recommendPrefetchTarget?.onNearEnd(end);
    })
  }
}
