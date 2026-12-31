# 播放器增强设计：弹幕比例缩放 / 物理音量键音量条 / 播放结束端屏

日期：2026-12-23
状态：已确认并已实现（真机 + 模拟器验证通过，2026-12-24；端屏交互修订见 v0.11.3，2026-12-31 真机复测通过）

## 意图与原因

- 弹幕字号目前是设置页的绝对 vp 值，不随播放器大小变化。非全屏时播放器明显变小，弹幕看起来相对过大；用户要求弹幕高度占视频渲染高度的比例与全屏一致。
- 播放器的系统音量 UI 被隐藏的 `AVVolumePanel` 接管，按压物理音量键时没有任何自定义音量条反馈。用户要求与右侧上下滑手势一致：显示音量条。
- 视频播放完毕后目前只显示居中的“再次播放”图标。用户要求：重播按钮固定在左侧，右侧展示当前视频的相关推荐列表，可左右滑动；横屏视频显示 1 行、竖屏视频显示 2 行。布局已通过浏览器预览确认（`.superpowers/brainstorm/39-1797992318/content/replay-layout-v2.html`）。

## 目标

1. 非全屏弹幕字号按“当前视频渲染高度 / 同视频全屏渲染高度”等比缩放（只缩小不放大）。
2. 物理音量键或任何系统媒体音量变化时，显示现有仿系统音量条，500ms 后自动隐藏。
3. 播放结束端屏：左侧固定重播，右侧横向可滑动推荐卡片；横屏视频 1 行、竖屏视频 2 行（播放器过矮时降为 1 行）。

## 非目标

- 不修改弹幕设置页与解析器基准字号；不改变用户设置的字号语义（设置值仍视为全屏基准）。
- 不改变系统音量档位、音频通路与 AVVolumePanel 的隐藏机制。
- 不新增第三方依赖，不修改 HAR（`@ohos/danmakuflamemaster`）。
- 不在横屏端屏显示 2 行，不改变端屏卡片标题行数（保持 1 行）。

## 约束

- ArkTS 严格模式：禁 `any`/`as`/动态属性/未类型化对象字面量；对象字面量需有显式类型上下文。
- `PlayerView` 同时服务 phone / tablet，改动必须对两端一致生效，不做页面私有分支。
- 播放、切集、播放列表会话、全屏切换、亮度/音量手势的现有行为不变。
- 端屏数据复用页面已加载的“相关推荐”数据源；失败时只显示重播。

## 方案

### 1. 弹幕比例缩放（Player.ets，PlayerView）

- 缩放系数：
  ```
  factor = clamp(currentVideoH / fullscreenVideoH, 0.15, 1.0)
  ```
  - `currentVideoH`：
    - 非全屏：`displayHeight > 0 ? min(displayHeight, mWinW / aspRatio) : min(mWinW / aspRatio, mWinH)`
    - 全屏：`min(mWinH, mWinW / aspRatio)`
  - `fullscreenVideoH`（假设进入全屏时的视频渲染高度，方向按视频自身比例）：
    - 横屏视频（aspRatio ≥ 1）：全屏窗口为横窗 → `fsW = max(mWinW, mWinH)`，`fsH = min(mWinW, mWinH)`，`min(fsH, fsW / aspRatio)`
    - 竖屏视频（aspRatio < 1）：全屏窗口为竖窗（手机直接放大、平板旋转）→ `fsW = min(mWinW, mWinH)`，`fsH = max(mWinW, mWinH)`，`min(fsH, fsW / aspRatio)`
  - 只缩小不放大：`factor` 上限 1.0；下限 0.15 防止极端情况字号为 0。
- 应用：运行期字号 = `danmakuFontPx`（vp）× factor，乘入 `mDanmakuContext.setScaleTextSize(当前字号/解析期字号)` 与 `DanmakuCacheStuffer.textScale`（自定义描边绘制）。解析期 `item.textSize` 基准不变。
- 刷新触发：`displayHeight` 变化（新增 `@Watch`）、`mIsFullScreen` 变化、窗口尺寸变化、`aspRatio` 变化。
- 节流：连续折叠（16ms 轮询驱动 `displayHeight`）时，距上次应用 <100ms 或系数变化 <0.02 则跳过；时间到达或变化明显时应用并 `forceRender()`。
- 预期效果：16:9 视频非全屏 ≈ 全屏的 56%；9:16 视频展开态 100%（视频高度与全屏相同），折叠到 16:9 最小高度时 ≈ 32%。

### 2. 物理音量键音量条（Player.ets，PlayerControlView）

