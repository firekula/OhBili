# 空间化适配（沉浸光感 + 智感握姿）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 按官方最佳实践为 OhBili 接入沉浸光感（悬浮底栏、材质顶栏、弹窗/菜单材质）与智感握姿（底栏跟手、首页快捷按钮跟手），并保持三套皮肤、深浅色、phone/tablet 的现有观感与性能。

**Architecture:** 以 `common` 新增 `SpatialMaterial` / `SpatialLayout` / `HandednessService` / `OhPageTitle` 四个基建为边界；底栏主选 HdsTabs（失败回退普通 Tabs 26），顶栏用「每页 Navigation 壳 + OhPageTitle」进入材质生效范围（避免 content `@BuilderParam` 的 `this` 绑定坑）；弹窗/菜单按组件显式开材质，应用级保持 `default`；智感握姿底栏走 `adaptToHandedness`，phone 首页快捷按钮走 `motion` 自定义感知。

**Tech Stack:** ArkTS / ArkUI API 26、`@kit.ArkUI`（`uiMaterial`）、`@kit.UIDesignKit`（`hdsMaterial` / `HdsTabs`）、`@kit.MultimodalAwarenessKit`（`motion`）、`@ohos.router`、Hvigor / devecocli。

**Spec:** `docs/superpowers/specs/2026-12-26-spatial-ui-immersive-light-smart-reach-design.md`

## Global Constraints

- `compatibleSdkVersion` / `targetSdkVersion` 均为 `26.0.0`；不引入低于该版本的兼容分支。
- 应用级沉浸光感保持 `default`：不写 `ohos.arkui.UIMaterial.state` metadata；需要材质的组件走组件级显式设置。
- 材质只允许出现在：底栏胶囊、48vp 顶栏、弹窗、菜单。正文、视频、动图、封面图禁止设置 `systemMaterial`。
- 禁止材质嵌套；材质组件禁止再叠加 `backgroundBlurStyle` / `backgroundEffect`；不使用不透明 `materialColor`。
- Slider / Toggle / Select 不设置材质，保持品牌色。
- 顶栏与底栏文字/图标继续使用 `theme.*` 颜色；不依赖 `colorInvert`（主题色是硬编码 hex）。
- 验证门禁：`devecocli check arkts` 以当前基线（约 103 个已有 ERROR）为准，**不得新增**；`devecocli build --modules phone tablet` 必须成功。
- 真机验证优先 nova 14 Ultra（`54RUT25529005845`）；tablet 模拟器不可用时只做构建验证并记录。
- 提交：仅在用户明确要求提交时执行；消息用中文 Conventional Commits；不提交 `.homegraph/`、`.superpowers/`。
- 每个任务结束时更新执行台账 `.superpowers/sdd/2026-12-26-spatial-ui/progress.md`，用 `Ruling:` 记录 spike 结论与回退决定。
- 执行前从 `main` 创建 `feat/spatial-ui` 分支（按项目工作流；合并/推送仅在用户明确要求时执行）。

## Review Focus

1. **设备不支持沉浸材质**（`uiMaterial.isImmersiveMaterialSupported()` 为 false）：底栏/顶栏/弹窗/菜单必须回落实底样式，不能出现透明或白底，不能崩溃；由 Task 1/4/8 的降级检查覆盖。
2. **智感握姿不可用/801**（`canIUse('SystemCapability.MultimodalAwareness.Motion')` 为 false 或订阅抛错）：快捷按钮固定在右手侧，底栏跟手由系统无效，不能弹错误提示；由 Task 7 覆盖。
3. **应用强制深/浅色与材质深浅不一致**：三套皮肤 + 强制深/浅下顶栏/底栏文字必须可读；由 Task 4/5/14 的皮肤矩阵覆盖。
4. **旋转/分屏/折叠屏**：状态栏高度、底栏底距、列表 inset 不能残留旧值或遮挡；由 Task 3/4/14 覆盖。
5. **列表末项与首页快捷按钮被悬浮底栏遮挡**：末项可完整滚出、快捷按钮在胶囊上方且左右切换不越界；由 Task 6/7/14 覆盖。

---

## 文件结构

**新增（common）**

- `common/src/main/ets/spatial/SpatialMaterial.ets`：材质工厂与能力检测。
- `common/src/main/ets/spatial/SpatialLayout.ets`：底栏 inset/底距/蒙层/标题回落色常量。
- `common/src/main/ets/spatial/HandednessService.ets`：操作手订阅与 AppStorage 状态。
- `common/src/main/ets/components/base/OhPageTitle.ets`：材质标题栏内容组件（状态栏 padding + OhNavBar + 材质/回落背景），不接收页面内容。

**修改（common）**

- `common/Index.ets`：导出新增基建。
- `common/src/main/ets/components/base/OhNavBar.ets`：`transparent` 模式 + 右槽。
- `common/src/main/ets/components/home/HomeQuickActions.ets`：左右镜像 + 底栏上方定位。
- `common/src/main/ets/components/video/CoinDialog.ets`、`VideoDialogs.ets`、`VideoTopBar.ets`：弹窗材质与条件背景。
- `common/src/main/ets/components/home/RecommendItem.ets`、`common/src/main/ets/components/video/ReplyItem.ets`：菜单材质。

**修改（phone）**

