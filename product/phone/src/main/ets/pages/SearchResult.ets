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
import { SearchBar } from '@ohos/common';
import { SearchVideo, SearchVideoToBaseVideo } from '@ohos/common';
import { HomePullToRefresh } from '@ohos/common';
import { DataSourceManager } from '@ohos/common';
import { PopularItemView } from '@ohos/common';
import { ApiManager } from '@ohos/common';
import { BLog } from '@ohos/common';
import { theme } from '@ohos/common';

@Entry
@Component
struct SearchResultPage {
  /** 沉浸式避让：状态栏高度（vp），PhoneAbility 启动写入并随 avoidAreaChange 更新 */
  @StorageProp('ohBiliStatusBarPad') statusBarPad: number = 0;
  /** 沉浸式避让：导航条/三键栏高度（vp） */
  @StorageProp('ohBiliNavBarPad') navBarPad: number = 0;
  @State data: SearchVideo[] = [];
  private keyword: string = router.getParams()['keyword'];
  private scroller: Scroller = new Scroller();
  @State pn: number = 1;
  @State isLoading: boolean = false;
  @State isRateLimited: boolean = false;

  aboutToAppear() {
    BLog.i("SearchResultPage keyword:" + this.keyword);
    this.isLoading = true;
    ApiManager.getInstance().requestSearch(this.keyword, this.pn).then(result => {
      this.isLoading = false;
      this.updateSearchStatus();
    }).catch(() => {
      BLog.e("SearchResultPage search rejected, show status instead of infinite loading");
      this.isLoading = false;
      this.updateSearchStatus();
    })
  }

  aboutToDisappear() {
    DataSourceManager.getSearchSource().setData([]);
  }

  /**
   * 请求结束后同步风控状态（ApiManager.lastSearchBlocked 由 requestSearch 维护），
   * 供空态区分"无结果"与"请求过于频繁"。
   */
  private updateSearchStatus() {
    this.isRateLimited = ApiManager.getInstance().lastSearchBlocked;
  }

  build() {
    Column() {
      SearchBar({keyword: this.keyword})

      if (this.isLoading) {
        Text('数据加载中···')
          .width('100%').layoutWeight(1)
          .fontSize(14).textAlign(TextAlign.Center)
      } else {
        HomePullToRefresh({
          // 必传项，列表组件所绑定的数据
          data: $data,
          // 必传项，需绑定传入主体布局内的列表或宫格组件
          scroller: this.scroller,
          // 必传项，自定义主体布局，内部有列表或宫格组件
          // 注意：@Builder 按引用传给子组件 @BuilderParam 后，构建器内 this 指向子组件，
          // this.isRateLimited 会读到 undefined；用箭头函数包裹转发使 this 保持为本组件
          customList: (onItemClick: (item: Object, index: number) => void,
                       onListStatus: (isListStart: boolean, isListEnd: boolean) => void): void => {
            this.getListView(onListStatus);
          },
          // 可选项，下拉刷新回调
          onRefresh: () => {
            return new Promise<string>((resolve, reject) => {
              this.pn = 1;
              ApiManager.getInstance().requestSearch(this.keyword, this.pn).then((videos: boolean) => {
                this.updateSearchStatus();
                resolve('');
              }).catch(() => {
                BLog.e("SearchResultPage onRefresh rejected");
                this.updateSearchStatus();
                resolve('');
              });
            });
          },
          // 可选项，上拉加载更多回调
          onLoadMore: () => {
            return new Promise<string>((resolve, reject) => {
              this.pn++;
              ApiManager.getInstance().requestSearch(this.keyword, this.pn).then((videos: boolean) => {
                this.updateSearchStatus();
                resolve('');
              }).catch(() => {
                BLog.e("SearchResultPage onLoadMore rejected");
                this.updateSearchStatus();
                resolve('');
              });
            });
          },
          customLoad: null,
          customRefresh: null,
        }).layoutWeight(1)
      }
    }
    .padding({ top: this.statusBarPad, bottom: this.navBarPad })
  }

  @Builder
  private getListView(onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {
    List({ scroller: this.scroller }) {
      if (DataSourceManager.getSearchSource().totalCount() == 0) {
        // 空态/风控区分提示，替代空白列表（保留下拉刷新可重试）
        ListItem() {
          Column({ space: 8 }) {
            Text(this.isRateLimited ? '请求过于频繁，请稍后再试' : '无结果')
              .fontSize(15)
              .fontColor(theme.textTertiary)
            Text('下拉刷新重试')
              .fontSize(12)
              .fontColor(theme.placeholder)
          }
          .width('100%')
          .height(240)
          .justifyContent(FlexAlign.Center)
        }
      }
      LazyForEach(DataSourceManager.getSearchSource(), (item: SearchVideo, index: number) => {
        ListItem() {
          PopularItemView({ item: SearchVideoToBaseVideo(item) })
        }
      }, item => item.bvid)
    }
    .backgroundColor(theme.surface)
    .width('100%')
    .padding({ left: 16, right: 16 })
    .divider({ strokeWidth: 1, color: theme.divider })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    // 列表首尾状态回传 HomePullToRefresh：缺失时其内部 isListEnd 恒为 true，
    // 慢速滑动两帧偏移相同即误判触底触发加载更多并 scrollEdge(Bottom) 跳到列表底部
    .onScrollIndex((start: number, end: number) => {
      onListStatus(start == 0,
        end == DataSourceManager.getSearchSource().totalCount() - 1)
    })
  }

}