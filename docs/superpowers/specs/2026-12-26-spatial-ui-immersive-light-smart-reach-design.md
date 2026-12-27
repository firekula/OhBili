# 空间化适配设计：沉浸光感 + 智感握姿

日期：2026-12-26
规模：跨模块技术改造（common 基建 + phone/tablet 的 Index、页面、弹窗、资源与权限）

## 意图与原因

用户要求按照 HarmonyOS 官方最佳实践，完整适配「沉浸光感（Immersive Light Sense）」与「智感握姿（Smart Reach）」，让 OhBili 在 HarmonyOS 6.1+ 上获得系统级的空间化视觉与单手操作体验。

当前应用已完成背景延伸式沉浸（v0.7.x），但：

- 底部导航是普通 `Tabs` + 自绘 TabBuilder（pageBg 实底 + 顶部分割线），没有悬浮、没有材质、不跟手；
- 顶栏是自绘 `OhNavBar`，不在 `Navigation/NavDestination` 标题栏内，按官方规则无法获得材质；
- 路由是 `@ohos.router`，没有 Navigation 栈；
- 没有接入 HDS 组件、`uiMaterial`、`multimodalAwareness.motion`。

因此需要从框架层重新规划，而不是给个别组件加 `.systemMaterial()`。

## 官方能力与硬约束（设计依据）

### 沉浸光感

| 项目 | 结论 |
|------|------|
| 版本前提 | API 26.0.0+；`targetSdkVersion ≥ 26.0.0`（当前已是 26.0.0） |
| 应用级开关 | entry 模块 `module.json5` metadata `ohos.arkui.UIMaterial.state` = `default` / `enable` / `disable`；未配置即 `default` |
| 组件级开关 | 通用属性 `.systemMaterial(material)`；组件专属字段（Navigation 标题栏、Tabs `barFloatingStyle`、Select `menuSystemMaterial`、各类弹窗 options 等） |
| 优先级 | 组件级 > 应用级；`disable` 全局禁用，组件级也不生效 |
| 生效范围 | Dialog/Toast/Menu/Popup/Tips/Sheet/SelectionMenu/AlphabetIndexer + Slider/Toggle/Select 全页面；**其他组件只在 Navigation/NavDestination 标题栏，或横向 Tabs 的底部 TabBar（`barPosition = BarPosition.End`）生效** |
| 材质样式 | `ULTRA_THIN` / `THIN` / `REGULAR` / `THICK` / `ULTRA_THICK`；材质等级由设备算力决定（`EXQUISITE` / `GENTLE` / `SMOOTH`），不可设置 |
| 深浅色 | 材质随系统深浅色自动切换；低算力设备只保留背景/边框/阴影，`style`、`colorInvert` 不生效 |
| 自动反色 | 仅 `THIN`/`ULTRA_THIN` + 高/中算力 + 颜色通过系统资源设置时生效；硬编码 hex 不触发 |
| 交互反馈 | `interactive` 交互形变 + `lightEffect` 光感反馈替代组件默认按压态；`applyShadow` 与自定义 `shadow` 二选一 |
| 功耗红线 | 控制面积与层数、禁止材质嵌套、禁止与 `backgroundBlurStyle` 叠加、不要覆盖视频/动图/动画、弹窗尺寸受控 |
| 官方最佳实践 | HDS 组件（HdsNavigation/HdsTabs）+ ADAPTIVE；悬浮底栏 + MiniBar + 智感握姿；标题栏 STACK/渐变模糊/动态显隐 |
| 典型场景 | 底栏 `barFloatingStyle({ systemMaterial })` + `barOverlap(true)`；标题栏内搜索框/分类项 `systemMaterial` + `contentStartOffset` |

### 智感握姿

| 项目 | 结论 |
|------|------|
| 组件原生 | HdsTabs 悬浮态 `barFloatingStyle.adaptToHandedness = true`（6.1.0(23)+）；普通 Tabs 同名字段（26.0.0+） |
| 自定义感知 | `motion.on('operatingHandChanged' / 'holdingHandChanged')`，操作手 API 15+，握持手 API 20+ |
| 权限 | `ohos.permission.DETECT_GESTURE`：normal、system_grant（安装即授予，无弹窗）、API 20+ |
| 硬件限制 | 部分机型不支持，`canIUse('SystemCapability.MultimodalAwareness.Motion')` 为 false 或返回 801；8mm 边缘、握姿、保护壳厚度、横竖屏异常姿态等均影响识别 |
| 设计规范 | 仅高频操作/浮动按钮/底栏接入；左右切换用移出/移入过渡（官方弹簧曲线），低频/广告不接 |

## 目标 / 非目标 / 反目标

### 目标

