# 全局常驻沉浸式（方案 B1）设计

日期：2026-12-19
规模：跨页面技术改造（phone 端约 20 个页面 + 入口 Ability + 主题层）

## 意图与原因

彻底消除页面转场（尤其视频/番剧页进出）期间因窗口布局切换引起的"先贴边、后适配"类跳变。

现状：非视频页为标准窗口布局（系统自动避让状态栏/导航条）；视频/番剧页进入后延迟 450ms 切为沉浸式布局（布局不再避让系统栏、自行 padding），返回时再恢复标准布局（`Index.onPageShow` 延迟 450ms、`aboutToDisappear` 兜底）。每次进出视频页都伴随两次窗口布局切换与最多 450ms 的时序窗口——这正是"返回贴边"问题的根因。此前已用方案 A（返回意图瞬间恢复）止血，但延迟注入与恢复 hack 仍在，同类问题还会从其他路径冒出来。

方案 B1 把窗口布局切换从"每页进出时"挪到"应用启动时一次"：全程沉浸式，页面自行避让，转场期间窗口布局永不变化。

## 目标

1. phone 端窗口布局全程沉浸式（`setWindowLayoutFullScreen(true)` 仅启动时一次）。
2. 所有 phone 页面统一避让状态栏/导航条，"视觉与现状完全一致"（内容仍规整避开系统栏，系统栏颜色保持主题实色）。
3. 删除视频/番剧页的 450ms 延迟沉浸注入与恢复逻辑，删除 `Index.onPageShow` 的 450ms 延迟恢复。
4. 旋转/折叠/三键导航切换时避让值实时跟随。

## 非目标 / 反目标

- 不做 B 站式视觉沉浸（内容延伸到系统栏下滚动、栏体透明悬浮）——用户明确只要"看不见的改造"。
- tablet 产品零改动（其 Ability 不开启沉浸模式，行为与现状完全一致）。
- 不改播放器全屏交互（进退全屏仍用系统栏显隐 + 窗口旋转，属用户预期动画）。
- 不改键盘避让策略（沿用 ArkUI 默认，回归验证覆盖即可）。

## 约束

- ArkTS V1 严格模式；API 26；common 模块双端共享，任何共享改动不得影响 tablet。
- 官方语义（FAQ faqs-arkui-1089）：沉浸式布局生效时布局不避让状态栏与导航栏，须自行 `getWindowAvoidArea` 取高度加 padding。
- 状态栏/导航条视觉等价：phone 默认栏色保持主题 `surface` 实色 + `textPrimary` 内容色（与现状 `ThemeUtil.applyThemeBars` 完全一致）。
- 视频/番剧页的透明栏状态维持现状（进入设透明、返回瞬间恢复实色，现有方案 A 接线保留）。

## 实现方案（已选定：B1）

### 1. 启动时一次性设置沉浸式 + 避让值供给

`PhoneAbility.onWindowStageCreate`（loadContent 前）：

- `WindowManager.setLayoutFullScreen(true, theme.surface, theme.textPrimary, theme.surface, theme.textPrimary)`（与现有非沉浸调用同参，仅首参翻转）。
- 读取避让高度（px → vp）：
  - 顶部 = `getWindowAvoidArea(TYPE_SYSTEM).topRect.height`（状态栏）；
  - 底部 = `max(TYPE_SYSTEM.bottomRect.height, TYPE_NAVIGATION_INDICATOR.bottomRect.height)`——三键导航时手势指示条高度为 0、导航栏在 TYPE_SYSTEM 里，取两者最大保证两种导航模式都正确。
  - 写入 `AppStorage`：`ohBiliStatusBarPad` / `ohBiliNavBarPad`。
- `window.on('avoidAreaChange')` 监听：避让区变化（旋转/折叠/三键切换）即重算并写 AppStorage；回调持有引用，`onWindowStageDestroy` 时注销。**零值保护**：新值 == 0 且旧值 > 0 时保留旧值（播放器全屏隐藏系统栏会令避让区报 0，若写入 0，退出全屏瞬间页面 padding 缺失会闪跳；本项目 phone 非全屏场景恒为有栏竖屏，缓存旧值安全）。
- 开启主题层沉浸模式：`ThemeManager` 新增沉浸开关（形态留给实现：静态布尔或 AppStorage 键）。`applyBars()` 在沉浸模式下为 `setLayoutFullScreen(true, surface, textPrimary, surface, textPrimary)` + 窗口底色 `pageBg`；非沉浸（tablet、默认）保持现状。`PhoneAbility` 在 `ThemeManager.load()` 前开启。

### 2. 页面统一避让

所有 phone `@Entry` 页面根容器加 `padding({ top: @StorageProp('ohBiliStatusBarPad'), bottom: @StorageProp('ohBiliNavBarPad') })`（@StorageProp 随 avoidAreaChange 实时刷新）。覆盖约 20 个页面：