- `product/phone/src/main/ets/pages/Index.ets`：HdsTabs 悬浮底栏。
- `pages/Home.ets`、`Recommend.ets`、`Popular.ets`、`BingeWatch.ets`、`Moments.ets`：底栏 inset 与快捷按钮定位。
- 第一批页面：`About`、`Setting`、`Feedback`、`LogDetail`、`Login`、`Favorite`、`FavDetail`、`WatchLater`、`OfflineCache`、`History`、`FollowList`、`UserSpace`、`Chat`、`Moments`。
- `product/phone/src/main/module.json5`、`resources/base/element/string.json`：DETECT_GESTURE。
- `PhoneAbility.ets`：状态栏高度 AppStorage 更新。

**修改（tablet）**

- `product/tablet/src/main/ets/pages/Index.ets`：HdsTabs 悬浮底栏。
- tablet 第一批页面：About、Feedback、LogDetail、Setting、Moments。
- `TabletAbility.ets`：状态栏高度 AppStorage 更新（若顶栏走 edge-to-edge）。

---

## Task 1: 空间化材质与布局基建

**Files:**
- Create: `common/src/main/ets/spatial/SpatialMaterial.ets`
- Create: `common/src/main/ets/spatial/SpatialLayout.ets`
- Modify: `common/Index.ets`
- Test: `devecocli check arkts` + `devecocli build`

**Interfaces:**
- Produces:
  - `SpatialMaterial.isSupported(): boolean`
  - `SpatialMaterial.tabBar(): uiMaterial.ImmersiveMaterial | undefined`
  - `SpatialMaterial.titleBar(): uiMaterial.ImmersiveMaterial | undefined`
  - `SpatialMaterial.dialog(): uiMaterial.ImmersiveMaterial | undefined`
  - `SpatialMaterial.menu(): uiMaterial.ImmersiveMaterial | undefined`
  - `SpatialMaterial.empty(): uiMaterial.Material`
  - `SpatialMaterial.hdsTabBarEffect(): SystemMaterialParams`（`SystemMaterialParams` 从 `@kit.UIDesignKit` 顶层导入，不在 `hdsMaterial` 命名空间下）
  - `SpatialLayout.TITLE_BAR_HEIGHT: number`（48）
  - `SpatialLayout.TAB_BAR_INSET: number`（88）
  - `SpatialLayout.TAB_BAR_BOTTOM_MARGIN: number`（12）
  - `SpatialLayout.QUICK_ACTION_GAP: number`（16）
  - `SpatialLayout.USE_EDGE_TO_EDGE_TITLE: boolean`（About spike 后为 false；全屏窗口方案再开）
  - `SpatialLayout.tabBarMask(): string`
  - `SpatialLayout.titleFallback(usePageBg: boolean, bgColor?: ResourceColor): ResourceColor`

- [ ] **Step 1: 写 `SpatialLayout` 的常量与蒙层/回落色**

`SpatialLayout.tabBarMask()` 规则：`theme.pageBg` 为 7 位 `#RRGGBB` 时返回 `'#CC' + pageBg.substring(1)`；否则返回 `'#CC000000'`。`titleFallback` 返回 `usePageBg ? theme.pageBg : (bgColor ?? theme.surface)`。`TITLE_BAR_HEIGHT = 48`。`USE_EDGE_TO_EDGE_TITLE` 在 About spike 后为 `false`（组件安全区布局无法把 Navigation 扩进状态栏），用于页面壳与 `OhPageTitle` 的首选/回退切换。

- [ ] **Step 2: 写 `SpatialMaterial` 工厂**

`isSupported()` 用 `uiMaterial.isImmersiveMaterialSupported()`，结果缓存在静态字段；首次调用用 `BLog.i` 记录 `uiMaterial.getGlobalMaterialLevel()`。四个工厂在 `isSupported()` 为 false 时返回 `undefined`；`tabBar` 用 `THIN` + `interactive: true` + `lightEffect: { color: <theme.brandPrimary 33% alpha> }`，`titleBar` 用 `THIN`，`dialog` 用 `ULTRA_THICK`，`menu` 用 `THICK`。`hdsTabBarEffect()` 返回 `{ materialType: hdsMaterial.MaterialType.ADAPTIVE, materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE }`。

- [ ] **Step 3: 导出**

在 `common/Index.ets` 增加 `export { SpatialMaterial } ...`、`export { SpatialLayout } ...`。

- [ ] **Step 4: 静态检查并构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/spatial/SpatialMaterial.ets common/src/main/ets/spatial/SpatialLayout.ets`

Expected: 不新增 ERROR（基线约 103）。

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`

Expected: BUILD SUCCESSFUL。

- [ ] **Step 5: 代码审查降级分支**

本任务不接线 UI；确认四个工厂在 `isSupported()` 为 false 时返回 `undefined`。首次真实调用与 hilog（`isImmersiveMaterialSupported` / `getGlobalMaterialLevel`）在 Task 4/5 验证。

- [ ] **Step 6: 提交（仅在用户明确要求时）**

```bash
git add common/src/main/ets/spatial/SpatialMaterial.ets common/src/main/ets/spatial/SpatialLayout.ets common/Index.ets
git commit -m "feat(spatial): 新增空间化材质与布局基建"
```

---

## Task 2: OhNavBar 透明模式 + 右槽；OhPageTitle

