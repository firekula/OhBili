/**
 * 播放结束端屏面板：左侧固定“再次播放”，右侧相关推荐卡片横向滑动。
 * 横屏视频 1 行、竖屏视频 2 行（播放器过矮时降为 1 行）；卡片尺寸随面板高度自适应。
 */

import { BaseVideo } from '../../model/response/Response';
import { StringUtil } from '../../utils/StringUtil';
import { theme } from '../../theme/ThemeManager';

/** 竖屏视频显示 2 行所需的最小面板高度（vp）：2×260vp 宽卡片含标题约 170vp/行 */
const END_PANEL_ROWS_MIN_HEIGHT: number = 360;

@Component
export struct PlayerEndPanel {
  @Prop related: BaseVideo[] = [];
  @Prop aspRatio: number = 16 / 9;
  /** 全屏刘海侧安全区（vp），横屏全屏时重播列/列表避开摄像头挖孔 */
  @Prop cutoutPad: number = 0;
  onReplay: () => void = (): void => {
  };
  onSelect: (video: BaseVideo) => void = (video: BaseVideo): void => {
  };
  onToggleControls: () => void = (): void => {
  };
  @State private panelW: number = 0;
  @State private panelH: number = 0;

  private rows(): number {
    return this.aspRatio < 1 && this.panelH >= END_PANEL_ROWS_MIN_HEIGHT ? 2 : 1;
  }

  private replayColW(): number {
    return Math.min(Math.max(this.panelH * 0.16, 56), 96);
  }

  private replayIconSize(): number {
    return Math.min(Math.max(this.panelH * 0.16, 30), 48);
  }

  private cardW(): number {
    if (this.rows() === 2) {
      return Math.min(Math.max(this.panelW * 0.5, 150), 260);
    }
    return Math.min(Math.max(Math.min(this.panelH * 0.7, this.panelW * 0.45), 120), 300);
  }

  private titleSize(): number {
    return this.rows() === 2 ? 12 : 13;
  }

  private durationText(item: BaseVideo): string {
    let d: string | number = item.duration;
    if (typeof d === 'number') {
      return StringUtil.parseSecondToVideoDuration(d);
    }
    return `${d}`;
  }

  build() {
    Row() {
      Column({ space: 6 }) {
        Image($r('app.media.icon_replay'))
          .width(this.replayIconSize())
          .height(this.replayIconSize())
          .objectFit(ImageFit.Contain)
        Text('再次播放')
          .fontSize(this.rows() === 2 ? 12 : 11)
          .fontColor('#FFFFFF')
      }
      .width(this.replayColW())
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .hitTestBehavior(HitTestMode.Block)
      .onClick(() => {
        this.onReplay();
      })

      List({ space: 10 }) {
        ForEach(this.related, (item: BaseVideo) => {
          ListItem() {
            Column({ space: 4 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Image(item.pic ? item.pic : $r('app.media.bg_default_show'))
                  .width(this.cardW())
                  .aspectRatio(16 / 9)
                  .borderRadius(5)
                  .objectFit(ImageFit.Cover)
                Text(this.durationText(item))
                  .fontSize(10)
                  .fontColor('#FFFFFF')
                  .backgroundColor(theme.playerControlBg)
                  .borderRadius(2)
                  .padding({ left: 3, right: 3 })
                  .margin(5)
              }
              Text(item.title ?? '')
                .width(this.cardW())
                .fontSize(this.titleSize())
                .fontColor('#E8E8EA')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width(this.cardW())
            .onClick(() => {
              this.onSelect(item);
            })
          }
        }, (item: BaseVideo) => item.bvid ?? '')
      }
      .listDirection(Axis.Horizontal)
      .lanes(this.rows())
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      // BLOCK_HIERARCHY：列表自身及卡片子节点可点/可滑，但阻塞下层控制视图；
      // Block 会连子节点一起禁止命中（卡片将不可点），不能用
      .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
      .layoutWeight(1)
      .height('100%')
      .padding({ top: 10, bottom: 10, right: 10 })
      // 列表空白区域点击 → 切换控制栏显隐（保留端屏下唤出控制栏的通道）
      .onClick(() => {
        this.onToggleControls();
      })
    }
    .width('100%')
    .height('100%')
    .padding({ left: this.cutoutPad, right: this.cutoutPad })
    .backgroundColor('#CC000000')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_old: Area, area: Area) => {
      if (typeof area.width === 'number') {
        this.panelW = area.width;
      }
      if (typeof area.height === 'number') {
        this.panelH = area.height;
      }
    })
  }
}
