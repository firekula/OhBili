# 全应用背景延伸式沉浸（方案 A）设计

日期：2026-12-26
规模：跨模块技术改造（common 主题/窗口/组件 + phone 约 22 个页面 + tablet 验证与共享改动）

## 意图与原因

用户反馈：当前所有页面顶部都有一条"颜色不一样"的带子，要求所有界面支持沉浸适配。

根因（已核实）：

1. `ThemeManager.applyBars()` 把状态栏/导航条背景涂成主题 `surface`（浅色 `#FFFFFF`、深色 `#1E1E1E`），而页面主体底色是 `pageBg`（浅色 `#F3F4F6`、深色 `#121212`）。两者永远差一档，所以状态栏区域在视觉上与页面割裂。
2. phone 端采用"窗口全屏布局 + 每页手动 padding 避让"（`PhoneAbility.setupImmersivePads` + 各页 `ohBiliStatusBarPad/ohBiliNavBarPad`）；tablet 端保持系统默认安全区布局但状态栏仍是 `surface` 实色。两端都出现同一条色带，详情页还多出"状态栏条 + 顶栏"两截。
3. 详情页顶栏 `OhNavBar` 本身是 `surface`，它和状态栏区域本应是同一整块，现在被状态栏颜色截开。

2026-12-19 的《全局常驻沉浸式（方案 B1）》曾明确"不做视觉沉浸、状态栏保持实色、tablet 零改动"，本次需求推翻该设计的栏色与 tablet 非目标，但保留其"页面转场期间不做窗口布局切换"的核心成果。

## 目标

1. 所有页面（phone + tablet）顶部无状态栏色带：状态栏区域显示页面自身顶部的颜色。
   - 详情页 = 顶栏 `surface` 一直铺到屏幕顶端；
   - 首页 / 我的 / 搜索 / 动态等无顶栏页面 = 页面底色铺到屏幕顶端。
2. 窗口退回"组件安全区"布局（非沉浸布局）：系统栏透明、窗口底色 `pageBg`，页面内容由系统自动避让状态栏/导航条，不再逐页手算 padding。
3. 底部导航条区域同样由页面/底栏背景延伸，不露出另一种颜色的窗口底色。
4. 启动页、图集、视频/番剧等特殊页保持正确观感与全屏行为，不因本次改造回退。
5. 深浅色、三套皮肤、平板、分屏/悬浮窗、横竖屏切换下自动正确。

## 非目标 / 反目标

- 不做"内容滚动穿过状态栏、顶栏随滚动渐隐"的 B 站式滚动沉浸——内容仍规整避开系统栏，本次只做背景延伸，与 2026-12-19 设计"看不见的改造"的定位一致。
- 不改播放器交互：全屏进出仍由系统栏显隐 + 窗口旋转驱动；本次只让全屏画面在非沉浸布局下仍能铺满窗口。
- 不改底部 Tab 栏结构、配色与交互。
- 不改页面路由、数据层、业务逻辑。
- 不改平板 Home 顶部的 36vp 留白（属现有视觉间距，无法证明是状态栏占位）。

## 关键事实与约束

- 工程 `compatibleSdkVersion/targetSdkVersion = 26.0.0`，`background(content: ResourceColor)`（API 20+，默认 `ignoresLayoutSafeAreaEdges = ALL`）可用，仅在组件边界与安全区边界重合时才向该方向扩展绘制。
- `background(ResourceColor)` 与 `backgroundColor` 的差异：前者背景可延伸到安全区外，后者限定在安全区内。二者同时设置时叠加规则不同，实施时替换而非叠加。
- 非沉浸布局下：窗口背景绘制范围是全屏，UI 元素被限制在安全区内（官方《开发应用沉浸式效果》"组件安全区方案"）。因此状态栏/导航条透明后，透出的是窗口底色/页面背景。
- 裁剪风险：`Shape/RowSplit/ColumnSplit/SideBarContainer/Stepper/List/Grid/WaterFlow/Scroll/Refresh/Swiper/Tabs` 默认 `clip = true`，其子组件的背景扩展会被裁剪。已核对：所有 `OhNavBar` 页面的直接父容器均为 `Column`，不在上述裁剪容器内。
- 视频/番剧全屏当前依赖"窗口恒为沉浸式布局"：
  - `Player.ets` 全屏尺寸按窗口尺寸计算（`mWinW/mWinH`），注释"全屏容器即窗口本身"；
  - `Player.ets` 退出全屏后有一段防御性 `setLayoutFullScreen(true, ...)` 重申沉浸布局；
  - `Video.ets` / `Bangumi.ets` 页根 padding 使用 `playerFullScreen ? 0 : statusBarPad`。
  改为非沉浸布局后，以上三处必须适配，否则全屏画面会被安全区卡出上下边。