**Files:**
- Modify: `common/src/main/ets/components/base/OhNavBar.ets`
- Create: `common/src/main/ets/components/base/OhPageTitle.ets`
- Modify: `common/Index.ets`
- Test: `devecocli check arkts` + `devecocli build`

**Interfaces:**
- Consumes: `SpatialMaterial.titleBar()`、`SpatialLayout.titleFallback()`、`SpatialLayout.USE_EDGE_TO_EDGE_TITLE`、`theme`。
- Produces:
  - `OhNavBar({ title: string, isBack?: boolean, isTitleCenter?: boolean, bgColor?: ResourceColor, usePageBg?: boolean, shadowRadius?: number, transparent?: boolean, rightText?: string, rightColor?: ResourceColor, showRight?: boolean, onRightClick?: () => void })`
  - `OhPageTitle({ title: string, isBack?: boolean, isTitleCenter?: boolean, bgColor?: ResourceColor, usePageBg?: boolean, shadowRadius?: number, rightText?: string, rightColor?: ResourceColor, showRight?: boolean, onRightClick?: () => void })`
  - 每页壳：`Navigation(this.pageNavStack) { ... }.title(this.NavTitleBar, { barStyle: BarStyle.STANDARD })`

- [ ] **Step 1: 给 `OhNavBar` 加 `transparent`**

`transparent === true` 时：不设置 `.background()`、`.border()`、`.shadow()`；其余布局/字号/颜色不变。`transparent` 默认 `false`，现有调用零改动。

- [ ] **Step 2: 给 `OhNavBar` 加右槽参数**

在标题 Row 的 `Blank()` 后按 `showRight !== false && rightText != null` 渲染 `Text(rightText)`，颜色 `rightColor ?? theme.textPrimary`，点击调用 `onRightClick`；无右槽时不占位。**不使用 `@BuilderParam`**，避免 `this` 指向子组件。

- [ ] **Step 3: 写 `OhPageTitle`**

`OhPageTitle` 只渲染标题内容，不接收页面内容：

```ts
Column() {
  OhNavBar({ title: this.title, isBack: this.isBack, isTitleCenter: this.isTitleCenter,
    bgColor: this.bgColor, usePageBg: this.usePageBg, shadowRadius: this.shadowRadius,
    transparent: this.materialOn, rightText: this.rightText, rightColor: this.rightColor,
    showRight: this.showRight, onRightClick: this.onRightClick })
}
.width('100%')
.padding({ top: SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? this.statusBarHeightVp : 0 })
.background(SpatialLayout.titleFallback(this.usePageBg, this.bgColor))
.systemMaterial(SpatialMaterial.titleBar())
```

`materialOn = SpatialMaterial.isSupported()`；`statusBarHeightVp` 用 `@StorageProp('ohBiliStatusBarHeightVp')` 读取，默认 0。`aboutToAppear` 时若该值为 0，用 `WindowManager.getStatusBarAvoidHeight()` + `px2vp()` 兜底写入 AppStorage。

- [ ] **Step 4: 导出并构建**

Run: `devecocli check arkts`（两个改动文件）；`devecocli build --modules phone tablet`。

Expected: 不新增 ERROR，BUILD SUCCESSFUL。

- [ ] **Step 5: 提交（仅在用户明确要求时）**

```bash
git add common/src/main/ets/components/base/OhNavBar.ets common/src/main/ets/components/base/OhPageTitle.ets common/Index.ets
git commit -m "feat(navbar): 顶栏支持透明材质与右槽"
```

---

## Task 3: 状态栏高度状态（edge-to-edge 前置）

**Files:**
- Modify: `product/phone/src/main/ets/phoneability/PhoneAbility.ets`
- Modify: `product/tablet/src/main/ets/tabletability/TabletAbility.ets`
- Test: `devecocli check arkts` + `devecocli build`

**Interfaces:**
- Produces: `AppStorage('ohBiliStatusBarHeightVp'): number`，供 `OhPageTitle` 的 `@StorageProp` 读取。

- [ ] **Step 1: 写入初始值**

在 `onWindowStageCreate` 拿到主窗口后，用 `WindowManager.getStatusBarAvoidHeight()`（px）→ `px2vp()` 写入 `AppStorage.setOrCreate('ohBiliStatusBarHeightVp', value)`。若 Ability 内 `AppStorage` 不可用，改由 `Index` 的 `aboutToAppear` / `onAreaChange` 写入同一键，行为一致。

- [ ] **Step 2: 订阅窗口变化**

用 `window.on('windowSizeChange')` 与 `window.on('avoidAreaChange')` 重新计算并写入同一键；在 `onWindowStageDestroy` / `onDestroy` 注销。避免在回调里频繁写相同值（先比较）。

- [ ] **Step 3: 构建**

Run: `devecocli check arkts`（两个 Ability 文件）；`devecocli build --modules phone tablet`。

Expected: BUILD SUCCESSFUL。

