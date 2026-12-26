# 全应用背景延伸式沉浸（方案 A）实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 所有页面（phone + tablet）顶部不再出现状态栏色带：详情页顶栏 `surface` 铺到屏幕顶端，无顶栏页面底色铺到屏幕顶端；窗口退回组件安全区布局，系统栏透明，页面内容由系统自动避让。

**架构：** `ThemeManager.applyBars()` 改为 `setLayoutFullScreen(false, 透明, textPrimary, 透明, textPrimary)` + 窗口底色 `pageBg`；phone 删除 `PhoneAbility` 避让供给与 22 个页面的手动 padding；`OhNavBar` 与特殊根背景由 `backgroundColor` 改为可延伸的 `background()`；视频/番剧删除页面级系统栏切换与播放器防御性布局调用，全屏填充按"先验证零改动、再局部 `ignoreLayoutSafeArea`"的顺序落地。

**技术栈：** HarmonyOS ArkTS（API 26）、ArkUI V1、`window` 模块（`setWindowLayoutFullScreen`/`setWindowSystemBarProperties`/`setWindowSystemBarEnable`）、`background()` 安全区扩展（API 20+）。

**规格：** `docs/superpowers/specs/2026-12-26-immersive-background-extension-design.md`（已批准）。

## 全局约束

- ArkTS V1 严格模式；禁 `any`/`unknown`/非 BusinessError 的 `as` 断言；新增注释与提交信息用中文。
- PATH 无 `devecocli`，命令用全路径 `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd"`（下文简写 `devecocli`）。
- 每个任务：改动后跑 `devecocli check arkts <本任务改动的全部 .ets>`，与全量基线（约 103 ERROR）对照诊断消息集合（忽略行号平移），零新增才算通过。
- 不得回退 2026-12-19 设计的核心成果：页面转场期间不切换窗口布局；视频/番剧叠栈计数守卫（`videoPageCount`/`bangumiPageCount`）保留。
- 不做滚动穿透、不改播放器交互、不改底部 Tab 栏结构、不改路由/数据层；平板 Home 现有 36vp 留白保留。
- 每个任务结束提交一次（中文 Conventional Commits）；提交信息见各任务末步。

## 审查重点（Review Focus）

1. **非沉浸布局 + 透明栏的透出**：状态栏透明后必须透出窗口底色/页面顶栏，而不是黑色或系统默认色；`applyBars` 每次主题/深浅变化都要重设。
2. **双重避让**：删除避让供给（`setupImmersivePads`）必须先于/同批于窗口退回非沉浸布局，避免「系统已避让 + 页面再 padding」的双倍留白。
3. **背景延伸被裁剪**：`Tabs` 默认 `clip=true`，动态页 `OhNavBar` 在 `Index` 根 `Tabs` 内，必须 `.clip(false)`；其余 `OhNavBar` 直接父容器均为 `Column`，无裁剪风险。
4. **视频/番剧全屏**：非沉浸布局下隐藏系统栏是否已铺满窗口需真机验证；不通过才加局部 `ignoreLayoutSafeArea`，且只在播放页内做组件级扩展，不做窗口级布局切换。
5. **启动页/图集系统栏恢复**：Splash 白色系统栏图标离开时必须恢复；Gallery 退出必须恢复系统栏显示与主题栏色，任何返回路径（点击、侧滑、返回键）都不能让系统栏停留在隐藏态。
6. **键盘页**：Chat/Login/Search/Feedback 弹键盘时不得双重偏移或遮挡输入区（避让只由系统承担）。

## 基线记录（改动前）

- 先跑一次全量静态检查并存档：`devecocli check arkts product/phone/src/main/ets/pages/...`（全部待改文件）→ 保存诊断集合，作为零新增对照基线。
- 全量构建基线：`devecocli build --modules phone tablet` 必须为 SUCCESS。

---

### 任务 1：窗口非沉浸 + 透明系统栏 + 删除避让供给

**文件：**
- 修改：`common/src/main/ets/theme/ThemeManager.ets`（62-69 删开关；178-196 重写 `applyBars`）
- 修改：`product/phone/src/main/ets/phoneability/PhoneAbility.ets`（19 回调字段、50-54 调用、69-99 `setupImmersivePads`、101-113 注销块）

- [ ] **步骤 1.1：ThemeManager 去沉浸开关，`applyBars` 改透明非沉浸**

删除 `static immersiveEnabled` 与 `setImmersiveEnabled()`（62-69，含注释 61）。`applyBars()` 改为（保留窗口底色逻辑）：