- 2026-12-19 设计中的"页面转场期间不做布局切换"必须继续成立：进入/退出视频页不切换窗口布局；只有播放器进退全屏这一显式模式切换允许做局部安全区扩展。
- tablet 使用 `$r('app.color.*')` 资源色，phone 页面多用 `theme.*` 皮肤色；本次不统一两套色板，只保证同页内顶部与状态栏区颜色一致（默认皮肤下两边取值相同）。

## 考虑过的方案

- **方案 A（已选定）· 背景延伸式沉浸**：窗口退回组件安全区布局，系统栏透明，页面背景/顶栏背景经 `background()` 延伸到状态栏与导航条区域；内容自动避让。
  - 优点：官方推荐路径；避让由框架负责，后续新页面默认沉浸；平板几乎零页面改动；分屏/悬浮窗/转屏天然正确。
  - 代价：phone 约 22 个页面去掉手动避让代码；播放器全屏需要局部适配。
- **方案 B · 保留全屏布局，OhNavBar 自己向上撑满状态栏**：手机改动小，但平板要开启全屏布局后逐页补避让（约 16 页），且未来每个新页面都要记得手动 padding；维护成本高。
- **方案 C · 只把系统栏颜色改成 `pageBg`**：一行止血，但详情页会出现"页面底色条 + 顶栏色条"两截，不满足"所有界面沉浸"。

## 实现设计（方案 A）

### 1. 窗口与系统栏（common）

`ThemeManager.applyBars()` 改为：

- `WindowManager.setLayoutFullScreen(false, '#00000000', theme.textPrimary, '#00000000', theme.textPrimary)`：非沉浸布局，状态栏/导航条透明，系统栏内容色随主题深浅（浅色深图标、深色浅图标）。
- 继续 `win.setWindowBackgroundColor(theme.pageBg)`：状态栏/导航条透明后透出的兜底底色。
- 删除 `ThemeManager.immersiveEnabled` 与 `setImmersiveEnabled()`；删除 `PhoneAbility` 中 `ThemeManager.setImmersiveEnabled(true)` 调用。
- `WindowManager.setLayoutFullScreen` 保留（仍是设置布局开关 + 栏属性的唯一入口）；`setFullScreen`（系统栏显隐）语义与调用方式不变。

### 2. 页面避让清理（phone）

- 删除 `PhoneAbility.setupImmersivePads()`、`avoidAreaCallback`、`on('avoidAreaChange')` 注册/注销，以及 `ohBiliStatusBarPad` / `ohBiliNavBarPad` 两个 AppStorage 键的写入。
- 删除所有页面中的：
  - `@StorageProp('ohBiliStatusBarPad')` / `@StorageProp('ohBiliNavBarPad')` 声明；
  - 根容器 `.padding({ top: ..., bottom: ... })` 中的该两项。
- 覆盖页面（22 个）：About、Bangumi、Chat、Favorite、FavDetail、Feedback、FollowList、Gallery、History、Index、LogIn、LogDetail、Message、OfflineCache、Search、SearchResult、Setting、Splash、TopSearch、UserSpace、Video、WatchLater。
- 页面顶部首个可交互元素现在直接落在安全区顶部（系统自动避让），与改造前视觉位置一致。

### 3. 顶栏背景延伸（common）

- `OhNavBar` 根节点 `.backgroundColor(this.bgColor ?? theme.surface)` → `.background(this.bgColor ?? theme.surface)`。
  - 组件顶部与安全区顶部重合，`background()` 默认向 TOP 扩展 → 状态栏区域显示顶栏同色，与顶栏连成一整块。
  - 顶栏不在底部安全区边界，不会向下误扩展。