- [ ] **Step 4: 提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/phoneability/PhoneAbility.ets product/tablet/src/main/ets/tabletability/TabletAbility.ets
git commit -m "feat(window): 同步状态栏避让高度到 AppStorage"
```

---

## Task 4: About 页接入顶栏材质（Spike 门禁）

**Files:**
- Modify: `product/phone/src/main/ets/pages/About.ets`
- Modify: `common/src/main/ets/spatial/SpatialLayout.ets`（仅在回退时改 `USE_EDGE_TO_EDGE_TITLE = false`）
- Test: 真机 nova 14 Ultra

**Interfaces:**
- Consumes: `OhPageTitle`、`SpatialMaterial`、`SpatialLayout`。
- Produces: 可复制的页面壳写法（后续 Task 10-13 沿用）。

- [ ] **Step 1: 给 About 加 Navigation 壳**

在 About 增加 `private pageNavStack: NavPathStack = new NavPathStack();`；`build()` 改为：

```ts
Navigation(this.pageNavStack) {
  Column() {
    // 原 About 内容（去掉 OhNavBar）
  }.width('100%').height('100%').backgroundColor(theme.pageBg)
}
.mode(NavigationMode.Stack)
.hideNavBar(false)
.hideToolBar(true)
.hideBackButton(true)
.title({ builder: this.NavTitleBar, height: SpatialLayout.TITLE_BAR_HEIGHT }, { barStyle: BarStyle.STANDARD })
.expandSafeArea([], []) // 关闭 Navigation 默认的 TOP/BOTTOM 安全区扩展
.ignoreLayoutSafeArea(
  SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? [LayoutSafeAreaType.SYSTEM] : [],
  SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? [LayoutSafeAreaEdge.TOP] : [])
.background(SpatialLayout.titleFallback(false))
.width('100%')
.height('100%')
```

并新增：

```ts
@Builder
NavTitleBar() {
  OhPageTitle({ title: '关于' })
}
```

`Scroll` 的 `layoutWeight(1)` 改为 `height('100%')` 或保持内容区自然填充；页面根背景仍为 `theme.pageBg`。本轮固定 `BarStyle.STANDARD`（内容自然在标题栏下方，不逐页补 `contentStartOffset`）；`STACK` 留作 Phase 3 可选。`.expandSafeArea([], [])` 必须保留——它关闭 Navigation 默认的 TOP/BOTTOM 安全区扩展，否则内容会钻到导航条/键盘下。

- [ ] **Step 2: 构建并安装**

Run: `devecocli check arkts`（About/SpatialLayout）；`devecocli build --modules phone tablet`；`devecocli run --skip-build --module phone --device 54RUT25529005845`。

- [ ] **Step 3: 验证首选路径**

检查：标题栏有玻璃材质；状态栏图标可读；状态栏区与标题栏无 pageBg 色带；滚动正常；返回手势与 `router.back()` 正常；旋转一次后状态栏高度/标题不重叠；进入设置等页面再返回正常。

- [ ] **Step 4: 失败则切回退路径**

About spike 实测：`.title(builder)` 会套默认标题栏（TitleBar 388px，OhNavBar 被压到 28px）；必须用 `NavigationCustomTitle { builder, height: 48 }`（TitleBar 约 164px）。组件安全区窗口下 `ignoreLayoutSafeArea` 无法把 Navigation 扩进状态栏，因此把 `SpatialLayout.USE_EDGE_TO_EDGE_TITLE` 定为 `false`，页面壳用 `.background(SpatialLayout.titleFallback(...))` 把状态栏区域画成 surface，材质只覆盖 48vp 标题栏；重跑 Step 3，确认"状态栏 surface、标题材质、无色带"。**不要逐页改 Navigation 属性。**

- [ ] **Step 5: 记录 Ruling**

在 `.superpowers/sdd/2026-12-26-spatial-ui/progress.md` 记录：edge-to-edge 是否通过、回退原因、设备与皮肤，以及可复制的页面壳写法。

- [ ] **Step 6: 提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/About.ets common/src/main/ets/spatial/SpatialLayout.ets
git commit -m "feat(spatial): About 页接入顶栏材质并验证状态栏路径"
```

**门禁：** 若 Navigation + 自定义 title + systemMaterial 完全不生效，停止顶栏批次，保留 About 现有实底顶栏；继续底栏/弹窗/智感任务，并在台账记录。

---

## Task 5: phone Index 悬浮底栏（Spike 门禁）

**Files:**
- Modify: `product/phone/src/main/ets/pages/Index.ets`
- Test: 真机

**Interfaces:**
- Consumes: `SpatialMaterial`、`SpatialLayout`、`@kit.UIDesignKit`。

- [ ] **Step 1: 改 HdsTabs**

导入 `HdsTabs`、`HdsTabsController`、`hdsMaterial`；`TabsController` 改 `HdsTabsController`；`Tabs` 改 `HdsTabs`。保留 `TabContent`、`TabBuilder`、`onTabBarClick`、`onChange`。

- [ ] **Step 2: 配置悬浮材质**

```ts
.barOverlap(true)
.vertical(false)
.barPosition(BarPosition.End)
.scrollable(false)
.barMode(BarMode.Fixed)
.barFloatingStyle({
  adaptToHandedness: true,
  barBottomMargin: SpatialLayout.TAB_BAR_BOTTOM_MARGIN,
  gradientMask: { color: SpatialLayout.tabBarMask(), height: SpatialLayout.TAB_BAR_INSET },
  systemMaterialEffect: SpatialMaterial.isSupported() ? SpatialMaterial.hdsTabBarEffect() : undefined,
})
```

- [ ] **Step 3: 去掉 TabBuilder 实底**

删除 `TabBuilder` 的 `.backgroundColor(theme.pageBg)` 与 `.border({ width: { top: 0.5 }, ... })`；图标/文字颜色保持现有逻辑。

- [ ] **Step 4: 构建与真机验证**

