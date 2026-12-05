# UX 修复设计（返回贴边 / 三点居中 / 下划线跟手联动）

日期：2026-12-05
规模：三个小改动（方案已与用户讨论确认）

## 意图与原因

用户报告三个影响体验的问题：

1. 从视频播放页返回主页/动态/收藏时，底层页面先以沉浸式布局渲染（内容贴到状态栏和导航条下），转场结束约 450ms 后才恢复非沉浸式，视觉上"先贴边、后适配"。
2. 推荐流视频卡片右上角的「⋮」不感兴趣按钮，三个点在圆形背景中不居中。
3. 首页顶部标签的下划线要等 Tabs 页面切换完成（onChange）才移动，期望跟手：页面开始左右移动时下划线就联动移动，中途取消滑动时下划线跟着返回。

## 根因（已确认）

1. 视频页进入时把窗口切为沉浸式全屏布局（`Video.ets applyImmersiveLayout`，延迟 450ms 应用）；返回时恢复非沉浸式的时机在转场之后（`aboutToDisappear` + `Index.onPageShow` 延迟 450ms），整个返回转场期间底层页面以沉浸式布局渲染。
2. `RecommendItem.ets:105` 用字符 `⋮`（U+22EE）渲染，该字形在字体中基线位置偏高，24×24 圆内视觉不居中。
3. `SlideTabBar` 下划线只由 `currentIndex` 的 `@Watch` 驱动（onChange 后才变化）。Tabs 实际提供逐帧跟手回调 `onGestureSwipe` 与 `onAnimationStart/End`（API 11+），官方示例即为此场景设计。

## 目标

- 问题 1（本次为方案 A，止血）：返回意图发生的那一刻（系统返回、播放器内返回按钮）立即恢复非沉浸式布局，让底层页面在视频页尚覆盖屏幕时完成重排，滑入时即为正常适配。
- 问题 2：三个点像素级居中于圆形背景。
- 问题 3：SlideTabBar 下划线跟手滑动，滑动取消时跟随返回；首页、视频详情（简介/评论）、用户空间三处全部接入。

## 非目标 / 反目标

- 不做全局常驻沉浸式（方案 B）：约 20 个页面加安全区避让，后续单独排期。
- 不改变各页面的进入时机逻辑（进入视频页的 450ms 延迟沉浸式保持不变）。
- 不改 tablet 产品行为（Player 新增回调为可选，默认行为不变）。

## 约束

- ArkTS 严格模式；Tabs 回调 `onGestureSwipe`/`onAnimationStart`/`onAnimationEnd` 为 API 11+，`TabsAnimationEvent.currentOffset` 单位 vp。
- 播放器内返回按钮（`Player.ets:2424`）直接 `router.back()`，绕过 `onBackPress`，需单独接线。

## 实现方案

### 问题 1：返回瞬间恢复布局（方案 A，已选定）

考虑过的两条路：
- **方案 A（选定）**：返回意图发生时立即恢复非沉浸式 + 归零视频页避让 padding（抵消窗口顶部位移，避免外滑视频页可见跳动）。改动集中、风险小；帧级时序需真机确认。
- **方案 B（后续排期）**：全局常驻沉浸式 + 全页面安全区避让，根除所有布局切换，改动面大。

具体改动：

- `Video.ets`：新增 `prepareReturnToStandard()`：仅当 `videoPageCount <= 1`（最底层视频页）时执行——`statusBarPad = 0`、`navBarPad = 0`、`ThemeUtil.applyThemeBars()`。在 `onBackPress` 的实际离页路径（全屏/锁定/评论详情分支之后）调用。
- `Bangumi.ets`：同样模式（`bangumiPageCount` 计数），它存在同样的贴边问题。
- `Player.ets`：非全屏返回按钮改为调用可选回调 `onBackNavigate`（默认 `router.back()`，签名与现有 `onPlayFinished` 回调风格一致）；`Video`/`Bangumi` 传入"先 `prepareReturnToStandard()` 再 `router.back()`"。
- `aboutToDisappear` 的既有恢复逻辑保留（幂等兜底）。

### 问题 2：三点居中

新增 `common/src/main/resources/base/media/ic_more_vert_white.svg`（viewBox 24，三个白色圆点垂直居中排布），`RecommendItem.ets` 中 `Text('⋮')` 替换为该 Image，圆形背景与点击区保持不变。与项目现有 `ic_*.svg` 惯例一致。

### 问题 3：下划线跟手联动

`SlideTabBar` 新增两个可选输入（@Prop @Watch）：

- `swipeProgress: number = 0`：跟手进度，单位为"槽位"（+0.5 = 向后 tab 移动半槽），非 0 时下划线不经 animateTo 直接定位到 `(currentIndex + swipeProgress) × 槽宽`。
- `pendingIndex: number = -1`：切换动画（松手吸附/取消回弹）进行中的目标下标，>= 0 时下划线动画移动到该槽位，标题高亮跟随该下标。

页面侧接线（Home/Video/UserSpace 三处 Tabs 相同）：

- `onGestureSwipe(index, event)` → `swipeProgress = -event.currentOffset / tabsWidth`（tabsWidth 由 Tabs 的 `onAreaChange` 记录）。
- `onAnimationStart(index, targetIndex)` → `swipeProgress = 0`、`pendingIndex = targetIndex`（取消回弹时 targetIndex === index，下划线从拖拽位置动画返回，即"中途返回跟着返回"）。
- `onAnimationEnd` → `pendingIndex = -1`、`swipeProgress = 0`。
- `onChange` 语义不变（仍驱动 `currentIndex`，最终落位校正）。

## 我的决定（可纠正）

- Bangumi 页一并套用问题 1 的修复（同模式同 bug，用户未点名；不做也不影响所报场景）。
- 跟手期间标题文字颜色不逐帧切换，保持 `currentIndex` 高亮，松手吸附动画开始时切换（官方示例为跨 50% 切换，此处取简）。
- 三点图标用 SVG 矢量而非调 padding/lineHeight 治标。

## 留给实现的决定

- `prepareReturnToStandard()` 中 padding 归零与窗口恢复的落地帧顺序（先 padding 后窗口 or 同时）以真机效果为准，允许微调调用顺序。
- 下划线动画时长/曲线沿用现有 250ms + Curve.Friction，如与 Tabs 吸附动画速度感不匹配可在实现时对齐 `animationDuration`。