1. **底栏空间化**：phone + tablet 首页底部导航改为悬浮胶囊，获得沉浸光感材质，并支持交互手左右跟随。
2. **顶栏空间化**：使用 `OhNavBar` 的常规页面，顶栏进入 `Navigation` 标题栏生效范围并获得材质；状态栏区域不出现新的颜色带。
3. **弹窗/菜单空间化**：自定义弹窗、AlertDialog、菜单、Toast 获得与系统一致的材质；不改变业务。
4. **品牌控件保护**：Slider/Toggle/Select 保持现有品牌色，不被系统材质替换。
5. **智感握姿**：底栏原生跟手；phone 首页右下角快捷按钮自定义跟手；不支持机型静默降级。
6. **功耗可控**：材质只出现在底栏、顶栏、弹窗/菜单；正文、视频、动图不设材质；无嵌套、无模糊叠加。
7. **多端一致**：三套皮肤 × 深浅色 × AMOLED、phone/tablet 均验证通过。

### 非目标

- 不把 `@ohos.router` 迁移到系统路由表 / `NavPathStack`；不做 HdsNavigation/HdsNavDestination 全量替换。
- 不替换全部 ArkUI 组件为 HDS 组件；HdsTabs 只用于底部导航。
- 不做正文卡片、视频画面、播放器控件上的材质。
- 不改变播放器全屏逻辑、数据层、业务接口。
- 不引入 HDS MiniBar/听视频迷你栏（后续可作为独立需求）。
- 不为沉浸光感/智感握姿增加应用内开关（跟随系统设置与硬件能力）。
- 不改变首页搜索栏的隐藏交互；首页搜索栏本轮不进入标题栏。

### 反目标

- 材质导致文字/图标可读性下降，或出现明显色偏。
- 悬浮底栏遮挡列表最后一项、首页快捷按钮或输入栏。
- 跟手切换造成 UI 抖动/闪烁/误触。
- 低端设备强行开启高等级材质导致卡顿、发热。
- 为了材质破坏现有皮肤体系与品牌色。

## 现状与差距

- 双 entry：`product/phone`、`product/tablet`，`compatibleSdkVersion/targetSdkVersion = 26.0.0`。
- phone `Index` / tablet `Index` 均为普通 `Tabs` + 自定义 `TabBuilder`（`backgroundColor(theme.pageBg)` + 顶部分割线）。
- 22 个 phone 页面走 `@ohos.router`，18 处使用 `OhNavBar`；无 Navigation/NavDestination、无 HDS、无 motion。
- 主题：`ThemeManager` + `theme`（`@ObservedV2` 运行时色板），三套皮肤 × 浅/深，颜色为硬编码 hex；`setColorMode` 支持应用内强制深/浅。
- 已有沉浸成果：系统栏透明、窗口底色 pageBg、`OhNavBar` 用 `.background()` 延伸进状态栏；视频/图库特殊处理。
- 关键差距：
  1. 顶栏不在 Navigation 标题栏 → 不加结构改造，顶栏/搜索栏材质一定不生效。
  2. 底栏非悬浮 → 无材质、无跟手；改悬浮后 TabBuilder 实底/分割线、列表底部 inset、首页快捷按钮位置都需要重排。
  3. `colorInvert` 对硬编码主题色无效；材质深浅跟随系统，app 强制深/浅色时可能不一致，需要真机验证与兜底。
  4. 全局 `enable` 会把 Slider/Toggle/Select 变成系统材质（播放器进度条、设置开关品牌感丢失）→ 采用 `default` + 按组件开关。
  5. 自定义弹窗有自绘背板/底部对齐，需逐个确认；`customStyle = true` 的场景官方明确不支持材质。

## 考虑过的方案

- **方案 A · 轻量闭环（未选）**：普通 Tabs 悬浮 + systemMaterial + adaptToHandedness；弹窗/Toast 选择性材质；首页快捷按钮 motion。风险最低，但顶栏无光感，只能算"底栏 + 弹窗"适配。
- **方案 B · 分层完整（已选定）**：底栏 HdsTabs 悬浮 + 材质 + 跟手；常规页用「每页 Navigation 壳 + `OhPageTitle`」获得顶栏材质；弹窗/菜单按组件材质；首页快捷按钮自定义跟手；配套降级与功耗控制。中风险，分阶段实施。
- **方案 C · 全量 HDS 迁移（未选）**：HdsNavigation/HdsNavDestination + 系统路由表迁移全部页面。最贴近官方样板，但返回栈、深链、全屏视频、22+ 页面全部要重做，回归风险最高。

选择 B 的原因：在可控改造范围内覆盖官方定义的两项能力；保留现有 router 栈与自绘顶栏结构，只把它"放进" Navigation 标题栏生效范围；HDS 只在收益最高的底栏使用。

## 设计树