Run: `devecocli check arkts`（Index）；`devecocli build --modules phone tablet`；`devecocli run --skip-build --module phone --device 54RUT25529005845`。

检查：胶囊形态、材质可见、3 个页签点击/切换、底栏不遮挡内容、左右手切换位置变化、皮肤切换无实底残留。

- [ ] **Step 5: HdsTabs 失败则回退普通 Tabs**

若自定义 TabBuilder 被 HDS 样式覆盖或胶囊宽度异常：改回 `Tabs`，使用 `.barFloatingStyle({ adaptToHandedness: true, barBottomMargin: SpatialLayout.TAB_BAR_BOTTOM_MARGIN, maskColor: SpatialLayout.tabBarMask(), systemMaterial: SpatialMaterial.tabBar() })` + `.barOverlap(true)`；重跑 Step 4。

- [ ] **Step 6: 记录 Ruling 并提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/Index.ets
git commit -m "feat(index): 首页底部导航改为悬浮沉浸光感"
```

---

## Task 6: 底栏 inset 与快捷按钮定位

**Files:**
- Modify: `product/phone/src/main/ets/pages/Recommend.ets`（List）
- Modify: `product/phone/src/main/ets/pages/Popular.ets`（List）
- Modify: `product/phone/src/main/ets/pages/BingeWatch.ets`（List）
- Modify: `product/phone/src/main/ets/pages/Moments.ets`（两个 List）
- Modify: `product/phone/src/main/ets/pages/Mine.ets`（非 List 内容底部避让）
- Modify: `product/phone/src/main/ets/pages/Home.ets`（快捷按钮容器 margin）
- Test: 真机滚动

**Interfaces:**
- Consumes: `SpatialLayout.TAB_BAR_INSET`、`SpatialLayout.QUICK_ACTION_GAP`。

- [ ] **Step 1: 列表加尾部偏移**

在 `Recommend` / `Popular` / `BingeWatch` / `Moments` 的 `List` 上增加 `.contentEndOffset(SpatialLayout.TAB_BAR_INSET)`；保留原有 padding 不变。若 `PullToRefresh` 包装层裁剪，改为在 `customList` 末尾加 `ListItem() { Blank().height(SpatialLayout.TAB_BAR_INSET) }`。

- [ ] **Step 2: 非 List 内容与快捷按钮避让**

`Mine.ets` 根 Column 增加 `.padding({ bottom: SpatialLayout.TAB_BAR_INSET })`；若内容因此溢出，改用 `Scroll` 包裹（记录为页面级调整）。`Home.ets` 中 `HomeQuickActions` 的 `.margin({ right: 16, bottom: 16 })` 改为 `bottom: SpatialLayout.TAB_BAR_INSET + SpatialLayout.QUICK_ACTION_GAP`；右侧 margin 保持 16。

- [ ] **Step 3: 真机验证**

滚动到每个列表最后一项，确认文字/卡片完整露出；首页展开快捷按钮，确认按钮在胶囊上方且不遮挡底栏；切换 tab 后位置不变。

- [ ] **Step 4: 提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/Recommend.ets product/phone/src/main/ets/pages/Popular.ets product/phone/src/main/ets/pages/BingeWatch.ets product/phone/src/main/ets/pages/Moments.ets product/phone/src/main/ets/pages/Mine.ets product/phone/src/main/ets/pages/Home.ets
git commit -m "feat(home): 列表与快捷按钮避让悬浮底栏"
```

---

## Task 7: 智感握姿（快捷按钮 + 权限）

**Files:**
- Create: `common/src/main/ets/spatial/HandednessService.ets`
- Modify: `common/src/main/ets/components/home/HomeQuickActions.ets`
- Modify: `product/phone/src/main/ets/pages/Home.ets`
- Modify: `product/phone/src/main/module.json5`
- Modify: `product/phone/src/main/resources/base/element/string.json`
- Modify: `common/Index.ets`
- Test: 真机 + 不支持机型降级

**Interfaces:**
- Produces:
  - `HandednessService.start(): void`
  - `HandednessService.stop(): void`
  - `AppStorage('ohBiliIsRightHand'): boolean`（默认 true）
- Consumes: `motion`、`SpatialLayout`。

- [ ] **Step 1: 写 `HandednessService`**

`canIUse('SystemCapability.MultimodalAwareness.Motion')` 为 false 时直接返回；`motion.on('operatingHandChanged', cb)`，`LEFT_HAND_OPERATED` 写 false，`RIGHT_HAND_OPERATED` 写 true，其他状态保持当前值；catch 中记录 `BusinessError.code`（801 不弹提示）。`start()` 先 `AppStorage.setOrCreate('ohBiliIsRightHand', true)` 兜底；`stop()` 调 `motion.off('operatingHandChanged', cb)`。用静态 `started` 防重复订阅。

- [ ] **Step 2: Home 生命周期接线**

`Home.ets` 的 `aboutToAppear` 调 `HandednessService.start()`，`aboutToDisappear` 调 `stop()`。

- [ ] **Step 3: QuickActions 左右镜像**

`HomeQuickActions` 增加 `@StorageLink('ohBiliIsRightHand') isRightHand: boolean = true;`；根 Column 的 `alignItems` 与按钮 `translate.x` 方向随 `isRightHand` 切换；角标箭头旋转方向同步镜像；切换时用 `animateTo({ curve: curves.interpolatingSpring(0, 1, 170, 17) })`。

