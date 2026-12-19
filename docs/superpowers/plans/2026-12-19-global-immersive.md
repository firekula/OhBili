# 全局常驻沉浸式（方案 B1）实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** phone 端窗口布局全程沉浸式，所有页面自行避让系统栏，彻底消除视频/番剧页进出时的窗口布局切换与 450ms 延迟注入，视觉与现状完全一致。

**架构：** PhoneAbility 启动时读取系统避让高度写入 AppStorage 并监听 `avoidAreaChange`（含零值保护），同时开启 ThemeManager 沉浸开关（tablet 不开）；约 20 个 phone 页面的根容器统一用 `@StorageProp` 读取避让值加 padding；视频/番剧页删除布局切换与恢复逻辑，只保留"延迟切透明栏色"。

**技术栈：** HarmonyOS ArkTS（API 26）、ArkUI V1、`window` 模块（`getWindowAvoidArea`/`on('avoidAreaChange')`）、AppStorage `@StorageProp`。

**规格：** `docs/superpowers/specs/2026-12-19-global-immersive-design.md`（已批准）。

## 全局约束

- ArkTS V1 严格模式；禁 `any`/`unknown`/`as` 断言（catch 转 BusinessError 豁免）；新增注释与提交信息用中文。
- 双端共享代码不得影响 tablet：沉浸开关仅在 `PhoneAbility` 开启，`ThemeManager.immersiveEnabled` 默认 `false`。
- AppStorage 避让键固定为 `ohBiliStatusBarPad` / `ohBiliNavBarPad`，值为 px2vp 后的 vp 数。
- 避让监听零值保护：新值 == 0 且旧值 > 0 时保留旧值（播放器全屏隐藏系统栏会报 0）。
- 视觉等价：phone 非视频页系统栏保持实色 `theme.surface` + 内容色 `theme.textPrimary`。
- 每个任务：改动前先跑一遍目标文件的 `devecocli check arkts` 记录基线诊断，改动后再跑并对照（忽略行号平移）——零新增 error 才算通过；最终 `devecocli build --modules phone tablet` 必须成功。
- check arkts 输出筛选方法：`devecocli check arkts <files> > out.txt 2>&1` 后按 `<文件名>\.ets:\d+:\d+ - (error|warning)` 过滤，比较诊断消息集合（忽略行号平移）。

## 审查重点（Review Focus）

1. **全屏隐藏栏零值保护**：播放器全屏 `setFullScreen(false)` 隐藏系统栏后避让区报 0；若写入 0，退出全屏瞬间非全屏 padding 缺失会闪跳——监听层必须保留旧值。
2. **三键导航底部避让**：底部取 `TYPE_SYSTEM.bottomRect` 与 `TYPE_NAVIGATION_INDICATOR.bottomRect` 最大值；只取后者会让三键模式底部内容压到导航栏。
3. **键盘输入页**：Chat/Login/Search/Feedback 弹键盘时不得双重偏移或遮挡输入区（padding 只加页面根容器，不给输入组件另加避让）。
4. **视频透明栏时序与返回恢复**：进入视频页透明栏仍延迟切换（转场期间保持实色）；返回瞬间恢复实色（无颜色残留）；叠栈返回不破坏下层沉浸态。
5. **首帧就绪与 tablet 零改动**：避让值与沉浸开关必须在 `loadContent` 前写入（Splash 首帧无跳变）；tablet 不开启沉浸、构建与行为不变。

---

### 任务 1：沉浸式基础设施（避让供给 + 主题层开关，不启用）

**文件：**
- 修改：`common/src/main/ets/utils/WindowManager.ts`（在 `getNavBarAvoidHeight` 之后新增方法）
- 修改：`common/src/main/ets/theme/ThemeManager.ets`（`applyBars` 约 173 行）
- 修改：`product/phone/src/main/ets/phoneability/PhoneAbility.ets`（`onWindowStageCreate` 约 37-60 行、`onWindowStageDestroy` 约 62-66 行）

- [ ] **步骤 1.1：WindowManager 新增系统栏底部避让读取**

`WindowManager` 新增（实现要点：一次取 TYPE_SYSTEM 与 TYPE_NAVIGATION_INDICATOR 两个 AvoidArea，bottomRect.height 取 max，异常返回 0）：

```ts
/** 系统栏底部避让高度（px）：三键导航取 TYPE_SYSTEM 底部，手势导航取指示条，两者取最大 */
static getSystemBottomAvoidHeight(): number
```

- [ ] **步骤 1.2：ThemeManager 新增沉浸开关与 applyBars 分支**