```
空间化适配
├─ 沉浸光感
│  ├─ 底栏（HdsTabs 悬浮胶囊）
│  │  ├─ systemMaterialEffect ADAPTIVE（HDS） / systemMaterial（普通 Tabs 回退）
│  │  ├─ 透明 TabBuilder（去实底/去分割线）
│  │  ├─ 底部蒙层 + 内容 inset
│  │  └─ 平板居中胶囊
│  ├─ 顶栏（每页 Navigation 壳 + OhPageTitle）
│  │  ├─ Navigation + 自定义 title builder
│  │  ├─ OhNavBar 透明模式 + 标题栏材质
│  │  ├─ 状态栏材质覆盖（失败回退实底延伸，不出现色带）
│  │  └─ 不支持设备回落实底顶栏
│  ├─ 弹窗/菜单
│  │  ├─ CustomDialog（ULTRA_THICK）
│  │  ├─ AlertDialog/Toast（default 模式默认材质）
│  │  └─ bindMenu/bindContextMenu（THICK）
│  └─ 品牌控件保护
│     ├─ Slider 保持品牌色
│     ├─ Toggle 保持品牌色
│     └─ Select 保持品牌色
└─ 智感握姿
   ├─ 底栏 adaptToHandedness（零代码）
   └─ 首页右下角快捷按钮（自定义 motion）
      ├─ 操作手订阅 + 权限
      ├─ 左右镜像 + 弹簧过渡
      └─ 不支持/异常静默降级
```

## 详细设计

### 1. 材质基础设施（common）

新增 `common/src/main/ets/spatial/SpatialMaterial.ets`：

- `isImmersiveSupported(): boolean`：`uiMaterial.isImmersiveMaterialSupported()` 结果缓存；首次调用记录 `getGlobalMaterialLevel()` 日志，便于现场判断设备档位。
- `tabBar(): uiMaterial.ImmersiveMaterial`：`style: THIN`（低算力自动降级），`interactive: true`，`lightEffect: { color: <主题高光色> }`；不设 `applyShadow`（底栏不需要阴影）。
- `titleBar(): uiMaterial.ImmersiveMaterial`：`style: THIN`，`interactive: false`。
- `dialog(): uiMaterial.ImmersiveMaterial`：`style: ULTRA_THICK`。
- `menu(): uiMaterial.ImmersiveMaterial`：`style: THICK`。
- `empty()`：`uiMaterial.Material.empty`，用于未来全局 `enable` 时保护品牌控件。
- 所有工厂在 `isImmersiveSupported()` 为 false 时返回 `undefined`，调用方回落现有实底样式。
- HDS 底栏使用 `hdsMaterial.SystemMaterialParams { materialType: ADAPTIVE, materialLevel: ADAPTIVE }`，不经过上述工厂。

主题配套：

- 新增 `ThemeUtil.withAlpha(hex, alpha)`（或 `SpatialTheme`）生成底栏蒙层色：`theme.pageBg` + 80% alpha；AMOLED 深色为 `#CC000000`。
- 仅用于 `barFloatingStyle.maskColor` / HDS `gradientMask`，不改皮肤定义文件。

应用级开关决策：

- **保持 `default`**（不写 metadata）。理由：`default` 下 AlertDialog/Toast 在无背景/模糊/阴影时已默认材质；Slider/Toggle/Select 不会自动材质，品牌色不被替换。
- 需要材质的组件全部走组件级显式设置；未来若要全局 `enable`，必须同时给 Slider/Toggle/Select 设置 `Material.empty`，不在本轮范围。

### 2. 底栏（phone/tablet Index）

主选 **HdsTabs**（官方 HDS 路径），回退 **普通 Tabs 26**（spike 失败时）。

HdsTabs 版本：

```ts
HdsTabs({ controller: this.tabsController }) {
  TabContent() { HomeView() }.tabBar(this.TabBuilder(...))
  // ...
}
.scrollable(false)
.barMode(BarMode.Fixed)
.barPosition(BarPosition.End)
.barOverlap(true)
.vertical(false)
.barFloatingStyle({
  adaptToHandedness: true,
  barBottomMargin: 12,
  gradientMask: { color: SpatialTheme.bottomMask(), height: 96 },
  systemMaterialEffect: {
    materialType: hdsMaterial.MaterialType.ADAPTIVE,
    materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE,
  },
})
```

普通 Tabs 回退：

```ts
.barFloatingStyle({
  adaptToHandedness: true,
  barBottomMargin: 12,
  maskColor: SpatialTheme.bottomMask(),
  systemMaterial: SpatialMaterial.tabBar(),
})
.barOverlap(true)
```

共同要求：

- TabBuilder 去掉 `backgroundColor(theme.pageBg)` 与顶部分割线，改为透明；图标/文字选中色仍用 `theme.brandPrimary`，未选中 `theme.tabInactive`。
- 保留 `onTabBarClick` 立即同步选中态（HdsTabs 已确认有该回调）。
- phone：3 个页签；tablet：3 个页签，删除 `barWidth('320')`，由 HDS/浮动规则自动居中（3 个页签约 248/272vp）。
- `barBottomMargin` 以当前"组件安全区布局"为准取 12vp（内容已避让系统导航条，不再叠加导航条高度）；spike 时在真机确认，必要时改为 8/16。
- 内容 inset：定义 `SPATIAL_TAB_BAR_INSET = 88vp`（胶囊高度约 56 + 底距 12 + 呼吸 20）。
  - `Recommend` / `Popular` / `BingeWatch` / `Moments` 的 List 增加 `.contentEndOffset(SPATIAL_TAB_BAR_INSET)`（若库包装层不支持，则在 `customList` 末尾加占位 `ListItem`）。
  - `Mine` 等非 List 滚动内容增加底部 padding。
  - 首页 `HomeQuickActions` 的 `bottom` margin 改为 `16 + SPATIAL_TAB_BAR_INSET`。
  - tablet 同步。