- [ ] **Step 4: Home 外层对齐**

`Home.ets` 中承载 `HomeQuickActions` 的透明层 Column 也读取 `@StorageLink('ohBiliIsRightHand')`，`justifyContent`/`alignItems` 在 `End` 与 `Start` 间切换；`HomeQuickActions` 的 margin 同步镜像（右手 `right: 16`，左手 `left: 16`），底部 margin 仍为 `SpatialLayout.TAB_BAR_INSET + SpatialLayout.QUICK_ACTION_GAP`；保持 `HitTestMode.Transparent`。

- [ ] **Step 5: 权限与字符串**

`product/phone/src/main/module.json5` 增加：

```json5
{
  "name": "ohos.permission.DETECT_GESTURE",
  "reason": "$string:gesture_reason",
  "usedScene": { "abilities": ["PhoneAbility"], "when": "inuse" }
}
```

在 `resources/base/element/string.json` 增加 `gesture_reason`（中文文案，说明用于单手操作跟随）。

- [ ] **Step 6: 构建与真机验证**

Run: `devecocli check arkts`（相关文件）；`devecocli build --modules phone tablet`；`devecocli run --skip-build --module phone --device 54RUT25529005845`。

检查：右手操作时快捷按钮在右、左手在左；展开/收起动画方向正确；不遮挡底栏；不支持机型时固定右侧且无报错（可用 `canIUse` 日志确认）。

- [ ] **Step 7: 提交（仅在用户明确要求时）**

```bash
git add common/src/main/ets/spatial/HandednessService.ets common/src/main/ets/components/home/HomeQuickActions.ets product/phone/src/main/ets/pages/Home.ets product/phone/src/main/module.json5 product/phone/src/main/resources/base/element/string.json common/Index.ets
git commit -m "feat(smartreach): 首页快捷按钮跟随操作手"
```

---

## Task 8: 自定义弹窗材质

**Files:**
- Modify: `common/src/main/ets/components/video/VideoTopBar.ets`
- Modify: `common/src/main/ets/components/video/CoinDialog.ets`
- Modify: `common/src/main/ets/components/video/VideoDialogs.ets`
- Test: 真机打开三个弹窗

**Interfaces:**
- Consumes: `SpatialMaterial.dialog()`.

- [ ] **Step 1: 控制器加材质**

`VideoTopBar` 的 `openCoinDialog` / `openFavDialog` / `openCacheDialog` 三个 `CustomDialogController` 增加 `systemMaterial: SpatialMaterial.dialog()`。

- [ ] **Step 2: 条件背景**

三个弹窗根节点增加 `private materialOn: boolean = SpatialMaterial.isImmersiveSupported();`，`.backgroundColor(this.materialOn ? Color.Transparent : theme.surfaceElevated)`；其余圆角/宽度/内边距不变。

- [ ] **Step 3: 真机验证**

分别打开投币、收藏夹、清晰度弹窗：材质可见、文字可读、按钮可点、关闭正常；返回视频页无残影。再确认 AlertDialog（删除历史/缓存确认）与 Toast 在 `default` 模式下有材质；若没有，在对应调用点显式加 `systemMaterial: SpatialMaterial.dialog()` 并记录。

- [ ] **Step 4: 提交（仅在用户明确要求时）**

```bash
git add common/src/main/ets/components/video/VideoTopBar.ets common/src/main/ets/components/video/CoinDialog.ets common/src/main/ets/components/video/VideoDialogs.ets
git commit -m "feat(dialog): 视频弹窗接入沉浸光感"
```

---

## Task 9: 菜单材质

**Files:**
- Modify: `product/phone/src/main/ets/pages/FavDetail.ets`
- Modify: `product/phone/src/main/ets/pages/Setting.ets`
- Modify: `common/src/main/ets/components/home/RecommendItem.ets`
- Modify: `common/src/main/ets/components/video/ReplyItem.ets`
- Test: 真机打开菜单

**Interfaces:**
- Consumes: `SpatialMaterial.menu()`.

- [ ] **Step 1: 带 options 重载**

`bindMenu(builder)` → `bindMenu(builder, { systemMaterial: SpatialMaterial.menu() })`；`bindContextMenu(builder, ResponseType.LongPress)` → `bindContextMenu(builder, ResponseType.LongPress, { systemMaterial: SpatialMaterial.menu() })`。四处逐一编译验证。

- [ ] **Step 2: 移除冲突样式**

若菜单 builder 根节点有 `backgroundColor` / `backgroundBlurStyle`，移除或改为透明；否则材质被遮挡。

- [ ] **Step 3: 真机验证**

打开收藏夹排序、设置皮肤、推荐不喜欢、评论长按菜单：材质可见、菜单项热区/点击正常。