- `streamVolumeChange` 订阅回调（`mVolStreamCb`）中，更新 `mSysVolume` / `mVolumeFillRatio` 后：
  - `mVolumeBarVisible = true`
  - 清除并重设 500ms 隐藏计时器（复用 `mVolumeHideTimer` 与现有 `volumeGestureBar`）
- 手势路径不变（手势开始时已显示并管理计时器）。
- 订阅/退订范围不变（仅 STREAM_USAGE_MUSIC，组件卸载时 `off`）。

### 3. 播放结束端屏（新组件 + PlayerView 接线）

- 新文件 `common/src/main/ets/components/video/PlayerEndPanel.ets`：
  - 输入：`related: BaseVideo[]`、`aspRatio: number`、`onReplay: () => void`、`onSelect: (video: BaseVideo) => void`。
  - 布局：全屏深色遮罩（80% 黑）；横向 Row：
    - 左侧固定重播列：`icon_replay` + “再次播放”，宽度随面板高度缩放（约 58~96vp），垂直居中；
    - 右侧 `List`（`listDirection: Axis.Horizontal` + `lanes(rows)` + `scrollBar: Off`），可左右滑动。
  - 行数：`rows = aspRatio < 1 && panelH >= 320 ? 2 : 1`（竖屏视频 2 行；播放器过矮时降 1 行）。
  - 卡片尺寸（已按网页预览确认）：
    - 横屏视频（1 行）：`cardW = clamp(min(panelH × 0.7, panelW × 0.45), 120, 300)`
    - 竖屏视频（2 行）：`cardW = clamp(panelW × 0.5, 150, 260)`
    - 封面 16:9（`cardW × 9/16`）+ 1 行标题（12~14vp，省略号）；封面右下角时长角标。
    - 面板尺寸通过 `onAreaChange` 获取并驱动上述计算。
  - 卡片点击 → `onSelect(video)`；重播 → `onReplay()`。
  - 容器 `hitTestBehavior(HitTestMode.Transparent)`：空白区域透传触摸，卡片与重播按钮自身可点。端屏期间控制栏强制收起、单击手势在 `replayVisible` 时早退（v0.11.3）：端屏层 z 序盖在控制栏之上，唤出后按钮被遮挡成死控件，因此端屏空白点击不唤出控制栏。
- PlayerView：
  - `@State mReplayRelated: BaseVideo[] = []`。
  - `showRePlay()` 时加载数据：读取 `DataSourceManager.getRelatedSource(this.bvid).getAllData()`，过滤 `bvid` 非 `BV` 开头（内部占位项 `VideoInfoView`/`VideoTopBar`）与空标题；若为空则 `ApiManager.requestRelated(this.bvid)` 后重读并更新。
  - 端屏替换现有 `if (this.replayVisible)` 的居中图标遮罩，接入 `PlayerEndPanel`。
  - 点击卡片：`router.pushUrl({ url: 'pages/Video', params: { vInfo: video } })`（与相关推荐列表一致）。
  - 重播：沿用 `showLoadIng(); this.player.play();`，同时保持控制栏收起（`mIsShowCtl = false`，v0.11.3），面板随 `replayVisible=false` 消失；起播后单击唤出控制栏，按钮恢复可交互。
  - 切集（`onSwitchVideoChanged`）与重新起播时清空 `mReplayRelated`。
  - 面板高度使用与播放器一致的高度：`displayHeight > 0 && !mIsFullScreen ? displayHeight : mWinW / effectiveRatio()`。

## 已考虑的替代方案

- 弹幕：固定倍率（如非全屏一律 0.56）实现简单，但竖屏/折叠/平板场景比例不一致，弃用；采用高度比动态系数。
- 音量键：监听 `onKeyEvent` 捕获音量键在应用层不可靠（系统可能不派发/不同设备差异大），弃用；采用 `streamVolumeChange`（已有订阅）。
- 端屏：复用 `PopularItemView`（大卡、列表式）不适合横向端屏，弃用；新建轻量卡片组件。

## 风险

- `setScaleTextSize` 的内部开销未知：用 100ms 节流 + 0.02 阈值控制调用频率。
- 横向 `List` + `lanes` 的自适应高度行为需构建后真机确认；必要时退化为两个横向 List（每行一个）。
- 相关视频数据依赖页面加载；端屏打开时源为空则补拉一次，仍失败仅显示重播。

## 留给实现

- 卡片圆角、间距、字号与重播列的精确微调。
- 播放器极矮时卡片最小宽度与标题省略策略。