```ts
static applyBars(): void {
  WindowManager.setLayoutFullScreen(false, WindowManager.COLOR_TRANSPARENT, theme.textPrimary,
    WindowManager.COLOR_TRANSPARENT, theme.textPrimary);
  let win: window.Window | null = WindowManager.getMainWindow();
  // ……setWindowBackgroundColor(theme.pageBg) 原样保留
}
```

同步更新方法头注释：非沉浸布局 + 透明系统栏 + 页面背景延伸。

- [ ] **步骤 1.2：PhoneAbility 删除避让供给**

- 删除 `avoidAreaCallback` 字段（19）与注释（18）。
- 删除 `this.setupImmersivePads();`（51）及其上方"沉浸式避让供给"注释（50）。
- 删除 `ThemeManager.setImmersiveEnabled(true);`（53-54 含注释）。
- 删除整个 `setupImmersivePads()` 方法（69-99）。
- `onWindowStageDestroy` 只保留 hilog（删除 104-112 的 off 块）。
- 清理不再使用的 import（`WindowManager` 若无其它引用则删）。

- [ ] **步骤 1.3：check arkts 验证**

运行：`devecocli check arkts common/src/main/ets/theme/ThemeManager.ets product/phone/src/main/ets/phoneability/PhoneAbility.ets`
预期：与基线相比零新增 ERROR。

- [ ] **步骤 1.4：Commit**

```bash
git add common/src/main/ets/theme/ThemeManager.ets product/phone/src/main/ets/phoneability/PhoneAbility.ets
git commit -m "feat(ui): 窗口退回组件安全区布局，系统栏透明并移除手动避让供给"
```

### 任务 2：顶栏与特殊根背景延伸

**文件：**
- 修改：`common/src/main/ets/components/base/OhNavBar.ets`（56）
- 修改：`product/phone/src/main/ets/pages/Message.ets`（48-50、766-767）
- 修改：`product/phone/src/main/ets/pages/Chat.ets`（53-55、350、382）
- 修改：`common/src/main/ets/components/video/VideoReply.ets`（124）

- [ ] **步骤 2.1：OhNavBar 背景可延伸**

`.backgroundColor(this.bgColor ?? theme.surface)` → `.background(this.bgColor ?? theme.surface)`。

- [ ] **步骤 2.2：Message 根背景延伸并去 padding**

删除两个 `@StorageProp`（48-50 含注释）；根 Column（766）`.backgroundColor(theme.surface)` → `.background(theme.surface)`；删除根 padding（767）。

- [ ] **步骤 2.3：Chat 输入栏延伸并去 padding**

删除 `@StorageProp`（53-55）；删除页面根 padding（350）；输入栏 Row（382）`.backgroundColor(theme.surface)` → `.background(theme.surface)`（输入框 361 与气泡 405 的 `backgroundColor` 保持不变）。

- [ ] **步骤 2.4：VideoReply 根背景延伸**

根 Column（124）`.backgroundColor(theme.surface)` → `.background(theme.surface)`（输入行 120 保持不变）。

- [ ] **步骤 2.5：check arkts 验证**

运行：`devecocli check arkts common/src/main/ets/components/base/OhNavBar.ets common/src/main/ets/components/video/VideoReply.ets product/phone/src/main/ets/pages/Message.ets product/phone/src/main/ets/pages/Chat.ets`
预期：零新增 ERROR。

- [ ] **步骤 2.6：Commit**

```bash
git add common/src/main/ets/components/base/OhNavBar.ets common/src/main/ets/components/video/VideoReply.ets product/phone/src/main/ets/pages/Message.ets product/phone/src/main/ets/pages/Chat.ets
git commit -m "feat(ui): 顶栏与消息/聊天/评论根背景延伸至系统栏区域"
```

### 任务 3：phone 16 页删除手动避让

**文件（每页：删两个 `@StorageProp` + 一条根 padding）：**
`product/phone/src/main/ets/pages/` 下：

| 文件 | 属性行 | padding 行 |
|---|---|---|
| About.ets | 22,24 | 45 |
| FavDetail.ets | 45,47 | 150 |
| Favorite.ets | 31,33 | 125 |
| Feedback.ets | 23,25 | 92 |
| FollowList.ets | 39,41 | 126 |
| History.ets | 37,39 | 145 |
| Index.ets | 22,24 | 85 |
| LogDetail.ets | 20,22 | 39 |
| Login.ets | 47,49 | 333 |
| OfflineCache.ets | 33,35 | 113 |
| Search.ets | 24,26 | 134 |
| SearchResult.ets | 27,29 | 116 |
| Setting.ets | 25,27 | 79 |
| TopSearch.ets | 22,24 | 89 |
| UserSpace.ets | 38,40 | 342 |
| WatchLater.ets | 35,37 | 137 |

