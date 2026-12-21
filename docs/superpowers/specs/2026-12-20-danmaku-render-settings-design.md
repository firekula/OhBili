# 弹幕渲染可调范围与描边修复 设计

日期：2026-12-20
状态：已批准（2026-12-20）

## 意图

用户反馈两件事：

1. 弹幕字号滑条拉到最大仍然很小；
2. 描边几乎看不见，很难看清弹幕。

希望字号可调范围扩大到 1–500，描边和阴影都能调粗细和颜色。根因不在设置页，而在 `lib/DanmakuFlameMaster.har` 的绘制实现里，所以需要补一层绘制。

## 已确认的根因

拆开 `DanmakuFlameMaster.har` 源码后确认：

1. **字号按物理 px 绘制**
   `UiUtil.applyPaintToCanvas()` 使用 `context.font = paint.getTextSize() + "px ..."`。
   ArkUI Canvas 的 `font` 中 `px` 是物理像素，不是 vp。
   当前字号设置 40 在 3x 屏上只有约 13vp，所以拉满也小。

2. **描边没有真正描边**
   `SimpleTextCacheStuffer.drawStroke()` 调用的是 `canvas.fillText()`，不是 `canvas.strokeText()`。
   描边色只是把同一个字再填充一遍，紧接着被正文 `fillText` 完全盖住。
   同时 `applyPaintToCanvas()` 把线宽写成 `px2vp(3)`，在 3x 屏上约 1vp。

3. **阴影半径按物理 px 传入**
   `context.shadowBlur` 的单位是 px，当前固定传 4，实际只有约 1.3vp 的模糊。

结论：只改设置范围能放大字号，但描边仍然是假的，必须替换描边绘制路径。

## 目标

- 弹幕字号可调 1–500vp，滑条变更即时生效。
- 描边模式：线宽 0–30vp 可调，颜色可调，0 表示关闭描边。
- 投影（阴影）模式：模糊半径 0–30vp 可调，颜色可调，0 表示关闭。
- 颜色选择使用预设色板：自动 + 白、黑、红、橙、黄、绿、青、蓝、紫。
- 播放器弹幕设置弹层、手机设置页、平板设置页三处同步。
- 保留图文混排（`<img>`）弹幕的现有支持。
- 不 fork、不内联第三方 HAR 源码。

## 非目标

- 不做任意 HEX 颜色输入或完整取色器。
- 不修改弹幕发送、协议、过滤、分段拉取逻辑。
- 不重做设置页整体结构。
- 不引入新的弹幕渲染引擎。

## 反目标

- 描边仍然使用 `fillText` 假描边。
- 把字号设置直接当作 px 继续使用。
- 使用 `0x000000` 作为颜色值（库内以 0 判定“未设置”，必须用 `0xFF000000` 这类带 alpha 的值）。

## 实现方案

### 方案 A（采用）：应用层补绘制层 + 单位修正

- 新增 `SpannedCacheStuffer` 子类，只重写 `drawStroke()`，用真正的 `strokeText()` 画描边。
- 字号在解析时按 `vp2px` 烘焙，绘制时沿用现有实时候率。
- 投影模式复用库自带的 shadow 路径，半径按 `vp2px` 传入。
- 颜色写入每条弹幕的 `textShadowColor`，切色时遍历当前解析结果即时刷新。
- 不修改 HAR 依赖。

优点：改动范围可控，图片弹幕仍由父类处理，构建风险低。
缺点：依赖对库内 `SpannedCacheStuffer` 的继承；`drawStroke` 的 `paint` 参数无法从包索引导入类型，需用 `Object` 覆写（若 ArkTS 拒绝，则退化为在 `drawDanmaku` 内实现，仍不 fork）。

### 方案 B（否决）：内联并修补 HAR 源码

直接把 `UiUtil` / `SimpleTextCacheStuffer` 的绘制和单位改对，作为本地源码模块。

优点：实现最干净，没有覆写风险。
缺点：需要把约 50 个文件的第三方库变成工程内源码模块，构建、升级、维护成本明显更高。与本次需求收益不匹配。

### 方案 C（否决）：只改设置范围和参数

只把滑条扩到 1–500、把描边宽度/颜色传进去。

优点：改动最小。
缺点：描边仍然是 `fillText` 假描边，用户核心问题没有解决。

## 详细设计

### 1. 字号

- `danmuFontPx` 的语义明确为 **vp**。
- `DanmakuParser.parse()`：
  - 读取并钳制 `fontVp` 到 1–500，异常值兜底 25。
  - `fontPx = vp2px(fontVp)`。
  - `item.textSize = sourceTextSize * fontPx / 25`，保留小/标准弹幕的相对差异。
- 本地发送弹幕：
  - `item.textSize = vp2px(parsedFontVpBase)`。
- 实时缩放沿用现有逻辑：
  - `setScaleTextSize(currentFontVp / parsedFontVpBase)`。
  - 新增的绘制层使用同一个比例计算 `fontPx`。

### 2. 描边

新增 `common/src/main/ets/components/video/DanmakuCacheStuffer.ets`：

- `class DanmakuCacheStuffer extends SpannedCacheStuffer`。
- 字段：
  - `textScale: number`：当前字号 / 解析期字号。
  - `strokeWidth: number`：描边宽度（vp）。
  - `opacity: number`：0–1，来自弹幕不透明度。
