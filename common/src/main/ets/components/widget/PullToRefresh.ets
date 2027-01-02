/*
 * Copyright (C) 2022 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { PullToRefreshConfigurator, PullToRefreshOpt } from './PullToRefreshConfigurator'

export { PullToRefreshConfigurator, PullToRefreshOpt }

const IS_FREE = 0;
const IS_PULL_DOWN_1 = 11;
const IS_PULL_DOWN_2 = 12;
const IS_REFRESHING = 2;
const IS_REFRESHED = 3;
const IS_PULL_UP_1 = 41;
const IS_PULL_UP_2 = 42;
const IS_LOADING = 5;

/**
 * 下拉刷新/上拉加载容器（源自 @ohos/pulltorefresh，本地源码副本）。
 *
 * 相对原库的修复：下拉刷新的"进入/持续"条件必须每次手势更新都校验
 * "列表真正回顶（yOffset==0）且允许刷新"。原库仅在进入时校验一次，
 * 且把 isListStart（首个可见项为 0，但列表可能仍滚动了半屏）当作回顶，
 * 并在进入 IS_PULL_DOWN 后不再校验任何位置条件。结果：同一次手势内
 * 先上滑再折返下拉时，即使列表尚未回顶，折返段也会持续累计刷新位移，
 * 松手即触发刷新或被判定为下拉拉动。
 */