- [ ] **步骤 3.1：逐页删除避让代码**

每页删除：
1. `/** 沉浸式避让…*/` 注释与 `@StorageProp('ohBiliStatusBarPad')`、`@StorageProp('ohBiliNavBarPad')` 两行；
2. 根容器的 `.padding({ top: this.statusBarPad, bottom: this.navBarPad })` 整行。
删除后确认页面根容器无其它 `statusBarPad`/`navBarPad` 引用（`grep -n "statusBarPad\|navBarPad"` 为空）。

- [ ] **步骤 3.2：残留引用检查**

运行：`grep -rn "ohBiliStatusBarPad\|ohBiliNavBarPad" product/phone/src/main/ets/`
预期：仅剩 `Video.ets`、`Bangumi.ets`、`Splash.ets`、`Gallery.ets`（后续任务处理）。

- [ ] **步骤 3.3：check arkts 验证**

运行：`devecocli check arkts <步骤 3 全部 16 个页面路径>`
预期：零新增 ERROR。

- [ ] **步骤 3.4：Commit**

```bash
git add product/phone/src/main/ets/pages/{About,FavDetail,Favorite,Feedback,FollowList,History,Index,LogDetail,Login,OfflineCache,Search,SearchResult,Setting,TopSearch,UserSpace,WatchLater}.ets
git commit -m "refactor(phone): 删除 16 个页面的手动系统栏避让，改由组件安全区自动避让"
```

### 任务 4：视频 / 番剧 / 播放器适配

**文件：**
- 修改：`product/phone/src/main/ets/pages/Video.ets`（71-77、595-613、615-628、630-634、636-647、649-679、681-702、885-889、899）
- 修改：`product/phone/src/main/ets/pages/Bangumi.ets`（75-81、98-101、107-118、120-145、147-164、166-183、536-539）
- 修改：`common/src/main/ets/components/video/Player.ets`（739-742）

- [ ] **步骤 4.1：Video 删除页面级系统栏切换**

- 删除 `@StorageProp` 两行与注释（71-73）。
- 删除 `immersiveApplied`/`immersiveTimer`（74-77）。
- 删除 `applyImmersiveBars()` 方法（595-613）与 `onPageShow` 内的调用（621，含上方注释）。
- 删除 `prepareReturnToStandard()` 方法（636-647）及调用点：`onBackPress` 末尾（677-678）、`onBackNavigate`（861）。
- `aboutToDisappear` 删除定时器清理块（684-688，含注释）；保留叠栈计数、`setFullScreen(true)`、`applyThemeBars()`、锁竖屏、数据源清理。
- `onBackPress` 全屏退出的 `setFullScreen(true)` 逻辑保持不变。

- [ ] **步骤 4.2：Video 去根 padding 与悬浮条底部避让**

- 删除根 padding（885-889，含注释 885）。
- `FavPlaylistBar`（899）`.margin({ left: 12, right: 12, bottom: this.navBarPad })` → `.margin({ left: 12, right: 12 })`。

- [ ] **步骤 4.3：Bangumi 同步清理**

- 删除 `@StorageProp` 两行与注释（75-77）、`immersiveApplied`/`immersiveTimer`（78-81）。
- 删除 `onPageShow` 内 `applyImmersiveBars()`（100）与 `onPageShow` 整方法可保留空壳？——保留方法仅设 `pageState`（98-101 改为只设 `this.pageState = "onPageShow";`）。
- 删除 `prepareReturnToStandard()`（107-118）及调用点：`onBackPress`（143）、`onBackNavigate`（500）。
- `aboutToDisappear` 删除定时器块（149-152），保留叠栈计数与恢复逻辑。
- 删除 `applyImmersiveBars()`（166-183）。
- 删除根 padding（536-539），根 Column 保留 `backgroundColor(theme.pageBg)`。

- [ ] **步骤 4.4：Player 删除防御性布局调用**

删除 `onWindowSizeChange` 退出横屏全屏分支中的注释与 `WindowManager.setLayoutFullScreen(true, ...)`（739-742）；保留 `WindowManager.setFullScreen(true)`（738）。

- [ ] **步骤 4.5：check arkts + 构建验证**