- 覆写 `drawStroke(danmaku, lineText, canvas, left, top, paint: Object)`：
  - `danmaku.obj != null`（图片弹幕）直接返回，保留父类行为。
  - 宽度 <= 0 或 `danmaku.textShadowColor == 0` 直接返回。
  - 设置 `canvas.font = danmaku.textSize * textScale + "px sans-serif"`。
  - 设置 `canvas.lineWidth = strokeWidth`（Canvas 线宽单位是 vp）。
  - 设置 `canvas.lineJoin = 'round'`、`canvas.strokeStyle = 颜色`。
  - 通过 `canvas.globalAlpha` 应用总体不透明度；特殊弹幕按 `danmaku.getAlpha()` 覆盖。
  - 调用 `canvas.strokeText()`。
  - 结束后把 `globalAlpha` 复位为 1。
- 渲染样式仍由 `setDanmakuStyle(DANMAKU_STYLE_STROKEN, strokeWidthVp)` 开启；库内的 `hasStroke` 负责决定是否调用 `drawStroke`。

### 3. 投影（阴影）

- 继续使用库自带的 `DANMAKU_STYLE_SHADOW`。
- 半径传入 `vp2px(shadowRadiusVp)`，因为 `shadowBlur` 单位是 px。
- 颜色由每条弹幕的 `textShadowColor` 提供，库内 shadow 路径会真正绘制模糊层。
- 该模式不调用自定义 `drawStroke`。

### 4. 颜色

- 在 `ResUtils.ets` 增加：
  - `export const DANMAKU_COLOR_OPTIONS: string[]`。
  - `static danmakuColorValue(name: string): number`，返回 0xAARRGGBB，`自动` 返回 -1。
- 色板：自动、白色、黑色、红色、橙色、黄色、绿色、青色、蓝色、紫色。
- 解析时：
  - 按当前渲染模式选颜色偏好（描边模式取描边色，投影模式取投影色）。
  - 固定色直接写入 `item.textShadowColor`。
  - `自动` 沿用 `ProtoSource` 已算好的黑白自适应色。
- 本地发送弹幕同样按当前模式写入颜色。
- 切色或切换渲染模式时：
  - 若当前生效的颜色偏好发生变化，遍历 `mParser.getDanmakus().getCollection()` 刷新 `textShadowColor`。
  - 调用 `forceRender()` 立即重绘。
- 用缓存的上次颜色偏好避免字号/宽度滑条每次变化都全量遍历。

### 5. 设置项与持久化

新增持久化键（手机和平板 Splash 都声明）：

| 键 | 默认值 | 含义 |
| --- | --- | --- |
| `danmuStrokeWidth` | `'2'` | 描边宽度 vp，0–30 |
| `danmuShadowRadius` | `'3'` | 投影模糊半径 vp，0–30 |
| `danmuStrokeColor` | `'自动'` | 描边颜色 |
| `danmuShadowColor` | `'自动'` | 投影颜色 |

平板 Splash 同时补上 `danmuRenderStyle`、`danmuDisplayArea`，让平板设置页可以复用同一套配置。

默认值：

- 字号 25vp（修复后会比当前默认明显变大）。
- 不透明度 100%。
- 渲染方式 描边。
- 描边 2vp、颜色自动。
- 投影 3vp、颜色自动。

### 6. UI

播放器三点菜单 → 弹幕设置：

- 弹幕字号：滑条 1–500，步长 1，右侧显示 `vp`。
- 弹幕不透明度：保持现状。
- 弹幕渲染：描边 / 投影。
- 描边粗细：滑条 0–30，步长 0.5。
- 描边颜色：横向可滚动胶囊色板，选中项品牌色底。
- 投影大小：滑条 0–30，步长 0.5。
- 投影颜色：同上。
- 弹幕显示区域：保持现状。

手机设置页：

- 字号滑条改为 1–500。
- 新增描边粗细/颜色、投影大小/颜色，颜色用 `SettingTextItem` + 文本选择对话框。

平板设置页：

- 同步字号范围。
- 新增渲染方式、描边粗细/颜色、投影大小/颜色、显示区域。

### 7. 涉及文件

- `lib/DanmakuFlameMaster.har`：只读取，不修改。
- `common/src/main/ets/components/video/DanmakuCacheStuffer.ets`：新增。
- `common/src/main/ets/components/video/Player.ets`：字号烘焙、绘制层接入、颜色刷新、设置弹层。
- `common/src/main/ets/model/proto/DanmakuParser.ets`：vp→px、颜色偏好。
- `common/src/main/ets/utils/ResUtils.ets`：色板与颜色映射。
- `common/index.ets`：导出色板常量。
- `product/phone/src/main/ets/pages/Setting.ets`、`Splash.ets`。
- `product/tablet/src/main/ets/pages/Setting.ets`、`Splash.ets`。

## 验证

- 对本次修改的 `.ets` 运行 `devecocli check arkts`。
- 运行 `devecocli build`，必须成功。
- 手动检查：
  - 字号 1 / 25 / 100 / 500 都能即时变化。
  - 描边 0 时无描边，2vp 时清晰可见，30vp 时明显加粗。
  - 描边颜色切换即时生效，黑色、白色都可见。
  - 投影 0 时关闭，3vp 时有柔和阴影，30vp 时明显。
  - 投影颜色切换即时生效。
  - 切换渲染方式后当前屏幕弹幕颜色同步切换。
  - 图文混排弹幕不出现回归。

## 留给实现者的决定

- 色板胶囊的尺寸、间距和滚动细节。
- 弹层中描边组和投影组是否同时展示（建议同时展示，便于对照）。
- 若 `paint: Object` 覆写被 ArkTS 拒绝，采用 `drawDanmaku` 内实现真实描边作为备用路径，仍不 fork HAR。
- 辅助方法放在 `Player.ets` 还是 `ResUtils.ets`，按现有代码风格就近放置。