新增静态字段与 setter：

```ts
/** 全窗口常驻沉浸式（仅 phone 开启；tablet 保持标准布局） */
static immersiveEnabled: boolean = false;
static setImmersiveEnabled(enabled: boolean): void
```

`applyBars()` 改为按开关分支：`immersiveEnabled` 为 true 时 `WindowManager.setLayoutFullScreen(true, theme.surface, theme.textPrimary, theme.surface, theme.textPrimary)`，否则保持现状 `false` 分支；两分支都保留 `setWindowBackgroundColor(theme.pageBg)` 逻辑。

- [ ] **步骤 1.3：PhoneAbility 避让供给与监听（不开启沉浸）**

- 新增私有字段 `private avoidAreaCallback: ((options: window.AvoidAreaOptions) => void) | null = null;`
- `onWindowStageCreate` 中 `loadContent` 之前调用新增私有方法 `setupImmersivePads()`：写入初值 `AppStorage.SetOrCreate('ohBiliStatusBarPad', px2vp(WindowManager.getStatusBarAvoidHeight()))` 与 `AppStorage.SetOrCreate('ohBiliNavBarPad', px2vp(WindowManager.getSystemBottomAvoidHeight()))`；`WindowManager.getMainWindow()` 非空时注册 `on('avoidAreaChange', cb)`，回调内重算两值并**零值保护**后写回（新值 0 且旧值 >0 时跳过写回），回调缓存到 `avoidAreaCallback`。
- `onWindowStageDestroy` 中注销：`avoidAreaCallback` 非空且主窗口可获取时 `off('avoidAreaChange', this.avoidAreaCallback)`。
- 本任务**不**调用 `ThemeManager.setImmersiveEnabled(true)`（行为零变化）。

- [ ] **步骤 1.4：check arkts 验证**

运行：`devecocli check arkts common/src/main/ets/utils/WindowManager.ts common/src/main/ets/theme/ThemeManager.ets product/phone/src/main/ets/phoneability/PhoneAbility.ets`
预期：三文件与基线相比零新增 error。

- [ ] **步骤 1.5：Commit**

```bash
git add common/src/main/ets/utils/WindowManager.ts common/src/main/ets/theme/ThemeManager.ets product/phone/src/main/ets/phoneability/PhoneAbility.ets
git commit -m "feat(ui): 沉浸式基础设施——避让高度供给与主题层沉浸开关"
```

### 任务 2：全局启用沉浸 + 手机端页面统一避让

**文件：**
- 修改：`product/phone/src/main/ets/phoneability/PhoneAbility.ets`（`ThemeManager.load()` 前一行）
- 修改（每页：新增两个 `@StorageProp` 成员 + 根容器链式追加 padding）：`product/phone/src/main/ets/pages/` 下 20 个文件——About、Chat、FavDetail、Favorite、Feedback、FollowList、History、Index、LogDetail、Login、Message、OfflineCache、Search、SearchResult、Setting、TopSearch、UserSpace、WatchLater、Splash、Gallery

- [ ] **步骤 2.1：PhoneAbility 开启沉浸开关**

`onWindowStageCreate` 中 `ThemeManager.load().then(...)` 之前追加：

```ts
// phone 端全局常驻沉浸式：窗口布局全程 immersive，页面自避让（tablet 不开启）
ThemeManager.setImmersiveEnabled(true);
```

- [ ] **步骤 2.2：20 个页面根容器避让**

每页新增成员（`Index` 同款）：

```ts
/** 沉浸式避让：状态栏高度（vp），PhoneAbility 启动写入并随 avoidAreaChange 更新 */
@StorageProp('ohBiliStatusBarPad') statusBarPad: number = 0;
/** 沉浸式避让：导航条/三键栏高度（vp） */
@StorageProp('ohBiliNavBarPad') navBarPad: number = 0;
```

每个页面在其 build() 的根容器链式属性中追加 `.padding({ top: this.statusBarPad, bottom: this.navBarPad })`；若根容器已有 `.padding(...)`，与本值合并（保留原有字段）。例外：

- `Index.ets`：根节点是 `Tabs`，直接在其链上追加 padding（一处覆盖 HomeView/MomentsView/MineView 与底部 Tab 栏）。
- `Splash.ets`：根 `Column`（全屏 Image），追加 padding 保持绘制区在安全区内。
- `Gallery.ets`：根 `Stack`（黑底图库），追加 padding。

- [ ] **步骤 2.3：删除 Index 延迟恢复**