- 蒙层：`maskColor`/`gradientMask` 使用主题 pageBg 的半透明值，保证 AMOLED/深海蓝皮肤下不出现系统默认灰白渐变。
- 不在底栏使用 `barBackgroundColor` / `barBackgroundBlurStyle`（会遮挡材质、增加功耗）。
- 不启用 HDS MiniBar / 图标出血；后续独立需求再评估。

### 3. 顶栏（common + 常规页面）

**关键约束（项目既有坑）**：本项目多处注释已确认，`@Builder` 以引用传给子组件的 `@BuilderParam` 后，构建器内 `this` 指向子组件（`SearchResult.ets:73`、`UserSpace.ets:144`、`ReplyDetail.ets:94`、`VideoReply.ets:159`）。因此**不能**做一个带 `@BuilderParam content` 的 `OhPageScaffold` 来包页面内容，否则所有页面的 `this.state`/方法会失效。顶栏改为"每页 Navigation 壳 + 共享标题组件"：

- 新增 `common/src/main/ets/components/base/OhPageTitle.ets`：只渲染「状态栏内边距 + OhNavBar + 材质/回落背景」，不接收页面内容。
- 每个页面在自己的 `build()` 里用 `Navigation` 包住原有内容；`title(this.NavTitleBar, ...)` 的 builder 是页面自己的方法，`this` 仍指向页面。
- `OhNavBar` 增加 `transparent` 与右槽参数（`rightText` / `rightColor` / `showRight` / `onRightClick`），用参数而不是 builder 传递，避免 `this` 绑定问题。

页面壳结构（每页复制，`NavTitleBar` 为页面 `@Builder`）：

```ts
build() {
  Navigation(this.pageNavStack) {
    Column() { /* 原页面内容，去掉 OhNavBar */ }
  }
  .mode(NavigationMode.Stack)
  .hideNavBar(false)
  .hideToolBar(true)
  .hideBackButton(true)
  .title({ builder: this.NavTitleBar, height: SpatialLayout.TITLE_BAR_HEIGHT }, { barStyle: BarStyle.STANDARD })
  .expandSafeArea([], [])
  .ignoreLayoutSafeArea(
    SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? [LayoutSafeAreaType.SYSTEM] : [],
    SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? [LayoutSafeAreaEdge.TOP] : [])
  .background(SpatialLayout.titleFallback(false))
  .width('100%')
  .height('100%')
}

@Builder
NavTitleBar() {
  OhPageTitle({ title: '关于', isBack: true })
}
```

- 每页新增 `private pageNavStack: NavPathStack = new NavPathStack();`，只作为 Navigation 的宿主，不接管路由。
- **已踩坑（About spike）**：`.title(builder, options)` 是"标题内容"重载，Navigation 仍会套一层默认标题栏；在本项目的组件安全区窗口下，TitleBar 实测 388px，OhNavBar 被压到 28px。必须用 `NavigationCustomTitle`：`.title({ builder: this.NavTitleBar, height: SpatialLayout.TITLE_BAR_HEIGHT }, { barStyle: BarStyle.STANDARD })`，TitleBar 实测 164px（约 55vp），标题/返回正常。
- **安全区默认值坑**：Navigation 从 API 11 起默认 `expandSafeArea([SYSTEM, KEYBOARD, CUTOUT], [TOP, BOTTOM])`。页面壳必须显式 `.expandSafeArea([], [])` 关闭默认扩展；否则内容会钻到导航条/键盘下，破坏 v0.7 的组件安全区布局。
- 本轮用 `BarStyle.STANDARD`：内容自然落在标题栏下方，避免 14 个页面逐页补 `contentStartOffset`；材质仍生效。`STACK` + 内容穿透作为 Phase 3 可选优化。
- 首选/回退用 `SpatialLayout.USE_EDGE_TO_EDGE_TITLE: boolean` 集中控制：spike 后默认 `false`（见下条），页面壳与 `OhPageTitle` 自动走回退；若未来改为全屏窗口布局，再设 `true` 并把 `TITLE_BAR_HEIGHT` 加上状态栏高度。
- `OhPageTitle` 结构：`Column { OhNavBar({ ..., transparent: materialOn }) }`，`.padding({ top: USE_EDGE_TO_EDGE_TITLE ? statusBarHeightVp : 0 })`，`.background(fallbackColor)`，最后 `.systemMaterial(SpatialMaterial.titleBar())`。
- `fallbackColor`：`usePageBg ? theme.pageBg : (bgColor ?? theme.surface)`；与现有 `OhNavBar` 逻辑一致。
- `OhNavBar` 新增 `transparent?: boolean`：为 true 时去掉 `.background()`、底部分割线与阴影，只保留内容；材质由 `OhPageTitle` 承担。
- 右槽参数：`rightText?: string`、`rightColor?: ResourceColor`、`showRight?: boolean`、`onRightClick?: () => void`；`History` 用这些参数渲染「清空」，替代页内自绘 `HeaderBar`；不影响现有无右槽页面。
- 不支持材质时：`transparent` 传 false，`SpatialMaterial.titleBar()` 返回 `undefined`（`default` 模式下不生效），回到现有实底顶栏 + 分割线/阴影，视觉不回退。
- 状态栏区域（About spike 定案：回退）：本项目窗口是组件安全区布局，页面根被限制在安全区内，`ignoreLayoutSafeArea` 无法把 Navigation 扩进状态栏；材质铺进状态栏需要全屏窗口布局（会推翻 v0.7 的组件安全区方案，不在本轮）。因此 `USE_EDGE_TO_EDGE_TITLE=false`：页面 Navigation 用 `.background(SpatialLayout.titleFallback(...))` 把状态栏区域画成 `fallbackColor` 实底，材质只覆盖 48vp 标题栏。实测状态栏 #1E1E1E（surface）→ 标题栏 #2D2D2D（材质）→ 内容 #121212（pageBg），无 pageBg 色带；系统栏图标继续用 `theme.textPrimary`。
  - 状态栏高度仍写入 `AppStorage('ohBiliStatusBarHeightVp')`，供未来全屏方案使用；回退路径 `OhPageTitle` 顶部 padding 为 0（`USE_EDGE_TO_EDGE_TITLE=false`）。
  - 未来 Phase 3 若要材质铺满状态栏，需把窗口改为全屏布局并重做页面避让（独立项目，不在本轮）。