运行：
1. `devecocli check arkts product/phone/src/main/ets/pages/Video.ets product/phone/src/main/ets/pages/Bangumi.ets common/src/main/ets/components/video/Player.ets`
2. `devecocli build --modules phone tablet`

预期：零新增 ERROR；构建 SUCCESS。

- [ ] **步骤 4.6：真机验证全屏填充（决策点）**

安装到真机 `54RUT25529005845` 后验证三种全屏路径：横屏旋转进入、竖屏 B 站样式进入、平板横屏直接进入。
- **若画面已铺满窗口（无上下边）**：采用零改动方案，记录 Ruling。
- **若仍被安全区卡出上下边**：在 `Video` 外层根 `Stack`（901-902）与 `Bangumi` 根 `Column`（533-534）追加：
  `.ignoreLayoutSafeArea(this.playerFullScreen ? [SafeAreaType.SYSTEM] : [], this.playerFullScreen ? [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM] : [])`
  并同步在 `.superpowers/sdd/2026-12-26-immersive-background-extension/progress.md` 记录 `Ruling:` 与代价；重新 check + build 后复测。
- 回归：退出全屏后系统栏图标颜色正确、无黑边、无闪跳；叠栈返回正常。

- [ ] **步骤 4.7：Commit**

```bash
git add product/phone/src/main/ets/pages/Video.ets product/phone/src/main/ets/pages/Bangumi.ets common/src/main/ets/components/video/Player.ets
git commit -m "feat(video): 视频/番剧页改为透明系统栏背景延伸，全屏填充按组件安全区适配"
```

### 任务 5：启动页与图集页

**文件：**
- 修改：`product/phone/src/main/ets/pages/Splash.ets`（27-30、34-52、67-69、71-78）
- 修改：`product/phone/src/main/ets/pages/Index.ets`（onPageShow 46-48 兜底恢复）
- 修改：`product/phone/src/main/ets/pages/Gallery.ets`（24-27、32-58）

- [ ] **步骤 5.1：Splash 全屏插画 + 白色系统栏图标**

- 删除 `@StorageProp` 两行与注释（27-30）。
- `aboutToAppear` 中 `ThemeUtil.applyThemeBars();` 之后追加白色系统栏内容色：
  `WindowManager.setLayoutFullScreen(false, WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE, WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE);`
- 新增 `onPageHide()` 与 `aboutToDisappear()`：均调用 `ThemeUtil.applyThemeBars();`（幂等恢复）。
- 根 Column 删除 padding（77），追加 `.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])` 使插画铺满窗口（Image 默认 Cover）。

- [ ] **步骤 5.2：phone Index 兜底恢复栏色**

`onPageShow()`（46-48）追加 `ThemeUtil.applyThemeBars();`；文件顶部 import 增补 `ThemeUtil`。

- [ ] **步骤 5.3：Gallery 隐藏/恢复系统栏**

- 删除 `@StorageProp` 两行与注释（24-27）。
- 新增 `aboutToAppear()`：`WindowManager.setFullScreen(false);`（隐藏系统栏）。
- 新增 `aboutToDisappear()`：`WindowManager.setFullScreen(true);` + `ThemeUtil.applyThemeBars();`。
- 根 Stack 背景 `.backgroundColor(theme.playerBg)` → `.background(theme.playerBg)`；删除 padding（57）。
- import 增补 `WindowManager`、`ThemeUtil`。

- [ ] **步骤 5.4：check arkts 验证**

运行：`devecocli check arkts product/phone/src/main/ets/pages/Splash.ets product/phone/src/main/ets/pages/Index.ets product/phone/src/main/ets/pages/Gallery.ets`
预期：零新增 ERROR。

- [ ] **步骤 5.5：真机验证**

- 冷启动：插画铺满、状态栏图标白色可读、无闪色；1 秒后进入首页图标恢复深色。
- 图集：进入黑底满屏无系统栏；点击返回后系统栏恢复、无残留隐藏态；连续进出两次仍正确。

- [ ] **步骤 5.6：Commit**

```bash
git add product/phone/src/main/ets/pages/Splash.ets product/phone/src/main/ets/pages/Index.ets product/phone/src/main/ets/pages/Gallery.ets
git commit -m "feat(phone): 启动页插画全屏与图集全屏隐藏系统栏，离开恢复主题栏色"
```

### 任务 6：动态页顶栏延伸（双端 Tabs 裁剪）

**文件：**
- 修改：`product/phone/src/main/ets/pages/Index.ets`（55-85）
- 修改：`product/tablet/src/main/ets/pages/Index.ets`（52-77）

- [ ] **步骤 6.1：双端 Index 根 Tabs 解除裁剪**

