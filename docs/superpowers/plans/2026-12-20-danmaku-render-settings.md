# 弹幕渲染可调范围与描边修复 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 修复弹幕字号按 px 绘制导致的“最大也小”，并用真实 `strokeText` 实现可调粗细/颜色的描边与可调粗细/颜色的投影。

**架构：** 不 fork HAR。新增 `SpannedCacheStuffer` 子类只重写 `drawStroke` 画真实描边；解析器把 vp 字号按 `vp2px` 烘焙；投影复用库自带 shadow 并把半径按 vp→px 传入；颜色写入每条弹幕的 `textShadowColor`，切色时遍历当前解析结果即时刷新。

**技术栈：** HarmonyOS ArkTS / ArkUI、DanmakuFlameMaster HAR、AppStorage + PersistentStorage。

**规格：** `docs/superpowers/specs/2026-12-20-danmaku-render-settings-design.md`

## 全局约束

- 字号范围 1–500vp，步长 1；描边/投影范围 0–30vp，步长 0.5。
- 颜色预设固定为：自动、白色、黑色、红色、橙色、黄色、绿色、青色、蓝色、紫色。
- 默认值：字号 25vp、描边 2vp、投影 3vp、两种颜色均为自动。
- 描边色/阴影色写入 `textShadowColor` 时必须带 alpha；禁止用 `0x000000` 表示黑色，使用 `0xFF000000`。
- 不修改 `lib/DanmakuFlameMaster.har`。
- 不使用 `any`、`as`、动态属性访问、结构化类型。
- 本仓库没有适合这批 UI 改动的单元测试；每个任务的验证门是 `devecocli check arkts` + 最终 `devecocli build`。

## 审查重点（Review Focus）

- 字号 1、25、500 以及非法/负数字符串：必须钳制到 1–500，异常值兜底 25，不能崩溃或画出 0 号字。
- 描边宽度 0、0.5、30：0 必须完全不画描边；非 0 必须用 `strokeText` 真实描边。
- 描边/阴影颜色为黑色或白色：黑色必须是 `0xFF000000`，不能触发库内 `textShadowColor == 0` 的“未设置”判定。
- 播放中/暂停时切换样式或颜色：当前屏幕弹幕应即时变化；图片弹幕不能回归。
- 旧版本已存字号 15–40、且没有新键：升级后继续可读，新键使用默认值。

---

### 任务 1：色板工具与持久化键

**文件：**
- 修改：`common/src/main/ets/utils/ResUtils.ets`
- 修改：`common/index.ets`
- 修改：`product/phone/src/main/ets/pages/Splash.ets`
- 修改：`product/tablet/src/main/ets/pages/Splash.ets`

- [ ] **步骤 1：在 `ResUtils.ets` 增加色板常量和颜色映射**

```ts
export const DANMAKU_COLOR_OPTIONS: string[] = [
  '自动', '白色', '黑色', '红色', '橙色', '黄色', '绿色', '青色', '蓝色', '紫色'
];
```

在 `ResUtils` 类中增加：

```ts
static danmakuColorValue(name: string): number {
  switch (name) {
    case '白色': return 0xFFFFFFFF;
    case '黑色': return 0xFF000000;
    case '红色': return 0xFFFF3B30;
    case '橙色': return 0xFFFF9500;
    case '黄色': return 0xFFFFCC00;
    case '绿色': return 0xFF34C759;
    case '青色': return 0xFF32ADE6;
    case '蓝色': return 0xFF007AFF;
    case '紫色': return 0xFFAF52DE;
    default: return -1;
  }
}
```

`-1` 表示自动（按弹幕文字亮度取黑/白）。

- [ ] **步骤 2：从 `common/index.ets` 导出常量**

在已有 `export { ResUtils } ...` 旁增加：

```ts
export { DANMAKU_COLOR_OPTIONS } from './src/main/ets/utils/ResUtils'
```

- [ ] **步骤 3：两个 Splash 声明新持久化键**

在 `danmuDisplayArea` 声明之后、迁移逻辑之前加入：

```ts
PersistentStorage.PersistProp('danmuStrokeWidth', '2');
PersistentStorage.PersistProp('danmuShadowRadius', '3');
PersistentStorage.PersistProp('danmuStrokeColor', '自动');
PersistentStorage.PersistProp('danmuShadowColor', '自动');
```

平板 Splash 额外补：

```ts
PersistentStorage.PersistProp('danmuRenderStyle', '描边');
PersistentStorage.PersistProp('danmuDisplayArea', '1/2屏');
```

同时把两个 Splash 里“弹幕绝对字号（vp，15-40）”的注释改为“1-500”。

- [ ] **步骤 4：静态检查**

