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
 * 下划线由 @Watch 监听 currentIndex 变化，经 animateTo({duration: 250, curve: Curve.Friction})
 * 平滑滑动到选中分栏下方；标题行宽度经 onAreaChange 缓存为 barWidth。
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

  calcIndicatorX(): number {
    if (this.tabTitles.length <= 0 || this.barWidth <= 0) {
      return 0;
    }
    return this.currentIndex * (this.barWidth / this.tabTitles.length);
  }

  /** 选中色：调用方显式传入时用传入值，否则取主题 brandPrimary（跟随皮肤主色） */
  private resolvedActiveColor(): string {
    return this.activeColor ?? theme.brandPrimary;
  }

  onIndexChanged(propName: string): void {
    this.getUIContext().animateTo({
      duration: 250,
      curve: Curve.Friction
    }, () => {
      this.indicatorX = this.calcIndicatorX();
    });
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        Row() {
          ForEach(this.tabTitles, (title: string | Resource, index: number) => {
            Column() {
              Text(title)
                .fontSize(this.titleFontSize)
                .fontColor(this.currentIndex === index ? this.resolvedActiveColor() : theme.tabInactive)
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
            .height(2)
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
          // 初次布局/尺寸变化时直接落位（不经 animateTo），避免下划线停留在错误位置
          this.indicatorX = this.calcIndicatorX();
        }
      })
    }
    .width(this.barWidthPercent)
    .border({ width: { bottom: 0.5 }, color: theme.border })
  }
}