@Component
export struct PullToRefresh {
  @Link data: unknown;
  scroller: Scroller;
  @BuilderParam customList: (onItemClick: (item: any, index: number) => void,
                             onListStatus: (isListStart: boolean, isListEnd: boolean) => void) => void;
  refreshConfigurator?: PullToRefreshConfigurator;
  mWidth?: Length = '100%';
  mHeight?: Length = '100%';
  onItemClick?: (item: any, index: number) => void = () => {
  }
  refreshOpt: PullToRefreshOpt = new PullToRefreshOpt();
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
  // 自定义下拉动画
  @BuilderParam customRefresh?: () => void;
  onAnimPullDown?: (value?: number, width?: number, height?: number) => void;
  onAnimRefreshing?: (value?: number, width?: number, height?: number) => void;
  // 自定义上拉动画
  @BuilderParam customLoad?: () => void;
  onAnimPullUp?: (value?: number, width?: number, height?: number) => void;
  onAnimLoading?: (value?: number, width?: number, height?: number) => void;
  //-----------------------------以下为组件内自用属性-----------------------------//
  @State private mHeightNumber?: number = 0;
  @State private trYTop?: number = 0;
  @State private trYBottom?: number = 0;
  @State private state?: number = IS_FREE;
  @State private refreshText?: string = '';
  @State private loadText?: string = '';
  @State private angle1?: number = 0;
  @State private angle2?: number = 0;
  private mWidthNumber?: number = 0;
  private touchYOld?: number = 0;
  private touchYNew?: number = 0;
  private listOffsetOld?: number = 0;
  private listOffsetNew?: number = 0;
  private canvasSetting?: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasRefresh?: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.canvasSetting);
  private value?: number = 0;
  private timer?: number;
  private refreshRingOx?: number = 0;
  private refreshRingOy?: number = 0;
  private refreshRingRadius?: number = 0;
  private refreshPoint1x?: number = 0;
  private refreshPoint1y?: number = 0;
  private refreshPoint2x?: number = 0;
  private refreshPoint2y?: number = 0;
  private panOption: PanGestureOptions = new PanGestureOptions({ direction: PanDirection.Up | PanDirection.Down })
  private isListEnd: boolean = true;
  private isListStart: boolean = false;
  private onListStatus?: (isListStart: boolean, isListEnd: boolean) => void =
    (isListStart, isListEnd) => {
      this.isListStart = isListStart;
      this.isListEnd = isListEnd;
    }

  aboutToAppear() {
    if (!this.refreshConfigurator) {
      this.refreshConfigurator = new PullToRefreshConfigurator();
    }
  }

  private initCanvas(): void {
    if (this.refreshRingOx == 0) {
      this.canvasRefresh.strokeStyle = this.refreshConfigurator.getRefreshColor();
      this.canvasRefresh.fillStyle = this.refreshConfigurator.getRefreshColor();
      this.canvasRefresh.lineWidth = this.refreshConfigurator.getRefreshHeight() / 60 + 1;
      this.refreshRingOx = this.refreshConfigurator.getRefreshWidth() / 2; // 圆心x坐标
      this.refreshRingOy = this.refreshConfigurator.getRefreshHeight() / 2; // 圆心y坐标
      this.refreshRingRadius = this.refreshConfigurator.getRefreshHeight() / 4; // 半径
      this.refreshPoint1x = this.refreshRingOx + this.refreshRingRadius * Math.cos(Math.PI * 150 / 180);
      this.refreshPoint1y = this.refreshRingOy + this.refreshRingRadius * Math.sin(Math.PI * 150 / 180);
      this.refreshPoint2x = this.refreshRingOx + this.refreshRingRadius * Math.cos(Math.PI * -30 / 180);
      this.refreshPoint2y = this.refreshRingOy + this.refreshRingRadius * Math.sin(Math.PI * -30 / 180);
    }
  }

  build() {
    Column() {
      // 下拉刷新动画部分
      Stack() {
        this.headerUI()
      }
      .width('100%')
      .height(this.trYTop)
      .backgroundColor(this.refreshConfigurator.getRefreshBackgroundColor())
      // 主体列表部分
      Column() {
        this.customList(this.onItemClick, this.onListStatus)
      }
      .width('100%')
      .height(this.mHeightNumber - this.trYTop + this.trYBottom)
      // 上拉加载动画部分
      Stack() {
        this.footerUI()
      }
      .width('100%')
      .height(-this.trYBottom)
      .backgroundColor(this.refreshConfigurator.getLoadBackgroundColor())
    }
    .width(this.mWidth === undefined ? '100%' : this.mWidth)
    .height(this.mHeight === undefined ? '100%' : this.mHeight)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      this.mWidthNumber = Math.round(newValue.width as number);
      this.mHeightNumber = Math.round(newValue.height as number);
    })
    .parallelGesture(
      PanGesture(this.panOption)
        .onActionStart((event: GestureEvent) => {
          this.touchYOld = event.offsetY;
        })
        .onActionUpdate((event: GestureEvent) => {
          this.onActionUpdate(event);
        })
        .onActionEnd(() => {
          this.onActionEnd();
        })
    )
  }

  @Builder
  private headerUI() {
    if (this.customRefresh) {
      Column() {
        this.customRefresh()
      }
      .width('100%')
      .height('100%')
    } else {
      Stack() {
        Text(this.refreshText)
          .textAlign(TextAlign.Center)
          .fontColor(this.refreshConfigurator.getRefreshTextColor())
          .fontSize(this.refreshConfigurator.getRefreshTextSize())
        Stack() {
          Canvas(this.canvasRefresh)
            .width('100%')
            .height('100%')
            .onReady(() => {
              this.initCanvas();
            })
            .visibility(this.state == IS_PULL_DOWN_2 ? Visibility.Visible : Visibility.Hidden)
          LoadingProgress()
            .width(this.refreshConfigurator.getRefreshHeight())
            .height(this.refreshConfigurator.getRefreshHeight())
            .color(this.refreshConfigurator.getRefreshColor())
            .visibility(this.state == IS_REFRESHING ? Visibility.Visible : Visibility.Hidden)
        }
        .width(this.refreshConfigurator.getRefreshWidth())
        .height(this.refreshConfigurator.getRefreshHeight())
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private footerUI() {
    if (this.customLoad) {
      Column() {
        this.customLoad()
      }
      .width('100%')
      .height('100%')
    } else {
      Row() {
        Stack() {
          Image($r('app.media.ptr_icon_up'))
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
            .visibility(this.state == IS_PULL_UP_2 ? Visibility.Visible : Visibility.Hidden)
            .rotate({
              z: 1,
              angle: this.angle1
            })
          Image($r('app.media.ptr_icon_load'))
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
            .visibility(this.state == IS_LOADING ? Visibility.Visible : Visibility.Hidden)
            .rotate({
              z: 1,
              angle: this.angle2
            })
        }
        .width(this.refreshConfigurator.getLoadImgHeight())
        .height(this.refreshConfigurator.getLoadImgHeight())

        Text(this.loadText)
          .height('100%')
          .textAlign(TextAlign.Center)
          .margin({ left: 8 })
          .fontColor(this.refreshConfigurator.getLoadTextColor())
          .fontSize(this.refreshConfigurator.getLoadTextSize())
      }
      .height('100%')
    }
  }

  private onActionUpdate(event: GestureEvent): void {
    if (this.state == IS_FREE ||
    this.state == IS_PULL_DOWN_1 || this.state == IS_PULL_DOWN_2 ||
    this.state == IS_PULL_UP_1 || this.state == IS_PULL_UP_2) {
      if (!this.scroller.currentOffset()) {
        return;
      }
      this.touchYNew = event.offsetY;

      // 当前手势是否下拉
      let distanceY: number = this.touchYNew - this.touchYOld;
      let isPullAction: boolean = distanceY > 0;

      let scrollerOffsetY: number = Math.round(this.scroller.currentOffset().yOffset);

      // 修复点：仅在列表真正回顶（yOffset==0）且允许刷新时才可进入/继续下拉刷新。
      // - 去掉原库的 isListStart 短路（首个可见项为 0 但列表可能仍滚动了半屏，
      //   会被误判为已回顶）；
      // - 下拉态中每次更新重新校验：条件不再满足（列表离开顶部或刷新被外部禁用，
      //   例如"先上滑后折返"时列表尚未回顶）立即退出下拉态并清零位移，
      //   不再让进入下拉后的手势无条件累计刷新位移。
      let canPullDown: boolean = scrollerOffsetY == 0 && this.refreshOpt.enableRefresh;
      if ((this.state == IS_PULL_DOWN_1 || this.state == IS_PULL_DOWN_2) && !canPullDown) {
        this.trYTop = 0;
        this.state = IS_FREE;
      }
      if ((this.state == IS_FREE && canPullDown && isPullAction) ||
      this.state == IS_PULL_DOWN_1 || this.state == IS_PULL_DOWN_2) { // 处于下拉状态中
        if (this.refreshConfigurator.getHasRefresh()) {
          // 获取最新位移距离
          let trY: number = this.touchYNew - this.touchYOld;
          // 计算当前需要位移的总距离
          this.trYTop = this.getTranslateYOfRefresh(trY);
          if (this.trYTop < this.refreshConfigurator.getRefreshHeight()) {
            this.state = IS_PULL_DOWN_1;
          } else {
            this.state = IS_PULL_DOWN_2;
          }
          // 如果没有自定义刷新动画，就执行内置动画下拉时的逻辑
          if (!this.customRefresh) {
            this.drawRefreshView(this.trYTop / this.refreshConfigurator.getMaxTranslate());
          }
          // 如果有下拉中动画回调，就执行下拉中动画回调
          if (this.onAnimPullDown) {
            this.onAnimPullDown(this.trYTop / this.refreshConfigurator.getMaxTranslate(), this.mWidthNumber, this.trYTop);
          }
        }
      } else if (this.refreshConfigurator.getHasLoadMore()) {
        this.listOffsetNew = scrollerOffsetY;
        let scrollerHeight: number = this.mHeightNumber - this.trYTop;
        // 列表处于底部位置且上滑时，2.已上滑时
        if ((this.state == IS_FREE && this.listOffsetOld == this.listOffsetNew && this.listOffsetOld != 0 &&
        this.touchYNew < this.touchYOld && this.isListEnd && this.refreshOpt.enableLoadMore) ||
        this.state == IS_PULL_UP_1 || this.state == IS_PULL_UP_2) {
          // 获取最新的位移距离
          let trY: number = this.touchYNew - this.touchYOld;
          // 计算当前需要位移的总距离
          this.trYBottom = this.getTranslateYOfLoadMore(trY);
          if (this.trYBottom > -this.refreshConfigurator.getLoadImgHeight()) {
            this.state = IS_PULL_UP_1;
          } else {
            this.state = IS_PULL_UP_2;
          }
          // 如果没有自定义加载更多动画，就执行内置动画上拉时的逻辑
          if (!this.customLoad) {
            this.drawLoadView(true, -this.trYBottom / this.refreshConfigurator.getMaxTranslate());
          }
          // 如果有上拉动画回调，就执行上拉中动画回调
          if (this.onAnimPullUp) {
            this.onAnimPullUp(-this.trYBottom / this.refreshConfigurator.getMaxTranslate(), this.mWidthNumber, -this.trYBottom);
          }
        }
        this.listOffsetOld = this.listOffsetNew;
      }
      this.touchYOld = this.touchYNew;
    }
  }

  private onActionEnd(): void {
    if (this.refreshConfigurator.getListIsPlacement()) {
      if (this.state == IS_PULL_DOWN_1 || this.state == IS_PULL_DOWN_2) {
        // 让列表归位到顶部
        this.scroller.scrollEdge(Edge.Top);
      } else if (this.state == IS_PULL_UP_1 || this.state == IS_PULL_UP_2) {
        // 让列表归位到底部
        this.scroller.scrollEdge(Edge.Bottom);
      }
    }
    if (this.trYTop > 0) { // 下拉结束
      if (this.state == IS_FREE || this.state == IS_PULL_DOWN_1 || this.state == IS_PULL_DOWN_2) {
        if (this.trYTop / this.refreshConfigurator.getMaxTranslate() < 0.75) {
          this.closeRefresh();
        } else {
          this.state = IS_REFRESHING;
          this.trYTop = this.refreshConfigurator.getMaxTranslate() * 0.75;
          clearInterval(this.timer);
          this.timer = setInterval(() => {
            if (this.value >= 1) {
              this.value -= 1;
            } else {
              this.value += 10 / this.refreshConfigurator.getRefreshAnimDuration();
            }
            // 保留3位小数
            this.value = Math.round(this.value * 1000) / 1000;
            // 刷新中动画采用系统组件，因此不用自己去执行动画
            // 如果有刷新中动画回调，就执行刷新中动画回调
            if (this.onAnimRefreshing) {
              this.onAnimRefreshing(this.value, this.mWidthNumber, this.trYTop);
            }
          }, 10);
          this.onRefresh().then((refreshText) => {
            if (refreshText.length == 0) {
              this.closeRefresh();
            } else {
              this.state = IS_REFRESHED;
              if (!this.customRefresh) {
                this.refreshText = refreshText;
              }
              setTimeout(() => {
                this.closeRefresh();
              }, 1000);
            }
          });
        }
      }
    } else if (this.trYBottom < 0) { // 上拉结束
      if (this.state == IS_FREE || this.state == IS_PULL_UP_1 || this.state == IS_PULL_UP_2) {
        if (-this.trYBottom / this.refreshConfigurator.getMaxTranslate() < 0.75) {
          this.closeLoad();
        } else {
          this.state = IS_LOADING;
          this.trYBottom = -this.refreshConfigurator.getMaxTranslate() * 0.75;
          clearInterval(this.timer);
          this.timer = setInterval(() => {
            if (this.value >= 1) {
              this.value -= 1;
            } else {
              this.value += 0.01;
            }
            // 保留2位小数
            this.value = Math.round(this.value * 100) / 100;
            // 如果没有自定义加载中动画，就执行内置加载中动画
            if (!this.customLoad) {
              this.drawLoadView(false, this.value);
            }
            // 如果有加载中动画回调，就执行加载中动画回调
            if (this.onAnimLoading) {
              this.onAnimLoading(this.value, this.mWidthNumber, -this.trYBottom);
            }
          }, 10);
          this.onLoadMore().then((loadText) => {
            this.closeLoad();
          });
        }
      }
    } else {
      this.state = IS_FREE;
    }
  }

  private getTranslateYOfRefresh(newTranslateY: number): number {
    let maxTranslateY: number = this.refreshConfigurator.getMaxTranslate();
    let sensitivity: number = this.refreshConfigurator.getSensitivity();
    // 阻尼值计算
    if (this.trYTop / maxTranslateY < 0.2) {
      newTranslateY = newTranslateY * 1 * sensitivity;
    } else if (this.trYTop / maxTranslateY < 0.4) {
      newTranslateY = newTranslateY * 0.8 * sensitivity;
    } else if (this.trYTop / maxTranslateY < 0.6) {
      newTranslateY = newTranslateY * 0.6 * sensitivity;
    } else if (this.trYTop / maxTranslateY < 0.8) {
      newTranslateY = newTranslateY * 0.4 * sensitivity;
    } else {
      newTranslateY = newTranslateY * 0.2 * sensitivity;
    }
    // 下拉值计算
    if (this.trYTop + newTranslateY > maxTranslateY) {
      return maxTranslateY;
    } else if (this.trYTop + newTranslateY < 0) {
      return 0;
    } else {
      return this.trYTop + newTranslateY;
    }
  }

  private getTranslateYOfLoadMore(newTranslateY: number): number {
    let maxTranslateY: number = this.refreshConfigurator.getMaxTranslate();
    let sensitivity: number = this.refreshConfigurator.getSensitivity();
    // 阻尼值计算
    if (this.trYBottom / maxTranslateY > -0.2) {
      newTranslateY = newTranslateY * 1 * sensitivity;
    } else if (this.trYBottom / maxTranslateY > -0.4) {
      newTranslateY = newTranslateY * 0.8 * sensitivity;
    } else if (this.trYBottom / maxTranslateY > -0.6) {
      newTranslateY = newTranslateY * 0.6 * sensitivity;
    } else if (this.trYBottom / maxTranslateY > -0.8) {
      newTranslateY = newTranslateY * 0.4 * sensitivity;
    } else {
      newTranslateY = newTranslateY * 0.2 * sensitivity;
    }
    // 下拉值计算
    if (this.trYBottom + newTranslateY < -maxTranslateY) {
      return -maxTranslateY;
    } else if (this.trYBottom + newTranslateY > 0) {
      return 0;
    } else {
      return this.trYBottom + newTranslateY;
    }
  }

  private drawRefreshView(value: number): void {
    if (this.trYTop >= this.refreshConfigurator.getRefreshHeight()) {
      this.canvasRefresh.clearRect(0, 0, this.refreshConfigurator.getRefreshWidth(), this.refreshConfigurator.getRefreshHeight());
      // 绘制圆环
      this.canvasRefresh.beginPath();
      this.canvasRefresh.arc(this.refreshRingOx, this.refreshRingOy, this.refreshRingRadius, 0, Math.PI * 2);
      this.canvasRefresh.stroke();
      // 绘制卫星
      value = value > 0.75 ? 0.75 : value;
      this.canvasRefresh.beginPath();
      this.canvasRefresh.arc(
        value * (this.refreshPoint2x - this.refreshPoint1x) + this.refreshPoint1x,
        value * (this.refreshPoint2y - this.refreshPoint1y) + this.refreshPoint1y,
        this.refreshConfigurator.getRefreshHeight() / 20 + 1, 0, Math.PI * 2);
      this.canvasRefresh.fill();
    }
  }

  private drawLoadView(isPullUp: boolean, value: number): void {
    if (isPullUp) {
      if (this.trYBottom <= -this.refreshConfigurator.getLoadImgHeight()) {
        if (value < 0.75) {
          this.angle1 = 0;
          this.loadText = this.refreshConfigurator.getLoadTextPullUp1();
        } else {
          this.angle1 = 180;
          this.loadText = this.refreshConfigurator.getLoadTextPullUp2();
        }
      } else {
        this.loadText = '';
      }
    } else {
      this.angle2 = value * 360;
      this.loadText = this.refreshConfigurator.getLoadTextLoading();
    }
  }

  public closeRefresh(): void {
    clearInterval(this.timer);
    animateTo({ duration: this.refreshConfigurator.getAnimDuration() }, () => {
      this.trYTop = 0;
    });
    setTimeout(() => {
      this.state = IS_FREE;
      this.refreshText = '';
    }, this.refreshConfigurator.getAnimDuration());
  }

  public closeLoad(): void {
    clearInterval(this.timer);
    animateTo({ duration: this.refreshConfigurator.getAnimDuration() }, () => {
      this.trYBottom = 0;
    });
    this.state = IS_FREE;
    this.loadText = '';
  }
}