`Index.onPageShow` 中删除 `setTimeout` 整段（含 450ms 延迟与 `videoPageCount` 判断），保留 `this.isShowPage = true;`。

- [ ] **步骤 2.4：check arkts 验证**

运行：`devecocli check arkts product/phone/src/main/ets/phoneability/PhoneAbility.ets` 加上步骤 2.2/2.3 全部 20 个页面路径（可成批传入）。
预期：与步骤 2 记录的各文件基线相比零新增 error。

- [ ] **步骤 2.5：Commit**

```bash
git add product/phone/src/main/ets/phoneability/PhoneAbility.ets product/phone/src/main/ets/pages/
git commit -m "feat(ui): 全局常驻沉浸式——手机端页面统一避让系统栏"
```

### 任务 3：视频/番剧页去除布局切换

**文件：**
- 修改：`product/phone/src/main/ets/pages/Video.ets`（`@State statusBarPad/navBarPad` 约 72-73 行、`applyImmersiveLayout` 约 510-530 行、`prepareReturnToStandard` 约 545-560 行）
- 修改：`product/phone/src/main/ets/pages/Bangumi.ets`（`@State statusBarPad/navBarPad` 约 76-77 行、`applyImmersiveLayout` 约 154-169 行、`prepareReturnToStandard` 约 110-125 行）

- [ ] **步骤 3.1：避让值改读全局**

两页的 `@State statusBarPad: number = 0;` / `@State navBarPad: number = 0;` 改为 `@StorageProp('ohBiliStatusBarPad')` / `@StorageProp('ohBiliNavBarPad')`（同名同类型，其余引用不变）。

- [ ] **步骤 3.2：applyImmersiveLayout 收窄为仅切栏色**

方法改名为 `applyImmersiveBars()`，方法体删除 `statusBarPad/navBarPad` 赋值，只保留 `WindowManager.setLayoutFullScreen(true, WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE, WindowManager.COLOR_TRANSPARENT, theme.textPrimary)`；保留 450ms 定时器、`immersiveApplied` 标志、`onPageShow` 调用与注释（说明：仅切栏色不改布局，延迟避免转场期间状态栏透出滑动内容）。更新方法头注释。

- [ ] **步骤 3.3：prepareReturnToStandard 精简**

删除方法内 `this.statusBarPad = 0;` 与 `this.navBarPad = 0;` 两行（避让值是全局常量不归零）；保留叠栈计数守卫与 `ThemeUtil.applyThemeBars()`（返回瞬间恢复实色栏）。更新方法注释。

- [ ] **步骤 3.4：check arkts 验证**

运行：`devecocli check arkts product/phone/src/main/ets/pages/Video.ets product/phone/src/main/ets/pages/Bangumi.ets`
预期：与基线相比零新增 error。

- [ ] **步骤 3.5：Commit**

```bash
git add product/phone/src/main/ets/pages/Video.ets product/phone/src/main/ets/pages/Bangumi.ets
git commit -m "refactor(video): 视频/番剧页去除布局切换，避让改读全局值"
```

### 任务 4：整体构建与真机验证

**文件：** 无新改动（验证任务）

- [ ] **步骤 4.1：整体构建**

运行：`devecocli build --modules phone tablet`
预期：BUILD SUCCESSFUL（tablet 零改动也不得编译失败）。

- [ ] **步骤 4.2：真机部署**

运行：`devecocli run --skip-build --module phone --device 54RUT25529005845`（nova 14 Ultra；锁屏时请用户解锁后重试）。
预期：Smoke: PASS。

- [ ] **步骤 4.3：用户手工验证清单**

1. 首页/动态/我的/收藏/历史/设置/搜索各页顶部内容不贴状态栏、底部不被导航条遮挡，视觉与改造前一致。
2. 进入视频页 → 返回：底层页面转场滑入即正常适配，全程无贴边、无跳变。
3. 视频页叠栈（相关视频再进一层）→ 返回：下层视频页沉浸态正常，无双重 padding。
4. 视频全屏进出：无布局闪跳；退出全屏后页面 padding 正常（零值保护生效）。
5. 番剧页重复 2-4。
6. 播放器设置弹层、收藏夹选集面板、长按菜单、AlertDialog 避让正常。
7. Chat/Feedback/搜索框输入：弹键盘无双重偏移、输入框不被遮挡。
8. 三类列表下拉刷新：顶部起点与改造前一致。
9. 设置页切换深浅/皮肤：系统栏颜色即时刷新、沉浸不丢。
10. 三键导航模式（若真机可切）：底部内容不压导航栏；切回手势导航避让即时更新。
