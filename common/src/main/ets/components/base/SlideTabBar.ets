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

/**
 * 分栏滑动指示器标签栏：标题行 + 底部滑动下划线。
 * 下划线统一经 updateIndicator 定位：跟手进度（swipeProgress）逐帧直接落位，
 * 切换动画目标（pendingIndex）与选中变化（currentIndex）经 animateTo({duration: 250, curve: Curve.Friction})
 * 平滑滑动；标题行宽度经 onAreaChange 缓存为 barWidth。
 */
import { theme } from '../../theme/ThemeManager';

@Component
export struct SlideTabBar {
  /** 标题（@Prop 以便父组件更新标题内容（如评论数）时同步刷新） */
  @Prop tabTitles: (string | Resource)[] = [];
  /** 选中下标，与父组件双向同步 */
  @Link @Watch('onIndexChanged') currentIndex: number;
  /** 选中色（含下划线），未传时用主题 brandPrimary（渲染期取值，切皮肤即时变色） */
  activeColor?: string;
  /** 行高（vp） */
  barHeightVp: number = 40;
  /** 标题字号 */
  titleFontSize: number = 16;
  /** 容器宽度（百分比字符串） */
  barWidthPercent: string = '100%';
  /** 下划线 X 偏移（vp），由 animateTo 驱动 */
  @State indicatorX: number = 0;
  /** 标题行宽度（vp），onAreaChange 缓存 */
  @State barWidth: number = 0;
  /** 跟手进度（槽位单位，+0.5=向下一分栏移半槽）：非 0 时下划线不经动画直接定位 */
  @Prop @Watch('onSwipeProgressUpdated') swipeProgress: number = 0;
  /** 切换动画（松手吸附/取消回弹）进行中的目标下标：>=0 时下划线动画前往该槽、标题高亮跟随；-1=无 */
  @Prop @Watch('onPendingIndexUpdated') pendingIndex: number = -1;

  /** 选中色：调用方显式传入时用传入值，否则取主题 brandPrimary（跟随皮肤主色） */
  private resolvedActiveColor(): string {
    return this.activeColor ?? theme.brandPrimary;
  }

  /** 标题高亮下标：切换动画进行中跟随目标，否则当前分栏 */
  private highlightIndex(): number {
    return this.pendingIndex >= 0 ? this.pendingIndex : this.currentIndex;
  }

  /** 统一指示器定位：animated=true 经 animateTo（吸附/回弹），false 直接落位（跟手逐帧） */
  private updateIndicator(animated: boolean): void {
    if (this.tabTitles.length <= 0 || this.barWidth <= 0) {
      this.indicatorX = 0;
      return;
    }
    const slot: number = this.barWidth / this.tabTitles.length;
    let targetX: number;
    if (this.pendingIndex >= 0) {
      targetX = this.pendingIndex * slot;
    } else if (this.swipeProgress !== 0) {
      targetX = (this.currentIndex + this.swipeProgress) * slot;
    } else {
      targetX = this.currentIndex * slot;
    }
    // 边界钳制：Tabs 边缘默认弹簧回弹（EdgeEffect.Spring）时跟手进度越界
    // （首分栏右滑为负/末分栏左滑超末槽），下划线不得越出首末标签槽位
    const maxIndicatorX: number = (this.tabTitles.length - 1) * slot;
    if (targetX < 0) {
      targetX = 0;
    } else if (targetX > maxIndicatorX) {
      targetX = maxIndicatorX;
    }
    if (animated) {
      this.getUIContext().animateTo({
        duration: 250,
        curve: Curve.Friction
      }, () => {
        this.indicatorX = targetX;
      });
    } else {
      this.indicatorX = targetX;
    }
  }

  onSwipeProgressUpdated(propName: string): void {
    this.updateIndicator(false);
  }

  onPendingIndexUpdated(propName: string): void {
    this.updateIndicator(true);
  }

  onIndexChanged(propName: string): void {
    this.updateIndicator(true);
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        Row() {
          ForEach(this.tabTitles, (title: string | Resource, index: number) => {
            Column() {
              Text(title)
                .fontSize(this.titleFontSize)
                .fontColor(this.highlightIndex() === index ? this.resolvedActiveColor() : theme.tabInactive)
                // 选中再加字重区分：浅色模式下仅靠主色与背景的亮度差不易一眼分辨
                .fontWeight(this.highlightIndex() === index ? FontWeight.Medium : FontWeight.Normal)
                .maxLines(1)
            }
            .layoutWeight(1)
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              if (this.currentIndex !== index) {
                this.currentIndex = index;
              }
            })
          }, (title: string | Resource, index: number): string => index.toString() + JSON.stringify(title))
        }
        .width('100%')
        .height('100%')

        if (this.tabTitles.length > 0) {
          Row()
            .height(3)
            .width((100 / this.tabTitles.length) + '%')
            .backgroundColor(this.resolvedActiveColor())
            .translate({ x: this.indicatorX })
        }
      }
      .width('100%')
      .height(this.barHeightVp)
      .onAreaChange((oldArea: Area, newArea: Area) => {
        const newWidth: Length = newArea.width;
        if (typeof newWidth === 'number') {
          this.barWidth = newWidth;
          // 初次布局/尺寸变化时直接落位（不经 animateTo，统一走 updateIndicator 定位）
          this.updateIndicator(false);
        }
      })
    }
    .width(this.barWidthPercent)
    // 1vp 分隔线：浅色模式下页面底与标签栏底色接近，0.5vp 几乎看不出边界
    .border({ width: { bottom: 1 }, color: theme.border })
  }
}