- 顶栏底部 0.5vp 分隔线与阴影仍在安全区内，视觉不变。
- **Tabs 裁剪**：动态页（phone/tablet `Moments`）的 `OhNavBar` 是 `Index` 根 `Tabs` → `TabContent` 的后代，`Tabs` 默认 `clip=true` 会裁掉向上延伸的背景。处理：给两个 `Index` 的根 `Tabs` 设置 `.clip(false)`，并真机确认：
  - 动态页状态栏区域显示顶栏 `surface`；
  - Tab 切换、横向手势切换时不出现内容溢出或残影；
  - 若 `clip(false)` 有副作用，则退化为在 `Index` 根 `Stack` 上按当前 tab 切换顶部底色（`0/1 = pageBg，动态 = surface`）。

### 4. 特殊根背景 / 底栏延伸

- `Message` 页根 Column 背景是 `theme.surface`：改为 `.background(theme.surface)`，否则状态栏区域会露出 `pageBg` 灰条，形成新的顶部色带；同时底部也由 surface 延伸。
- `Chat` 底部输入栏（`inputBar()` 的 Row，`backgroundColor(theme.surface)`）：改为 `.background(theme.surface)`，让输入栏底色延伸进底部导航条区域，避免输入栏下方露一条页面底色。
- `VideoReply` 组件根节点（`theme.surface`，铺满评论 Tab 底部）：改为 `.background(theme.surface)`，同样处理底部延伸。
- 其它页面底部元素为 `pageBg`/透明，与窗口底色一致，无需处理。

### 5. 视频 / 番剧页

- 删除页内系统栏颜色切换：`Video.applyImmersiveBars()`、`prepareReturnToStandard()`、`Bangumi.applyImmersiveBars()`、`prepareReturnToStandard()` 及其 `immersiveTimer/immersiveApplied` 状态。
  - 全局系统栏已透明、内容色随主题，不再需要"进入透明、返回恢复实色"的页面级切换；
  - 非全屏时页面顶部条 = `pageBg`，系统栏图标使用 `theme.textPrimary`（删除原先写死的白色图标——浅色主题下白图标在浅灰底上不可读）；
  - 叠栈计数守卫（`videoPageCount` / `bangumiPageCount`）保留，仍需在最后一个播放页销毁时恢复系统栏显隐与竖屏锁定。
- 删除 `Player.ets` 退出全屏后防御性 `setLayoutFullScreen(true, ...)` 调用（它在非沉浸布局下会把窗口重新切回沉浸布局）。
- 全屏填充：非沉浸布局下系统栏隐藏后，页面布局可能仍按安全区计算。实施时按以下优先级处理，并以真机验证为准：
  1. 先验证"仅隐藏系统栏"是否已使内容铺满窗口；若是，零改动。
  2. 若不是：在 `Video` / `Bangumi` 页根容器（以及 tablet `Video` 横屏分支根容器）上，当 `playerFullScreen` 为真时应用
     `ignoreLayoutSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])` + `height(LayoutPolicy.matchParent)`，
     做组件级安全区扩展；为假时传空数组保持系统安全区布局。
     - 只做播放页局部扩展，不做窗口级 `setWindowLayoutFullScreen` 切换，继续遵守"页面转场不切布局"。
  3. 播放器内部按 `mWinW/mWinH` 计算全屏尺寸的逻辑保持不变。
- 删除页面里 `FavPlaylistBar` 的 `bottom: navBarPad` margin（安全区已由系统负责）。

### 6. 启动页

- phone `Splash`：删除根 padding，图片（默认 `Cover`）铺满窗口；进入时把系统栏内容色切成白色（深色插画底），离开时恢复 `ThemeUtil.applyThemeBars()`。
  - 恢复时机：`Splash` 的 `onPageHide`/`aboutToDisappear` 任一可靠路径调用 `applyThemeBars()`；并在 phone `Index.onPageShow()` 兜底调用一次（幂等）。
- tablet `Splash`：图片为 `Contain` 且平板为横向留边显示，保持现状，不做全屏化。

### 7. 图集页

- `Gallery`：进入时隐藏状态栏与导航条（`WindowManager.setFullScreen(false)`），黑底 `playerBg` 铺满整窗；离开时恢复系统栏（`setFullScreen(true)`）+ `applyThemeBars()`。
- 删除图集根 padding；点击返回、左右滑动逻辑不变。