运行：`devecocli check arkts common/src/main/ets/utils/ResUtils.ets product/phone/src/main/ets/pages/Splash.ets product/tablet/src/main/ets/pages/Splash.ets`
预期：通过，无 ArkTS 严格模式错误。

---

### 任务 2：解析器字号与颜色

**文件：**
- 修改：`common/src/main/ets/model/proto/DanmakuParser.ets`

- [ ] **步骤 1：引入 `ResUtils` 并修正字号单位**

增加导入：

```ts
import { ResUtils } from '../../utils/ResUtils';
```

在 `parse()` 中把字号读取改为：

```ts
let danmuFontVp: string = AppStorage.Get("danmuFontPx") == undefined ? "25" : AppStorage.Get("danmuFontPx");
let fontVp: number = Number.parseFloat(danmuFontVp);
if (isNaN(fontVp) || fontVp <= 0) {
  fontVp = 25;
}
fontVp = Math.min(Math.max(fontVp, 1), 500);
let fontPx: number = vp2px(fontVp);
```

把 `item.textSize` 改为：

```ts
item.textSize = Number.parseFloat(sourceItem.textSize) * fontPx / 25;
```

- [ ] **步骤 2：按当前渲染模式应用颜色偏好**

在 `parse()` 开头读取一次：

```ts
let renderStyle: string = AppStorage.get<string>('danmuRenderStyle') ?? '描边';
let colorPref: string = renderStyle === '投影'
  ? (AppStorage.get<string>('danmuShadowColor') ?? '自动')
  : (AppStorage.get<string>('danmuStrokeColor') ?? '自动');
let fixedColor: number = ResUtils.danmakuColorValue(colorPref);
```

把 `item.textShadowColor` 改为：

```ts
item.textShadowColor = fixedColor >= 0 ? fixedColor : Number(sourceItem.textShadowColor);
```

- [ ] **步骤 3：静态检查**

运行：`devecocli check arkts common/src/main/ets/model/proto/DanmakuParser.ets`
预期：通过。

---

### 任务 3：真实描边绘制层

**文件：**
- 创建：`common/src/main/ets/components/video/DanmakuCacheStuffer.ets`

- [ ] **步骤 1：创建 `DanmakuCacheStuffer`**

文件内容（签名与固定取值按此写，函数体按注释实现）：

```ts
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
    // 图片弹幕交给 SpannedCacheStuffer
    // 宽度 <= 0 或 textShadowColor == 0 直接返回
    // fontPx = danmaku.textSize * textScale
    // alpha = 特殊弹幕取 danmaku.getAlpha()/255，否则取 opacity
    // canvas.font = fontPx + 'px sans-serif'
    // canvas.lineWidth = strokeWidth
    // canvas.lineJoin = 'round'
    // canvas.strokeStyle = colorString(danmaku.textShadowColor)
    // canvas.globalAlpha = alpha
    // canvas.strokeText(text, left, top)
    // canvas.globalAlpha = 1
  }

  private static colorString(color: number): string {
    // 取低 24 位转 6 位十六进制，返回 '#RRGGBB'
  }
}
```

约束：
- `lineText` 可能为 null，取 `lineText != null ? lineText : danmaku.text`。
- 图片弹幕判定用 `danmaku.obj != null`。
- 特殊弹幕判定用 `danmaku.getType() === BaseDanmaku.TYPE_SPECIAL`。
- 不调用 `applyPaintToCanvas`，不依赖传入的 `paint`。

- [ ] **步骤 2：静态检查**

运行：`devecocli check arkts common/src/main/ets/components/video/DanmakuCacheStuffer.ets`
预期：通过。

若 ArkTS 拒绝 `paint: Object` 覆写 `paint: Paint`，改用覆写 `drawDanmaku` 的备用路径：跳过图片弹幕、自行算 `fontPx`/`ascent`，真实描边后仍调用父类完成填充；仍不得 fork HAR。

---