- `History` 接入方式：删除页内 `HeaderBar()`，在 `NavTitleBar` 里用 `OhPageTitle({ title: '历史记录', rightText: '清空', rightColor: theme.danger, showRight: this.loginState && this.source().totalCount() > 0, onRightClick: () => this.confirmClear() })`；点击逻辑原样保留。
- `OhNavBar` 内仍用 `router.back()`。spike 必须验证系统返回手势、`router.back()`、页面转场不受影响。
- 页面接入方式：把原根 `Column` 中的 `OhNavBar` 移入页面的 `NavTitleBar`，其余内容原样放进 `Navigation` 的 content；不做 content builder 透传。

接入范围（第一批）：

- phone：About、Setting、Feedback、LogDetail、Login、Favorite、FavDetail、WatchLater、OfflineCache、History、FollowList、UserSpace、Chat、Moments。
- tablet：与 phone 同名的 About、Feedback、LogDetail、Setting、Moments 等。
- 排除：Splash、Video、Gallery、Bangumi（播放器/全屏链路）；Index、Mine（无标准顶栏）；Message、Search、TopSearch、SearchResult（自定义顶栏/搜索栏，第三阶段再评估）。
- 每批接入后跑一遍该页的返回、滚动、弹窗、键盘（Chat）与安全区检查。

**门禁**：About 单页 spike 已发现 `.title(builder)` 的双层标题栏/安全区叠加，并用 `NavigationCustomTitle { builder, height: 48 }` + `Navigation.background(titleFallback)` 修正；标题/返回/滚动/返回手势通过，状态栏区域为 surface 实底。若后续页面仍出现布局回归，再触发"顶栏层降级为保持现有 OhNavBar 实底"的门禁；设计不因为门禁失败而返工底栏。

### 4. 弹窗 / 菜单 / Toast

- `CustomDialog`：`CoinDialog`、`FavFolderDialog`、`QualitySelectDialog` 三者的 `CustomDialogControllerOptions` 都增加 `systemMaterial: SpatialMaterial.dialog()`（ULTRA_THICK）；三处打开点均在 `VideoTopBar`。不设置 `customStyle`。
- 三者根内容当前都有 `.backgroundColor(theme.surfaceElevated)`（`CoinDialog.ets:88`、`VideoDialogs.ets:134`、`VideoDialogs.ets:288`），会遮挡材质。改为条件背景：材质可用时 `Color.Transparent`，不可用/低算力时 `theme.surfaceElevated`（保持现有观感）。保留 `borderRadius`/宽度/内边距。
- `AlertDialog`：现有 9 处均未设置背景/模糊/阴影，`default` 模式下应自动获得材质；验证后如未生效，再在 `AlertDialog.show` 参数中显式加 `systemMaterial: SpatialMaterial.dialog()`。
- `Toast`：现有调用均为默认 `showToast`，无背景/模糊/阴影，`default` 模式下默认材质；不改调用点。
- 菜单：
  - `FavDetail` 排序菜单、`Setting` 皮肤菜单、`RecommendItem` 不喜欢菜单、`ReplyItem` 长按菜单，改为带 options 的重载并传 `{ systemMaterial: SpatialMaterial.menu() }`。
  - 不设置 `backgroundColor`/`backgroundBlurStyle`；若已有自定义背景，先移除再启用材质。
