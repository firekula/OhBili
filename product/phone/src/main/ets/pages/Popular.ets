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

import { ApiManager } from '@ohos/common';
import { PopularItem } from '@ohos/common';
import { HomePullToRefresh } from '@ohos/common';
import { HomeQuickActionBridge } from '@ohos/common';
import { DataSourceManager } from '@ohos/common';
import { PopularItemView } from '@ohos/common';
import { theme } from '@ohos/common';

@Component
export struct PopularView {
  private scroller: Scroller = new Scroller();
  @State data: any[] = [];
  @State pn: number = 1;

  aboutToAppear(): void {
    // 登记首页右下角快捷操作：返回顶部 / 首屏刷新（点击时经桥取用）
    HomeQuickActionBridge.get().registerPopular(this.scroller, () => {
      this.refreshFirstPage(() => {
      });
    });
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
        // 可选项，下拉刷新回调
        onRefresh: () => {
          return new Promise<string>((resolve, reject) => {
            this.refreshFirstPage(() => {
              resolve('');
            });
          });
        },
        // 可选项，上拉加载更多回调
        onLoadMore: () => {
          return new Promise<string>((resolve, reject) => {
            this.pn++;
            ApiManager.getInstance().requestPopular(this.pn).then((resp: boolean) => {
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
    .backgroundColor(theme.surface)
  }

  /** 首屏刷新：热门回到第 1 页，完成后回顶 */
  private refreshFirstPage(done: () => void): void {
    this.pn = 1;
    ApiManager.getInstance().requestPopular(this.pn).then((resp: boolean) => {
      this.scrollToTopAfterRefresh();
      done();
    }).catch(() => {
      done();
    });
  }

  /** 刷新后列表回到顶部（与手势刷新位置一致） */
  private scrollToTopAfterRefresh(): void {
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

  @Builder
  private getListView(_, onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {
    List({ scroller: this.scroller }) {
      LazyForEach(DataSourceManager.getPopularSource(), (item: PopularItem, index: number) => {
        ListItem() {
          PopularItemView({ item: item })
        }
      }, item => item.bvid)
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 16 })
    .divider({ strokeWidth: 1, color: theme.divider })
    .edgeEffect(EdgeEffect.None)
    .scrollBar(BarState.Off)
    .onScrollIndex((start, end) => {
      onListStatus(start == 0,
        end == DataSourceManager.getPopularSource().totalCount() - 1)
    })
  }
}
