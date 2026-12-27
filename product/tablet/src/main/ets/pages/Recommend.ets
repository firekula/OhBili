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
import { SpatialLayout, StringUtil } from '@ohos/common';
import { PullToRefresh } from '@ohos/pulltorefresh';
import promptAction from '@ohos.promptAction';

/**
 * 推荐流「不感兴趣」：从当前推荐列表移除该视频，并 fire-and-forget 云端上报。
 * 注意：customList 以引用方式传入 PullToRefresh，构建器内 this 不是本组件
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

@Component
export struct RecommendView {
  private scroller: Scroller = new Scroller();
  @State isRefreshing: boolean = false
  @State freshIdx: number = 1;
  @State data: any[] = [];

  build() {
    Column() {
      PullToRefresh({
        // 必传项，列表组件所绑定的数据
        data: $data,
        // 必传项，需绑定传入主体布局内的列表或宫格组件
        scroller: this.scroller,
        // 必传项，自定义主体布局，内部有列表或宫格组件
        customList: this.getListView,
        // 可选项，下拉刷新回调
        onRefresh: () => {
          return new Promise<string>((resolve, reject) => {
            this.freshIdx++;
            ApiManager.getInstance().requestRecommend(this.freshIdx, true).then((resp: boolean) => {
              resolve('');
            });
          });
        },
        // 可选项，上拉加载更多回调
        onLoadMore: () => {
          return new Promise<string>((resolve, reject) => {
            this.freshIdx++;
            ApiManager.getInstance().requestRecommend(this.freshIdx, false).then((resp: boolean) => {
              resolve('');
            });
          });
        },
        customLoad: null,
        customRefresh: null,
      })
    }.backgroundColor($r('app.color.page_bg'))
  }

  @Builder
  private getListView(_, onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {

    List({ scroller: this.scroller }) {
      LazyForEach(DataSourceManager.getRecommendSource(), (item: RecommendItem, index: number) => {
        if (index % 4 == 0) {
          ListItem() {
            Row() {
              Flex() {
                RecommendItemView({
                  item: item, ratio: 16/9,
                  showDislikeMenu: true,
                  onDislike: (v: BaseVideo) => {
                    hideFromRecommend(v);
                  },
                  onDislikeUp: (v: BaseVideo) => {
                    hideUpFromRecommend(v);
                  }
                })
              }.layoutWeight(1)
              Flex().width(18).height(18)
              Flex() {
                if (index + 1 < DataSourceManager.getRecommendSource().totalCount() ){
                  RecommendItemView({
                    item: DataSourceManager.getRecommendSource().getData(index + 1), ratio: 16/9,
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
              Flex().width(18).height(18)
              Flex() {
                if (index + 2 < DataSourceManager.getRecommendSource().totalCount() ){
                  RecommendItemView({
                    item: DataSourceManager.getRecommendSource().getData(index + 2), ratio: 16/9,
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
              Flex().width(18).height(18)
              Flex() {
                if (index + 3 < DataSourceManager.getRecommendSource().totalCount() ){
                  RecommendItemView({
                    item: DataSourceManager.getRecommendSource().getData(index + 3), ratio: 16/9,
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
            Flex().width('100%').height(6)
          }
        }
      }, (item: RecommendItem, index: number) => {
        // 配对布局键值（同 phone Recommend，4 列变体）：行首 ListItem 内容 =
        // 本卡 + 同行 3 个伙伴（getData(index+1..+3)）。仅以 bvid 作键时移除卡片后
        // LazyForEach 按原键复用旧节点导致配对错位/伙伴卡渲染成占位条，
        // 键中并入同行伙伴 bvid 后，配对关系一变键即变，强制该行重建
        if (index % 4 != 0) {
          return (item.bvid ?? '') + '|s';
        }
        let key: string = item.bvid ?? '';
        let source = DataSourceManager.getRecommendSource();
        for (let i: number = 1; i <= 3; i++) {
          if (index + i < source.totalCount()) {
            let partner: BaseVideo = source.getData(index + i);
            key += '|' + (partner == null ? 'end' : (partner.bvid ?? ''));
          } else {
            key += '|end';
          }
        }
        return key;
      })
    }
    .width('100%')
    .padding({ top: 18, left: 18, right: 18 })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    .contentEndOffset(SpatialLayout.TAB_BAR_INSET)
    .onScrollIndex((start, end) => {
      onListStatus(start == 0,
        end == DataSourceManager.getRecommendSource().totalCount() - 1)
    })
  }
}