### 任务 4：播放器接入新绘制层与字号烘焙

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`

- [ ] **步骤 1：导入与字段**

导入：

```ts
import { DanmakuCacheStuffer } from './DanmakuCacheStuffer';
import { ResUtils } from '../../utils/ResUtils';
```

外层 `Player` 增加 StorageLink：

```ts
@StorageLink('danmuStrokeWidth') danmuStrokeWidth: string = '2';
@StorageLink('danmuShadowRadius') danmuShadowRadius: string = '3';
@StorageLink('danmuStrokeColor') danmuStrokeColor: string = '自动';
@StorageLink('danmuShadowColor') danmuShadowColor: string = '自动';
```

在 `mDanmakuContext` 附近增加：

```ts
private mDanmakuStuffer: DanmakuCacheStuffer = new DanmakuCacheStuffer();
private mLastDanmakuColorPref: string = '';
```

- [ ] **步骤 2：字号辅助函数钳制 1–500，新增描边/阴影/颜色辅助函数**

`danmakuFontPxNum()`：异常仍兜底 25，返回值改为 `Math.min(Math.max(v, 1), 500)`。

新增：

```ts
private danmakuStrokeWidthNum(): number
private danmakuShadowRadiusNum(): number
private danmakuActiveColorPref(): string
private danmakuActiveOrnamentColorNumber(): number
private syncDanmakuStuffer(): void
private applyDanmakuShadowColorToParsed(): void
```

固定取值：
- 描边宽度异常兜底 2，钳制 0–30。
- 投影半径异常兜底 3，钳制 0–30。
- `danmakuActiveColorPref()`：`danmuRenderStyle === '投影'` 返回 `danmuShadowColor`，否则返回 `danmuStrokeColor`。
- `danmakuActiveOrnamentColorNumber()`：返回 `ResUtils.danmakuColorValue(this.danmakuActiveColorPref())`。
- `syncDanmakuStuffer()`：写入 `textScale`（当前字号/解析期字号）、`strokeWidth`、`opacity`。
- `applyDanmakuShadowColorToParsed()`：`this.mParser.getDanmakus().getCollection()` 遍历，固定色写固定值，自动色写 `ResUtils.getShadowColor(item.textColor)`。

- [ ] **步骤 3：渲染样式与初始化**

`applyDanmakuRenderStyle()` 改为：

```ts
if (this.danmuRenderStyle === '投影') {
  this.mDanmakuContext.setDanmakuStyle(DANMAKU_STYLE_SHADOW, vp2px(this.danmakuShadowRadiusNum()));
} else {
  this.mDanmakuContext.setDanmakuStyle(DANMAKU_STYLE_STROKEN, this.danmakuStrokeWidthNum());
}
this.syncDanmakuStuffer();
```

`initDanmaku()`：
- `setCacheStuffer(new SpannedCacheStuffer(), ...)` 改为 `setCacheStuffer(this.mDanmakuStuffer, this.mCacheStufferAdapter)`。
- 把 `applyDanmakuRenderStyle()` 调用移到 `mDanmakuParsedFontPx = this.danmakuFontPxNum();` 之后。
- 紧接着写 `this.mLastDanmakuColorPref = this.danmakuActiveColorPref();`。

`updateDanmaku()`：
- `setScaleTextSize(1.0)` 之后调用 `this.applyDanmakuRenderStyle();`，并重置 `mLastDanmakuColorPref`。

- [ ] **步骤 4：设置变更回调**

`onDanmakuSettingsChanged()` 按顺序：
1. `setScaleTextSize(current/parsed)`。
2. `setDanmakuTransparency(...)`。
3. `applyDanmakuRenderStyle()`。
4. 当前颜色偏好与 `mLastDanmakuColorPref` 不同时，更新缓存并调用 `applyDanmakuShadowColorToParsed()`。
5. `mDanmakuModel.forceRender()`。

- [ ] **步骤 5：本地发送弹幕**

`showDanmakuLocally()`：
- `item.textSize = vp2px(this.danmakuParsedFontPxBase());`
- 颜色：

```ts
let fixedColor: number = this.danmakuActiveOrnamentColorNumber();
item.textShadowColor = fixedColor >= 0 ? fixedColor : ResUtils.getShadowColor(item.textColor);
```

- [ ] **步骤 6：静态检查**

运行：`devecocli check arkts common/src/main/ets/components/video/Player.ets common/src/main/ets/components/video/DanmakuCacheStuffer.ets`
预期：通过。

---

### 任务 5：播放器弹幕设置弹层 UI

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`

- [ ] **步骤 1：内层 `PlayerView` 增加 StorageLink**

```ts
@StorageLink('danmuStrokeWidth') mDanmakuStrokeWidth: string = '2';
@StorageLink('danmuShadowRadius') mDanmakuShadowRadius: string = '3';
@StorageLink('danmuStrokeColor') mDanmakuStrokeColor: string = '自动';
@StorageLink('danmuShadowColor') mDanmakuShadowColor: string = '自动';
```

- [ ] **步骤 2：字号滑条改为 1–500**

`fontPxSliderValue()` 的钳制改为 `Math.min(Math.max(v, 1), 500)`；`Slider` 的 `min: 1, max: 500`，`step: 1`。

新增 `strokeWidthSliderValue()`、`shadowRadiusSliderValue()`：异常分别兜底 2/3，钳制 0–30。

- [ ] **步骤 3：在渲染方式胶囊之后加入描边/投影控件**

- 描边粗细：标题行 + `Slider({ value: this.strokeWidthSliderValue(), min: 0, max: 30, step: 0.5, style: SliderStyle.InSet })`，onChange 写 `String(value)` 并调用 `onDanmakuSettingsChanged()`。
- 描边颜色：标题行显示当前名称 + `DanmakuColorChoiceRow`。
- 投影大小：同上，滑条 0–30、步长 0.5。
- 投影颜色：同上。