- 不支持材质/低算力：工厂返回 undefined，弹窗/菜单保持现有系统默认外观。
- 功耗：不新增大面积弹窗；不把材质加在弹窗内容层（会遮挡）。

### 5. 品牌控件保护

- 保持 `default` 模式，不写 `ohos.arkui.UIMaterial.state`。
- Slider（设置页 3 处、播放器进度/音量 6 处）、Toggle（设置开关）、Select（当前无）不设置 `systemMaterial`，保持品牌色与现有交互。
- 若后续产品要求应用级 `enable`，必须同步对这些控件设置 `uiMaterial.Material.empty`，并重新跑设置页/播放器视觉回归。

### 6. 智感握姿

底栏：

- `adaptToHandedness: true`，零代码；依赖硬件，无权限。
- 若 HdsTabs 回退到普通 Tabs，同名字段仍可用（API 26）。

首页快捷按钮（`HomeQuickActions`）：

- 新增 `common/src/main/ets/spatial/HandednessService.ets`：
  - `canIUse('SystemCapability.MultimodalAwareness.Motion')` 检查；
  - `motion.on('operatingHandChanged', cb)` 订阅操作手（与底栏跟手语义一致）；`aboutToDisappear` 时 `off`；
  - 维护 `isRightHand: boolean`（默认 true），通过 `@ObservedV2` 单例或 AppStorage 暴露；
  - catch 中处理 801/权限异常，静默回退，不弹提示；
  - 订阅只在 Home 可见时建立，避免全局常驻耗电。
- 权限：仅 phone `module.json5` 增加 `ohos.permission.DETECT_GESTURE`（normal/system_grant；自定义快捷按钮仅 phone 使用），`reason` 用新增字符串资源，`usedScene` 指向 PhoneAbility，`when: inuse`。tablet 底栏跟手走组件原生能力，不需要该权限。
- UI：
  - `HomeQuickActions` 根据 `isRightHand` 切换左右对齐与 `translate.x` 方向；展开/收起、角标箭头旋转同步镜像。
  - 左右切换使用官方弹簧曲线：首次出场 `interpolatingSpring(0, 1, 200, 17)`，侧边绕行 `interpolatingSpring(0, 1, 170, 17)`。
  - 位置在悬浮底栏之上（`bottom = SPATIAL_TAB_BAR_INSET + 16`），避免与胶囊重叠。
  - 保留现有 `HitTestMode.Transparent` 外层，避免拦截列表手势。
- 范围：仅底栏 + phone 首页快捷按钮；播放器、正文、低频入口不接（官方约束：不要覆盖视频/动画，低频不接）。
- tablet 当前 `Home` 没有快捷按钮组件，本轮**不新增** tablet 快捷按钮；tablet 只保留底栏原生跟手。若产品后续要求，再按同一服务扩展。

### 7. 皮肤 / 深浅色 / 可读性

- 材质跟随系统/应用颜色模式；必须在三套皮肤 × 强制浅色/深色下验证。
- 底栏/顶栏用 `THIN`；菜单 `THICK`；弹窗 `ULTRA_THICK`。不在正文用材质。
- 不依赖 `colorInvert`（主题色是硬编码 hex）。标题/底栏文字继续用 `theme.textPrimary` / `theme.brandPrimary`，逐皮肤检查对比度。
- 若深色皮肤下标题材质对比度不足：给 `ImmersiveMaterial` 加半透明 `materialColor`（如 `#33121212`），禁止使用不透明颜色。
- 材质组件不再设置自定义 `shadow`；需要阴影时用 `applyShadow` 默认值。
- 底栏蒙层颜色取主题 pageBg 半透明，AMOLED 深色取 `#CC000000`，避免系统默认浅色渐变。

### 8. 功耗与性能

- 材质只出现在：底栏胶囊、48vp 顶栏、弹窗、菜单。
- 禁止材质嵌套（TitleBar 只在最外层设置一次）；禁止与 `backgroundBlurStyle`/`backgroundEffect` 叠加。
- 不在视频、GIF、自动播放动画、滚动中的封面图上设置材质。
- HdsTabs 可评估 `thermoCtrl: true`（温控）与 `barOpacity`，默认先不开启，避免改变观感；spike 记录帧率/发热。
- 低算力/中算力由系统自动降级；不手动指定 `EXQUISITE`。
- 验证首页连续滚动 1 分钟无掉帧；如出现卡顿，优先把底栏材质从 THIN 降为 ULTRA_THIN 或关闭 `interactive`。

### 9. 兼容与降级

- `uiMaterial.isImmersiveMaterialSupported()` 为 false：底栏/顶栏/弹窗/菜单全部回落实底样式；底栏仍保留悬浮布局与跟手（布局能力不依赖材质）。
- HDS 组件在 TV 无效果；本项目只发布 phone/tablet，不做 TV 适配。
- `motion` 不可用/801：快捷按钮固定在右手侧，底栏 `adaptToHandedness` 由系统自动无效，不报错。
- 旋转/分屏：`barBottomMargin`、蒙层、内容 inset 使用 vp 常量；顶栏首选路径依赖 `ohBiliStatusBarHeightVp` 随窗口避让区更新，回退路径沿用 v0.7 安全区布局。
- 主题切换：材质自动跟随；蒙层色通过 `theme.pageBg` 实时读取（不在 build 外静态缓存字符串）。

