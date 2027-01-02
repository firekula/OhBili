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

import { PullToRefresh, PullToRefreshOpt, PullToRefreshConfigurator } from '../widget/PullToRefresh'

@Component
export struct HomePullToRefresh {
  @StorageLink("searchBarPosY") searchBarPosY: number = 0;
  @StorageLink("searchBarHeight") searchBarHeight: number = 0;
  private startPosY: number = 0;
  private startBarPosY: number = 0;
  /** 手势起始时列表是否在顶部（Down 时锁存，Move 中使用） */
  private mScrollerAtTop: boolean = true;
  /** 库的运行时开关：Down 时锁存，令"拉搜索栏"与"下拉刷新"一次手势内互斥 */
  private mRefreshOpt: PullToRefreshOpt = new PullToRefreshOpt();
  /**
   * 是否启用库内置的上拉加载更多。
   * 首页推荐/热门关闭之，改为滚动接近底部时静默预加载：
   * 库的上拉加载会在松手时 scrollEdge(Bottom) 造成跳动，且加载区可见。
   */
  enableBuiltInLoadMore: boolean = true;
  private mConfigurator: PullToRefreshConfigurator = new PullToRefreshConfigurator();

  @Link data: any;
  scroller: Scroller;
  @BuilderParam customList: (onItemClick: (item: any, index: number) => void,
                             onListStatus: (isListStart: boolean, isListEnd: boolean) => void) => void;
  mWidth?: Length = '100%';
  mHeight?: Length = '100%';
  onRefresh?: () => Promise<string> = () => {
    return new Promise<string>((resolve, reject) => {
      setTimeout(() => {
        resolve('刷新失败');
      }, 1000);
    });
  };
  onLoadMore?: () => Promise<string> = () => {
    return new Promise<string>((resolve, reject) => {
      setTimeout(() => {
        resolve('');
      }, 1000);
    });
  };

  @BuilderParam customRefresh?: () => void;
  @BuilderParam customLoad?: () => void;

  /** 手势起始时锁存：列表是否在顶部 + 本次手势是否允许下拉刷新 */
  private latchGestureState(): void {
    let atTop: boolean = false;
    try {
      let offset = this.scroller.currentOffset();
      atTop = offset == null || offset.yOffset <= 0;
    } catch (err) {
      atTop = false;
    }
    this.mScrollerAtTop = atTop;
    // B 站同款交互：搜索栏可见且列表在顶部时，本次下拉手势走刷新；
    // 搜索栏隐藏时本次下拉手势专职拉出搜索栏，禁止刷新，一次手势二者互斥
    this.mRefreshOpt.enableRefresh = this.searchBarPosY >= 0 && atTop;
  }

  aboutToAppear(): void {
    this.mConfigurator.setHasLoadMore(this.enableBuiltInLoadMore);
  }

  build() {
    PullToRefresh({
      data: $data,
      scroller: this.scroller,
      customList: this.customList,
      onRefresh: this.onRefresh,
      onLoadMore: this.onLoadMore,
      customLoad: this.customLoad,
      customRefresh: this.customRefresh,
      refreshOpt: this.mRefreshOpt,
      refreshConfigurator: this.mConfigurator,
    }).width(this.mWidth === undefined ? '100%' : this.mWidth)
      .height(this.mHeight === undefined ? '100%' : this.mHeight)
      .onTouch((event: TouchEvent) => {
      switch (event.type) {
        case TouchType.Down:
          this.startPosY = event.touches[0].y;
          this.startBarPosY = this.searchBarPosY;
          this.latchGestureState();
          break;
        case TouchType.Up:
          this.mRefreshOpt.enableRefresh = true;
          // 松手吸附终值：过半隐藏则收起、否则回弹显示；缓动动画由 Home 侧 offsetY 统一处理
          if (this.searchBarPosY < -(this.searchBarHeight / 2)) {
            this.searchBarPosY = -this.searchBarHeight;
          } else {
            this.searchBarPosY = 0;
          }
          break;
        case TouchType.Move:
          let offsetY = (event.touches[0].y - this.startPosY) / 2;
          if (this.startBarPosY == 0 && offsetY < -10) {
            this.searchBarPosY = offsetY;
          } else if (this.startBarPosY < 0 && offsetY > 10) {
            // 列表中部/底部下拉也拉出搜索栏：不再要求先滚回顶部；
            // 阈值约定与顶部下拉一致，超过后按拖动距离跟手
            this.searchBarPosY = this.startBarPosY + offsetY;
          }
          // 同一手势内搜索栏被上滑隐藏过（先上滑再折返下拉）：立即关闭库的刷新开关，
          // 否则即使列表未回顶，折返下拉仍会被库判为刷新拉动，松手触发刷新或取消时内容跳动
          if (this.searchBarPosY < 0) {
            this.mRefreshOpt.enableRefresh = false;
          }
          break;
      }
    })
  }
}