- [ ] **步骤 4：增加颜色胶囊子组件**

在 `Player.ets` 文件作用域增加：

```ts
@Component
struct DanmakuColorChoiceRow {
  @Link value: string;
  onSelect: () => void = () => {
  };

  build() {
    // 横向 Scroll + Row({ space: 8 })
    // ForEach(DANMAKU_COLOR_OPTIONS) 生成胶囊
    // 选中项：theme.brandPrimary 底 + theme.onBrand 字
    // 未选中：theme.surfaceSoft 底 + theme.textPrimary 字
    // 点击且值变化时：this.value = name; this.onSelect();
  }
}
```

导入 `DANMAKU_COLOR_OPTIONS`（`import { DANMAKU_COLOR_OPTIONS, ResUtils } from '../../utils/ResUtils';`）。

- [ ] **步骤 5：静态检查**

运行：`devecocli check arkts common/src/main/ets/components/video/Player.ets`
预期：通过。

---

### 任务 6：手机与平板设置页

**文件：**
- 修改：`product/phone/src/main/ets/pages/Setting.ets`
- 修改：`product/tablet/src/main/ets/pages/Setting.ets`

- [ ] **步骤 1：手机设置页**

- 导入 `DANMAKU_COLOR_OPTIONS`。
- 增加 StorageLink：`danmuStrokeWidth`、`danmuShadowRadius`、`danmuStrokeColor`、`danmuShadowColor`。
- 增加 `private danmuColorArr: string[] = DANMAKU_COLOR_OPTIONS;`。
- 字号滑条改为 1–500，`fontPxSliderValue()` 钳制 1–500。
- 新增描边粗细/投影大小滑条（0–30，步长 0.5）及对应颜色 `SettingTextItem`。
- 颜色项：`SettingTextItem({ title: "描边颜色", value: $danmuStrokeColor, arr: this.danmuColorArr })`，投影同理。

- [ ] **步骤 2：平板设置页**

- 导入 `DANMAKU_COLOR_OPTIONS`。
- 增加 StorageLink：`danmuRenderStyle`、`danmuDisplayArea`、`danmuStrokeWidth`、`danmuShadowRadius`、`danmuStrokeColor`、`danmuShadowColor`。
- 增加数组：颜色、渲染方式（`['描边', '投影']`）、显示区域（`['1/4屏', '1/2屏', '3/4屏']`）。
- 字号滑条改为 1–500，helper 同步钳制。
- 新增 `SettingTextItem`：弹幕渲染、弹幕显示区域、描边颜色、投影颜色。
- 新增描边/投影粗细滑条（0–30，步长 0.5）。

- [ ] **步骤 3：静态检查**

运行：`devecocli check arkts product/phone/src/main/ets/pages/Setting.ets product/tablet/src/main/ets/pages/Setting.ets`
预期：通过。

---

### 任务 7：整体构建与运行时检查

**文件：**
- 不新增文件。

- [ ] **步骤 1：全量静态检查**

运行：`devecocli check arkts common/src/main/ets/utils/ResUtils.ets common/src/main/ets/model/proto/DanmakuParser.ets common/src/main/ets/components/video/DanmakuCacheStuffer.ets common/src/main/ets/components/video/Player.ets product/phone/src/main/ets/pages/Setting.ets product/tablet/src/main/ets/pages/Setting.ets product/phone/src/main/ets/pages/Splash.ets product/tablet/src/main/ets/pages/Splash.ets`
预期：通过。

- [ ] **步骤 2：构建**

运行：`devecocli build`
预期：BUILD SUCCESSFUL。

- [ ] **步骤 3：运行时可检查项（人工）**

- 字号 1 / 25 / 100 / 500 即时变化，500 明显很大。
- 描边 0 时无描边；2vp 清晰可见；30vp 明显加粗。
- 描边黑色、白色都可见。
- 投影 0 时关闭；3vp 柔和；30vp 明显。
- 切换描边/投影后当前弹幕颜色同步切换。
- 图片弹幕仍能正常显示。
- 旧数据（字号 25 等）升级后仍正常。

- [ ] **步骤 4：Commit（仅在用户明确要求时执行）**

```bash
git add common/src/main/ets/utils/ResUtils.ets common/index.ets common/src/main/ets/model/proto/DanmakuParser.ets common/src/main/ets/components/video/DanmakuCacheStuffer.ets common/src/main/ets/components/video/Player.ets product/phone/src/main/ets/pages/Setting.ets product/tablet/src/main/ets/pages/Setting.ets product/phone/src/main/ets/pages/Splash.ets product/tablet/src/main/ets/pages/Splash.ets
git commit -m "feat(danmaku): 扩大字号范围并修复描边/投影绘制"
```