### 10. 实施阶段

**Phase 0 · Spike（门禁）**

1. About 页接入「Navigation 壳 + `OhPageTitle`」，分别验证两条顶栏路径：
   - 首选：`ignoreLayoutSafeArea` 让材质铺进状态栏，检查状态栏图标对比度、旋转/分屏后高度更新、返回手势/`router.back()`；
   - 回退：v0.7 背景延伸 + 实底状态栏带，确认无色带。
   记录哪条路径通过，作为批量接入的依据。
2. phone Index 接 HdsTabs 悬浮 + 自定义 TabBuilder + 材质 + `adaptToHandedness`，验证胶囊宽度/高度、蒙层、列表 inset、快捷按钮位置。
3. `HomeQuickActions` 接 `HandednessService`，验证左右切换动画、801 降级。
4. 三套皮肤 × 强制深浅色检查材质与对比度。

Spike 结论决定：HdsTabs 是否保留 / 顶栏层是否继续。失败时按第 3、2 节的回退路径降级。

**Phase 1 · 底栏 + 智感**

- phone/tablet Index 悬浮底栏、材质、跟手、蒙层、内容 inset、快捷按钮位置与跟手。
- 权限与字符串资源。

**Phase 2 · 顶栏 + 弹窗/菜单**

- `OhPageTitle` + 每页 Navigation 壳接入第一批页面（About 已验证后批量）。
- 状态栏高度状态（AppStorage + Ability 回调）与 `ignoreLayoutSafeArea` 首选路径；spike 失败则切回退路径。
- CustomDialog/菜单材质；AlertDialog/Toast 验证；三个自定义弹窗条件背景。
- 每页回归返回、滚动、弹窗、键盘、安全区。

**Phase 3 · 收尾与可选增强**

- 平板全量验证、分屏/旋转。
- 若 Phase 2 顶栏回退，则在此评估 `ignoreLayoutSafeArea`。
- 可选：首页搜索栏/搜索页进入标题栏；HDS MiniBar。

## 验证矩阵

| 维度 | 用例 |
|------|------|
| 设备 | nova 14 Ultra（phone，真机）；tablet 模拟器/真机 |
| 皮肤 | B站粉浅/深、深海蓝浅/深、AMOLED 深、AMOLED 浅（回落粉浅） |
| 颜色模式 | 跟随系统浅/深、应用强制浅色、应用强制深色 |
| 系统设置 | 沉浸光感强/均衡/弱/关闭；智感握姿开/关/机型不支持 |
| 页面 | Index 三 tab、Moments、About、Setting、History（右槽「清空」）、FavDetail、Chat、UserSpace、Video 评论区、Bangumi |
| 弹层 | CoinDialog、FavFolderDialog、QualitySelectDialog、AlertDialog、Toast、排序菜单、皮肤菜单、评论长按菜单 |
| 布局 | 列表最后一项不被胶囊遮挡；phone 快捷按钮在胶囊上方且随左右手镜像；底栏不抖动；旋转/分屏不复位 |
| 顶栏 | 首选：材质覆盖状态栏 + 48vp 标题栏，状态栏图标可读；回退：状态栏为 `fallbackColor` 实底且与标题衔接无色带；两条路径都不支持材质时回到实底+分割线 |
| 交互 | 底栏点击/滑动切换；返回手势；键盘（Chat）；跟手左右切换动画；不支持机型固定右侧；History 清空条件显示与点击 |
| 功耗/性能 | 首页连续滚动 1 分钟；材质只出现在底栏/顶栏/弹层；无嵌套/无模糊叠加 |

## 风险与开放问题（由实施者决定）

1. **HdsTabs 自定义 TabBuilder 兼容性**：HdsTabs 文档以 `BottomTabBarStyle` 为主，需 spike 确认 PNG 图标 + 自定义布局不被 HDS 样式覆盖；失败则回退普通 Tabs 26。
2. **Navigation 自定义 title + systemMaterial 的稳定性**：需 spike 确认材质不被 Navigation 默认背板遮挡、返回手势不被空栈拦截；失败则顶栏层降级为实底。
3. **材质深浅与应用强制深浅的一致性**：`setColorMode` 后材质是否跟随应用模式需真机确认；不一致时用半透明 `materialColor` 兜底。
4. **底栏 inset 具体值**：`SPATIAL_TAB_BAR_INSET = 88vp` 为估算，spike 按实际胶囊高度/底距校准。
5. **`barBottomMargin`**：当前为组件安全区布局，取 12vp；若后续改为全屏布局，需改用导航条高度。
6. **菜单 options 重载**：`bindMenu`/`bindContextMenu` 带 options 的重载需逐处编译验证；不可用则菜单保持默认外观。
7. **平板 HDS 布局**：3 个页签的胶囊宽度/居中规则需真机确认；必要时用 `barFloatingStyle.barWidth` 固定。
8. **首页快捷按钮与底栏的层级**：快捷按钮在浮层、底栏在 Tabs 内，需确认点击与动画不被裁剪；必要时把快捷按钮移到 Index 层。
9. **状态栏材质铺满的稳定性**：首选 `ignoreLayoutSafeArea` + 状态栏高度状态；需重点验证旋转/分屏/折叠屏/全屏视频切换。失败时回退实底带，不阻塞底栏交付。
10. **History 右槽回归**：`OhNavBar` 新增右槽后需回归所有无右槽页面（间距/标题居中/返回），确认默认空槽不改变现有布局。