- [ ] **Step 4: 提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/FavDetail.ets product/phone/src/main/ets/pages/Setting.ets common/src/main/ets/components/home/RecommendItem.ets common/src/main/ets/components/video/ReplyItem.ets
git commit -m "feat(menu): 菜单接入沉浸光感"
```

---

## Task 10: 第一批简单页顶栏材质

**Files:**
- Modify: `product/phone/src/main/ets/pages/Setting.ets`
- Modify: `product/phone/src/main/ets/pages/Feedback.ets`
- Modify: `product/phone/src/main/ets/pages/LogDetail.ets`
- Modify: `product/phone/src/main/ets/pages/Login.ets`
- Modify: `product/phone/src/main/ets/pages/OfflineCache.ets`
- Test: 真机逐页

**Interfaces:**
- Consumes: `OhPageTitle`、Task 4 的页面壳写法。

- [ ] **Step 1: 逐页替换**

每页按 Task 4 的壳写法：新增 `pageNavStack`，`build()` 外层改 `Navigation`，新增 `@Builder NavTitleBar() { OhPageTitle({ title, isBack, isTitleCenter, usePageBg, bgColor, shadowRadius }) }`；删除内容区的 `OhNavBar`。

- [ ] **Step 2: 逐页验证**

每页检查：顶栏材质、返回、滚动、弹窗（Setting 皮肤菜单/清空缓存）、登录页键盘与扫码区域、离线缓存列表。

- [ ] **Step 3: 构建**

Run: `devecocli check arkts`（本批文件）；`devecocli build --modules phone tablet`。

- [ ] **Step 4: 提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/Setting.ets product/phone/src/main/ets/pages/Feedback.ets product/phone/src/main/ets/pages/LogDetail.ets product/phone/src/main/ets/pages/Login.ets product/phone/src/main/ets/pages/OfflineCache.ets
git commit -m "feat(page): 简单页顶栏接入材质"
```

---

## Task 11: 第一批列表页顶栏材质

**Files:**
- Modify: `product/phone/src/main/ets/pages/Favorite.ets`
- Modify: `product/phone/src/main/ets/pages/FavDetail.ets`
- Modify: `product/phone/src/main/ets/pages/WatchLater.ets`
- Modify: `product/phone/src/main/ets/pages/FollowList.ets`
- Modify: `product/phone/src/main/ets/pages/UserSpace.ets`
- Modify: `product/phone/src/main/ets/pages/Chat.ets`
- Test: 真机逐页

**Interfaces:**
- Consumes: `OhPageTitle`、Task 4 的页面壳写法、`SpatialLayout`（如页面内列表需要 inset）。

- [ ] **Step 1: 逐页替换顶栏**

同 Task 10；保留各页原有 `layoutWeight` / `height` 结构。Chat 的输入栏保持在页面底部，不被顶栏壳影响。

- [ ] **Step 2: 逐页验证**

检查：顶栏材质、返回、列表滚动/分页、收藏夹弹窗、用户空间顶部内容、Chat 键盘抬升与消息滚动、下拉刷新。

- [ ] **Step 3: 构建**

Run: `devecocli check arkts`（本批文件）；`devecocli build --modules phone tablet`。

