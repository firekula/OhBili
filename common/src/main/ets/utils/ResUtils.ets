export const DANMAKU_COLOR_OPTIONS: string[] = [
  '自动', '白色', '黑色', '红色', '橙色', '黄色', '绿色', '青色', '蓝色', '紫色'
];

export class ResUtils {
  static getLevel(level: number): Resource {
    switch (level) {
      case 0:
        return $r('app.media.dy_level_0');
      case 1:
        return $r('app.media.dy_level_1');
      case 2:
        return $r('app.media.dy_level_2');
      case 3:
        return $r('app.media.dy_level_3');
      case 4:
        return $r('app.media.dy_level_4');
      case 5:
        return $r('app.media.dy_level_5');
      default:
        return $r('app.media.dy_level_6');
    }
  }

  /**
   * 弹幕描边色：浅色弹幕配黑边、深色弹幕配白边。
   * 必须返回带 alpha 的 ARGB 值——danmakuflamemaster 以 0 作为 textShadowColor
   * "未设置"哨兵值（hasStroke 判定 textShadowColor != 0），纯黑 0x000000 会被
   * 误判为未设置导致白色弹幕描边失效，故用 0xFF000000 / 0xFFFFFFFF。
   */
  static getShadowColor(color: number): number {
    let red = (color >> 16) & 0xFF
    let green = (color >> 8) & 0xFF
    let blue = color & 0xFF
    let g = red * 0.299 + green * 0.587 + blue * 0.114;
    if (g >= 192) {
      return 0xFF000000;
    } else {
      return 0xFFFFFFFF;
    }
  }

  /**
   * 弹幕描边/投影颜色：预设色名 → ARGB；'自动' 与未知值返回 -1。
   * 必须返回带 alpha 的 ARGB 值——库内以 0 作为 textShadowColor "未设置"哨兵，
   * 黑色用 0xFF000000 而非 0x000000。
   */
  static danmakuColorValue(name: string): number {
    switch (name) {
      case '白色':
        return 0xFFFFFFFF;
      case '黑色':
        return 0xFF000000;
      case '红色':
        return 0xFFFF3B30;
      case '橙色':
        return 0xFFFF9500;
      case '黄色':
        return 0xFFFFCC00;
      case '绿色':
        return 0xFF34C759;
      case '青色':
        return 0xFF32ADE6;
      case '蓝色':
        return 0xFF007AFF;
      case '紫色':
        return 0xFFAF52DE;
      default:
        return -1;
    }
  }

  static tintMatrix(color: string): number[] {
    let hex: string = color.startsWith('#') ? color.substring(1) : color;
    if (hex.length !== 6) {
      return [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
    }
    let r: number = Number.parseInt(hex.substring(0, 2), 16) / 255;
    let g: number = Number.parseInt(hex.substring(2, 4), 16) / 255;
    let b: number = Number.parseInt(hex.substring(4, 6), 16) / 255;
    return [0, 0, 0, 0, r, 0, 0, 0, 0, g, 0, 0, 0, 0, b, 0, 0, 0, 1, 0];
  }
}