## 2026-12-27 视觉修正（实机反馈）

实机显示 STANDARD 平铺标题栏没有内容从下方滚过，系统材质只形成一条比状态栏更亮的玻璃带；材质边缘高光/阴影让顶栏看起来"浮"在页面上。`OhNavBar` 返回图标是固定 `#212121` PNG，在深色材质上几乎不可见。

最终修正：

- 标题栏不再使用 `systemMaterial`；`OhPageTitle` 回退为实底 `OhNavBar`（surface/pageBg，与状态栏连续），底栏、弹窗、菜单继续使用沉浸光感。
- `SpatialMaterial.titleBar()` 保留给未来 STACK/全屏标题栏方案，当前未使用。
- 新增 `ic_page_back_light.png`（白色），`OhNavBar`/`SearchBar`/`TopSearch` 按 `theme.isDark` 在白色与深色图标间切换；`theme` 新增 `@Trace isDark` 保证深浅切换响应。
- 验证：深色顶栏 `#1E1E1E`、状态栏同色，返回图标白色可见；浅色顶栏 `#FFFFFF`、返回图标深色可见；Moments 页面底色顶栏连续无色带。

## 2026-12-27 富媒体渲染修正（评论区/私信）

实机反馈评论区与私信中的图片/表情均以 `[图片]`、`[doge]` 文本显示。排查与修正：

- 评论接口 `content.pictures`（兼容 `content.picture`）渲染缩略图；图片按 `img_width/img_height` 保持比例，单图/多图使用 `Flex(wrap)` 排列；正文为 `[图片]` 且有配图时隐藏占位文本。
- `ReplyTextParser` 在消息级 `emote` 缺失或未命中时回退 `DefaultEmotes`（227 个官方默认表情），评论与私信统一按 `[xxx]` 分段渲染；兼容 `meta.size` 大表情字段。
- 私信图片消息 `msg_type=2` 解析 `content` JSON 的 `url/width/height`，气泡按 180vp 宽等比显示缩略图；文本气泡改用 `Text` + `ImageSpan` 内联表情，保持自动宽度。
- 验证：真机 nova 14 Ultra 评论区 `[doge]`/`[笑哭]`/图片评论、私信 `[星星眼]` 与图片消息均正常渲染；`devecocli build --modules phone tablet` 通过。

## 关键文件清单

- common
  - `src/main/ets/spatial/SpatialMaterial.ets`（新增）
  - `src/main/ets/spatial/HandednessService.ets`（新增）
  - `src/main/ets/components/base/OhPageTitle.ets`（新增）
  - `src/main/ets/components/base/OhNavBar.ets`（transparent 模式 + 右槽）
  - `src/main/ets/components/home/HomeQuickActions.ets`（跟手 + 位置，phone）
  - `src/main/ets/components/home/HomePullToRefresh.ets`（如需 inset 适配）
  - `src/main/ets/theme/ThemeManager.ets` / `ThemeUtil.ets`（蒙层色）
  - `Index.ets`（导出）
- phone/tablet
  - `pages/Index.ets`（HdsTabs 悬浮）
  - `pages/Recommend.ets`、`Popular.ets`、`BingeWatch.ets`、`Moments.ets`（inset）
  - 第一批页面（About、Setting、Feedback、LogDetail、Login、Favorite、FavDetail、WatchLater、OfflineCache、History、FollowList、UserSpace、Chat）；其中 History 改用 OhPageTitle 右槽参数，不再自绘 HeaderBar；每页新增 Navigation 壳
  - `common/src/main/ets/components/video/VideoDialogs.ets`、`VideoTopBar.ets`（弹窗材质）
  - `common/src/main/ets/components/video/DefaultEmotes.ets`（新增，默认表情映射）
  - `common/src/main/ets/components/video/ReplyTextView.ets`、`ReplyItem.ets`、`ReplyResponse.ts`（评论图片/表情）
  - `common/src/main/ets/model/response/ChatMessagesResponse.ts`（私信图片/表情解析）
  - phone `pages/Chat.ets`（私信图片气泡与内联表情）
  - phone `module.json5`（DETECT_GESTURE）、`resources/*/element/string.json`（权限 reason）
  - `PhoneAbility.ets` / `TabletAbility.ets`（状态栏高度 AppStorage 更新、窗口尺寸/避让区回调）
- 文档
  - 本设计
  - 实施计划（writing-plans 产出）