- OhNavBar 系（About/Chat/FavDetail/Favorite/Feedback/FollowList/History/LogDetail/Login/OfflineCache/Setting/UserSpace/WatchLater）：根 Column 加 pad。
- 自定义头部系（Search/SearchResult 的 SearchBar、TopSearch 的自绘返回行、Message 的 Tab 行）：根 Column 加 pad。
- Index：根容器一处加 pad，同时覆盖 HomeView（搜索栏）/MomentsView（OhNavBar）/MineView（用户头部）与底部 Tab 栏——四个 Tab 视图不再各自处理。
- Splash / Gallery：全屏视觉页加 pad 以保持与现状一致的绘制区域（现状即安全区内绘制）。
- Video / Bangumi：已有 `statusBarPad/navBarPad`，本次改为从 AppStorage 读取（`@StorageProp`），不再本地维护。

### 3. 删除延迟注入与恢复逻辑

- Video.ets / Bangumi.ets：删除 `applyImmersiveLayout()` 的**布局切换**职责与 `immersiveApplied`；页内 `immersiveTimer` 保留但收窄为"延迟切换系统栏颜色"（约 450ms）：进入时立即设透明栏会让推入转场期间状态栏透出滑动内容（现状为转场结束后才切透明），为保持视觉一致，保留一个**只切栏色、不切布局**的延迟调用（改名如 `applyImmersiveBars()`）。
- `prepareReturnToStandard()`：pad 归零删除（避让值已是全局常量、不归零），保留"返回瞬间恢复实色栏"的 `ThemeUtil.applyThemeBars()`（防止透明栏颜色带入底层页面）与叠栈计数守卫。方案 A 的接线（onBackPress fall-through + PlayerControlView 的 `onBackNavigate`）保留。
- Index.ets：`onPageShow` 的 450ms `setTimeout` 恢复整段删除（保留 `isShowPage` 状态维护）。
- 视频/番剧页进入时的**布局**切换不再存在；系统栏颜色维持上述延迟切换；`aboutToDisappear` 的 `videoPageCount` 守卫 + `setFullScreen(true)` + 锁竖屏保留（系统栏显隐仍按播放器全屏状态管理）。

### 4. Player.ets 零改动（除防防御性确认）

全屏路径 `setFullScreen`/`setWindowSystemBarEnable` 不动；退出全屏后重申沉浸式透明栏的防御调用（现有代码）保留——全局沉浸下重申的仍是同一状态，幂等。

## 考虑过的替代方案

- **方案 C（取消"非全屏沉浸"）**：视频/番剧页非全屏期间不切沉浸，仅播放器全屏时临时切。改动最小（4 个文件），同样消除转场跳变。否决原因：全屏进出的窗口模式切换仍嵌入动画、有闪帧风险；且不建立全局沉浸架构——用户已明确选择 B1 作为长期架构。

## 风险与回归重点

1. **三键导航底部避让**：底部取 TYPE_SYSTEM 与 TYPE_NAVIGATION_INDICATOR 最大值的写法必须覆盖三键模式。
2. **全屏隐藏栏的零值保护**：播放器全屏隐藏系统栏时避让区报 0，监听层必须保留旧值（见实现方案 1），否则退出全屏瞬间 padding 缺失闪跳。
3. **避让值实时性**：旋转/折叠/分屏/三键切换后，所有页面（@StorageProp）即时重排，无残留旧值。
4. **键盘输入页**：Chat/Login/Search/Feedback 弹键盘时不得双重偏移或遮挡输入区。
5. **弹层**：bindSheet（播放器设置、收藏夹选集面板）、bindMenu、promptAction、AlertDialog 避让正常。
6. **视频全屏与返回**：全屏进出无布局重排闪烁；叠栈返回守卫不破坏下层沉浸态；返回后底层页面无贴边（方案 A 场景回归通过）。
7. **切皮肤**：沉浸模式不丢，栏色/窗口底色即时刷新。
8. **首帧**：避让值在 loadContent 前就已写入，Splash/Index 首帧无跳变。
9. **下拉刷新**：各列表 Refresh 顶部起点与现状一致。
10. **tablet**：构建通过、行为与现状完全一致。

## 留给实现的决定

- 沉浸开关的载体（ThemeManager 静态字段 vs AppStorage 键）与避让键命名。
- WindowManager 新增避让读取方法的签名（复用现有 getStatusBarAvoidHeight 或新增组合方法）。
- 各页面根容器 pad 的具体插入点；Splash/Gallery 的 pad 形态按实际布局微调（保证视觉不变）。
- avoidAreaChange 回调注册/注销的具体时机（onWindowStageCreate / onWindowStageDestroy）。
