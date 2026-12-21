import { BaseDanmaku, SpannedCacheStuffer } from '@ohos/danmakuflamemaster';

export class DanmakuCacheStuffer extends SpannedCacheStuffer {
  /** 实时候率：当前字号 / 解析期字号 */
  public textScale: number = 1.0;
  /** 描边宽度（vp） */
  public strokeWidth: number = 2.0;
  /** 弹幕不透明度（0-1） */
  public opacity: number = 1.0;

  public drawStroke(danmaku: BaseDanmaku, lineText: string, canvas: CanvasRenderingContext2D,
    left: number, top: number, paint: Object): void {
    if (danmaku.obj != null || this.strokeWidth <= 0 || danmaku.textShadowColor === 0) {
      return;
    }
    let text: string = lineText != null ? lineText : danmaku.text;
    if (text == null || text.length === 0) {
      return;
    }
    let fontPx: number = danmaku.textSize * this.textScale;
    if (!(fontPx > 0)) {
      return;
    }
    let alpha: number = this.opacity;
    if (danmaku.getType() === BaseDanmaku.TYPE_SPECIAL) {
      alpha = danmaku.getAlpha() / 255;
    }
    if (alpha <= 0) {
      return;
    }
    // 自定义描边发生在库内填充之前，先清掉上一帧可能残留的阴影状态，
    // 避免投影切回描边时首帧带一次模糊光晕
    canvas.shadowBlur = 0;
    canvas.shadowOffsetX = 0;
    canvas.shadowOffsetY = 0;
    canvas.font = fontPx + 'px sans-serif';
    canvas.lineWidth = this.strokeWidth;
    canvas.lineJoin = 'round';
    canvas.strokeStyle = DanmakuCacheStuffer.colorString(danmaku.textShadowColor);
    canvas.globalAlpha = alpha;
    canvas.strokeText(text, left, top);
    canvas.globalAlpha = 1;
  }

  private static colorString(color: number): string {
    let hex: string = (color & 0xFFFFFF).toString(16);
    return '#' + '000000'.substring(hex.length) + hex;
  }
}