phone `Tabs`（55-85）与 tablet `Tabs`（53-77）链式属性末尾追加 `.clip(false)`。

- [ ] **步骤 6.2：check arkts 验证**

运行：`devecocli check arkts product/phone/src/main/ets/pages/Index.ets product/tablet/src/main/ets/pages/Index.ets`
预期：零新增 ERROR。

- [ ] **步骤 6.3：真机验证**

- 动态 tab：状态栏区域 = 顶栏 `surface`，无分层线。
- 首页/我的 tab：状态栏区域 = 页面底色。
- 左右滑动切 tab、快速连点：无内容溢出、无残影、底部 Tab 栏正常。
- **若 `clip(false)` 有副作用**：回退该行，改为 `Index` 根容器按 `currentIndex` 切换顶部底色（0/2 = pageBg，1 = surface），并记录 Ruling。

- [ ] **步骤 6.4：Commit**

```bash
git add product/phone/src/main/ets/pages/Index.ets product/tablet/src/main/ets/pages/Index.ets
git commit -m "feat(index): 双端首页 Tabs 解除裁剪，动态页顶栏背景延伸至状态栏"
```

### 任务 7：全量验证、文档更新与收尾

**文件：**
- 修改：`CHANGE.md`（顶部新增版本小节）
- 修改：`README.md`（简介/演进图版本行，按仓库约定）

- [ ] **步骤 7.1：全量静态检查与构建**

1. `devecocli check arkts <本计划全部改动 .ets 文件>`：对照基线零新增 ERROR。
2. `devecocli build --modules phone tablet`：SUCCESS。
3. `devecocli run --module phone --device 54RUT25529005845 --skip-build` 安装真机；模拟器 `devecocli emulator start "Mate 90 Pro"` 后 `devecocli run --module phone --device 127.0.0.1:5555 --skip-build` 回归（tablet 模块按需安装）。

- [ ] **步骤 7.2：验收矩阵（真机逐项，含三套皮肤 × 深浅）**

顶部：详情页（设置/关于/收藏/历史/稍后再看）= 顶栏 surface 无分层；首页/我的/搜索/搜索历史/热搜 = 页面底色；动态 = 顶栏 surface；消息 = surface 整块到底；视频/番剧非全屏 = pageBg，全屏铺满；启动页插画满屏白图标；图集黑底满屏、退出恢复。
交互：视频/番剧进出无布局跳变与贴边；播放器进退全屏无黑边闪跳；聊天/登录/搜索/反馈键盘不遮输入区；bindSheet/bindMenu/TextPickerDialog/AlertDialog/toast 避让正常；三键导航/手势导航、分屏、悬浮窗、横竖屏切换无重叠；切皮肤/切深浅色即时刷新。
平板：首页、设置、动态、视频（竖屏）无顶部色带。

- [ ] **步骤 7.3：更新 CHANGE.md / README.md**

CHANGE.md 顶部新增版本小节，逐条列出本次沉浸改造；README.md 按仓库约定同步简介括注与演进图版本行（含「← 当前版本」与条目实际条数）。

- [ ] **步骤 7.4：文档提交**

```bash
git add CHANGE.md README.md
git commit -m "docs: CHANGE/README 更新至 vX.Y.Z（全应用背景延伸式沉浸）"
```

- [ ] **步骤 7.5：台账收尾**

在 `.superpowers/sdd/2026-12-26-immersive-background-extension/progress.md` 记录：各任务完成状态、全屏填充最终选定方案（Ruling）、Tabs 裁剪最终方案（Ruling）、真机/模拟器验证结论与遗留风险。

## 风险与回退

1. **透明状态栏透出异常**（黑/系统色）：回退 `applyBars` 为实色 `surface` 并停止后续任务，先定位 SDK 行为。
2. **`background()` 不扩展**：改用 `expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])` 显式指定边（保持内容布局不变）。
3. **`Tabs.clip(false)` 副作用**：退化为按 tab 切换顶部底色（任务 6 已给方案）。
4. **视频全屏仍有安全区边**：按任务 4 步骤 4.6 的 `ignoreLayoutSafeArea` 局部扩展落地，禁止改窗口级布局。
5. **首帧闪色**：确认 `start_window_background` 资源与 `pageBg` 一致（浅色 `#FFFFFF`/深色 `#121212`）；不一致时调整资源色。

## 执行记录

- 计划创建：2026-12-26。
- 规格：`docs/superpowers/specs/2026-12-26-immersive-background-extension-design.md`。