- [ ] **Step 4: 提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/Favorite.ets product/phone/src/main/ets/pages/FavDetail.ets product/phone/src/main/ets/pages/WatchLater.ets product/phone/src/main/ets/pages/FollowList.ets product/phone/src/main/ets/pages/UserSpace.ets product/phone/src/main/ets/pages/Chat.ets
git commit -m "feat(page): 列表页顶栏接入材质"
```

---

## Task 12: History 右槽 + Moments 顶栏

**Files:**
- Modify: `product/phone/src/main/ets/pages/History.ets`
- Modify: `product/phone/src/main/ets/pages/Moments.ets`
- Test: 真机

**Interfaces:**
- Consumes: `OhPageTitle` 的右槽参数、Task 4 的页面壳写法。

- [ ] **Step 1: History 用右槽参数**

删除 `HeaderBar()`；在 `NavTitleBar` 里用 `OhPageTitle({ title: '历史记录', rightText: '清空', rightColor: theme.danger, showRight: this.loginState && this.source().totalCount() > 0, onRightClick: () => this.confirmClear() })`；条件与点击逻辑原样保留。内容区 `layoutWeight(1)` 改为在 Navigation content 内自然填充。

- [ ] **Step 2: Moments 用页面壳**

`Moments` 的 `OhNavBar({ title: '动态', isBack: false, isTitleCenter: true, usePageBg: true })` 移入 `NavTitleBar` 的 `OhPageTitle`；`SlideTabBar` 与 `Tabs` 保持在内容区。

- [ ] **Step 3: 真机验证**

History：未登录/空/有数据三种状态；清空入口显隐；确认弹窗；清空后空态。Moments：顶栏居中标题、页签切换、列表滚动、底栏 inset；重点看 Index 根 `Tabs` 是否裁剪标题栏/状态栏区域——若首选路径被裁剪，确认回退路径的状态栏实底仍完整，必要时给根 `Tabs` 加 `.clip(false)` 并复测。

- [ ] **Step 4: 构建与提交（仅在用户明确要求时）**

```bash
git add product/phone/src/main/ets/pages/History.ets product/phone/src/main/ets/pages/Moments.ets
git commit -m "feat(page): 历史页右槽与动态页顶栏接入材质"
```

---

## Task 13: tablet 底栏与第一批顶栏

**Files:**
- Modify: `product/tablet/src/main/ets/pages/Index.ets`
- Modify: `product/tablet/src/main/ets/pages/About.ets`
- Modify: `product/tablet/src/main/ets/pages/Feedback.ets`
- Modify: `product/tablet/src/main/ets/pages/LogDetail.ets`
- Modify: `product/tablet/src/main/ets/pages/Setting.ets`
- Modify: `product/tablet/src/main/ets/pages/Moments.ets`
- Modify: `product/tablet/src/main/ets/pages/Mine.ets`（非 List 内容底部避让）
- Test: tablet 模拟器/真机；不可用则构建验证

**Interfaces:**
- Consumes: 与 phone 相同的 `SpatialMaterial` / `SpatialLayout` / `OhPageTitle` 与页面壳写法。

- [ ] **Step 1: tablet Index 悬浮底栏**

同 Task 5；删除 `barWidth('320')`，由 HDS/浮动规则居中；保留 3 个页签与自定义 TabBuilder。

- [ ] **Step 2: tablet 内容避让**

与 phone 一样，给 tablet `Home` 下的 `Recommend` / `Popular` / `BingeWatch` 以及 `Moments` 的 List 增加 `.contentEndOffset(SpatialLayout.TAB_BAR_INSET)`；`Mine` 根 Column 增加底部 padding；顶层滚动容器不是 List 时在内容末尾加同高占位。tablet 没有 `HomeQuickActions`，无需快捷按钮定位。

- [ ] **Step 3: tablet 页面接页面壳**

同 Task 10/12；tablet 页面使用 `$r('app.color.*')` 资源色的部分保持原样，仅替换顶栏容器。

- [ ] **Step 4: 构建与验证**

Run: `devecocli check arkts`（本批文件）；`devecocli build --modules phone tablet`。tablet 模拟器在线则安装验证底栏居中、材质、页面顶栏、列表末项，并检查 tablet `Index` 根 `Tabs` 是否裁剪 Moments 标题栏/状态栏区域；离线则记录"仅构建通过"。

- [ ] **Step 5: 提交（仅在用户明确要求时）**

```bash
git add product/tablet/src/main/ets/pages/Index.ets product/tablet/src/main/ets/pages/About.ets product/tablet/src/main/ets/pages/Feedback.ets product/tablet/src/main/ets/pages/LogDetail.ets product/tablet/src/main/ets/pages/Setting.ets product/tablet/src/main/ets/pages/Moments.ets product/tablet/src/main/ets/pages/Mine.ets
git commit -m "feat(tablet): 平板底栏与常规页接入空间化"
```

---

## Task 14: 全量验证、文档与整分支评审

**Files:**
- Modify: `CHANGE.md`、`README.md`（按项目发布约定，仅用户确认版本时）
- Test: 全量构建 + 真机矩阵

**Interfaces:**
- Consumes: 全部前述任务。

- [ ] **Step 1: 全量静态检查与构建**

Run: `devecocli check arkts`（本轮所有改动文件）；确认不新增基线 ERROR。

Run: `devecocli build --modules phone tablet`；Expected: BUILD SUCCESSFUL。

- [ ] **Step 2: 真机矩阵**

按设计文档验证矩阵逐项检查：三套皮肤 × 强制深浅、系统沉浸光感强/弱/关、底栏/顶栏/弹窗/菜单、列表末项、快捷按钮左右手、旋转/分屏、Chat 键盘、Video 全屏。

- [ ] **Step 3: 记录未覆盖项**

在台账记录：平板设备是否可用、智感握姿硬件是否支持、低算力设备是否可测、无法模拟的 801 场景。

- [ ] **Step 4: 文档（仅在用户确认发布时）**

按项目约定更新 `CHANGE.md` 顶部版本小节与 `README.md` 演进图/当前版本，单独提交 `docs: CHANGE/README 更新至 v0.8.0（空间化适配与富媒体渲染）`。

- [ ] **Step 5: 整分支评审**

用 fresh-context reviewer 检查整分支：材质范围、降级、皮肤、布局、遗漏页面、未提交文件；修复后重跑 Step 1。

- [ ] **Step 6: 提交（仅在用户明确要求时）**

```bash
git add CHANGE.md README.md
git commit -m "docs: CHANGE/README 更新至 v0.8.0（空间化适配与富媒体渲染）"
```

---

> 2026-12-27 实机修正：标题栏系统材质在 STANDARD 平铺布局下形成浮动亮边，且固定 `#212121` 返回图标在深色材质上不可见；已把标题栏回退实底，并按 `theme.isDark` 切换白色/深色返回图标。详见设计文档末尾「视觉修正」。
>
> 2026-12-27 富媒体渲染修正：评论图片/表情与私信图片/表情的渲染已作为 v0.8.0 收尾项完成并真机验证；`CHANGE.md`/`README.md` 已同步至 v0.8.0。详见设计文档「2026-12-27 富媒体渲染修正」。

## 手动验收清单（每个 spike/批次后执行）

1. `aa start -a PhoneAbility -b com.wathinst.ohbili` 重启应用。
2. 底栏：胶囊材质可见；3 个页签切换；最后一项列表完整；快捷按钮在胶囊上方。
3. 顶栏：实底与状态栏连续、无色带/无浮动材质边；返回图标在深浅色下均清晰；返回手势正常；旋转一次不重叠。
4. 弹窗：投币/收藏/清晰度；菜单：排序/皮肤/不喜欢/评论长按；Toast 正常。
5. 皮肤：粉浅/粉深/深海蓝浅/深海蓝深/AMOLED 深/AMOLED 浅；强制浅/深各看一次。
6. 智感：右手/左手操作快捷按钮换边；展开/收起不闪烁；不支持设备固定右侧。
7. 回归：Video 全屏进出、Chat 键盘、Setting Slider/Toggle 品牌色不变。