### 8. 平板

- 无页面 padding 需求（本来就未手动避让，组件安全区方案下自动避让）。
- 共享改动自动生效：系统栏透明 + 窗口底色、`OhNavBar` 背景延伸、Message/Chat 等组件改动。
- 平板 `Video` 非全屏行为保持；横屏隐藏系统栏后的填充走"视频/番剧页"同一策略。

## 验收矩阵

顶部（浅色 / 深色 × B站粉 / 深海蓝 / AMOLED）：

- 详情页（设置、关于、收藏、历史、稍后再看…）：状态栏区 = 顶栏 surface，无分层线。
- 首页、我的、搜索、搜索历史、热搜：状态栏区 = 页面底色，无白条。
- 动态、消息：动态页 = 顶栏 surface；消息页 = surface 整块到底。
- 视频、番剧非全屏：状态栏区 = pageBg；全屏（横屏旋转 / 竖屏 B 站样式）：画面铺满，无上下边。
- 启动页：插画铺满，状态栏图标白色可读。
- 图集：黑底满屏，无系统栏；退出后系统栏恢复。
- 平板：首页、设置、动态、视频（竖屏）无顶部色带。

交互与系统态：

- 视频/番剧进入与返回：无布局跳变、无贴边；叠栈返回正常。
- 播放器进退全屏：无黑边、无闪跳；退出后系统栏与图标颜色正确。
- 键盘弹起（聊天、登录、搜索、反馈）：输入区不被遮挡、不双重偏移。
- 弹层（bindSheet / bindMenu / TextPickerDialog / AlertDialog / promptAction）避让正常。
- 三键导航 / 手势导航、分屏、悬浮窗、横竖屏切换：无重叠、无贴边。
- 切皮肤 / 切深浅色：栏内容色与窗口底色即时刷新。

## 风险与回归重点

1. **状态栏透明在非沉浸布局下的表现**：需在真机确认透明状态栏透出的是窗口底色/页面顶栏，而不是黑色或系统默认色。
2. **`background()` 扩展不生效的兜底**：若某组件因裁剪或尺寸写死导致不扩展，改用 `expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])` 显式指定边（保持内容布局不变）。
3. **播放器全屏**：三种路径都要回归——横屏旋转进入、竖屏 B 站样式进入、平板横屏直接进入；以及 `onWindowSizeChange` 自动旋转分支。
4. **返回瞬间的底层页面**：不再有"恢复实色栏"动作，需确认底层页面的顶栏/页面色在转场中正确衔接。
5. **首帧**：`PhoneAbility` 在 `loadContent` 前不再写 pad，`ThemeManager.load()` 后 `applyBars()` 才设置窗口底色；启动窗口背景由 `start_window_background` 资源承接，需确认无闪色。
6. **tablet 皮肤色差**：tablet 页面用资源色、窗口底色用皮肤色，默认皮肤下一致；非默认皮肤不在本次统一范围。

## 留给实现的决定

- 视频全屏填充最终采用"零改动 / `ignoreLayoutSafeArea` 局部扩展 / 窗口级切换"中的哪一种（按第 5 节验证顺序决定，并记录 Ruling）。
- `Splash` 白色系统栏内容的恢复时机（`onPageHide` vs `Index.onPageShow` 兜底，二者可同时使用）。
- 各页 padding 删除后的具体插入点检查（个别页面根容器结构不同）。
- 是否需要为 `background()` 增加统一的"可延伸背景"封装（本次不强制，优先直接替换）。
- `WindowManager.setLayoutFullScreen` 是否拆分为更语义化的方法（如 `applyTransparentBars(contentColor)`），由实施者按调用点数量决定。

## 与 2026-12-19 设计的关系

- 保留：窗口布局在页面转场期间不切换；避让由单一机制承担；视频/番剧页进出无布局突变。
- 推翻：状态栏/导航条不再保持主题 `surface` 实色，改为透明 + 页面背景延伸；tablet 不再豁免沉浸适配。
- 机制变化：phone 从"全局沉浸布局 + 页面手动 padding"改为"组件安全区布局 + 背景延伸"；播放器全屏的布局支撑从窗口级改为按需局部扩展。
