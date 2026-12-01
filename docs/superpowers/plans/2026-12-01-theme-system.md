# 通用色表与主题皮肤系统 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 建立全项目统一运行时色板（26 token × 3 皮肤 × 浅深），皮肤切换即时生效，并消灭 common+phone 全部硬编码与 `$r` 颜色引用（深色模式用户上报问题随之修复）。

**架构：** `ThemeManager`（`@ObservedV2`+`@Trace` 的 `ThemePalette` 单例 `theme`，25 个 hex string 字段）+ `SkinDefs`（三皮肤定义）+ `SkinStore`（Preferences 持久化）；UI 直接读 `theme.xxx`；皮肤×深浅统一解析成就地重写 `@Trace` 字段。V1 组件以普通成员/直接 import 消费，官方 FAQ 1037 已验证可行，红线是 palette 不得被任何状态装饰器修饰。

**技术栈：** ArkTS（ArkUI V1 组件为主）、`@ObservedV2`/`@Trace`（API 12+）、Preferences、devecocli。

**规格：** `docs/superpowers/specs/2026-12-01-theme-system-design.md`（token 值表、皮肤值、批次论证都在规格里，执行者必读；本计划与规格一起走）。

## 全局约束

- 每任务验证循环：`devecocli check arkts <本任务改动的 .ets 文件>` 相对基线零新增 error → `devecocli build --modules phone tablet` SUCCESS → 真机验证 → commit。
- 真机部署：`devecocli run --skip-build --module phone --device "54RUT25529005845"`（nova 14 Ultra；不可用时用模拟器并注明）。
- 新代码禁 `any`/`unknown`/`as` 断言（既有 `catch (error)` 转 `BusinessError` 豁免除外）；对象字面量必须有显式类型上下文（如 `const V: SkinValues = {...}`）。
- **红线：`theme` 单例与 `ThemePalette` 实例不得被任何 V1/V2 状态装饰器（`@State`/`@Link`/`@Local`/`@Param` 等）修饰**，只以普通成员或直接 import 读取。
- `WindowManager.ts` 是 `.ts` 文件，不得 import `.ets` 主题层；其 `COLOR_WHITE`/`COLOR_BLACK` 常量保留字面量（白名单）。
- tablet 模块 UI 本计划不改动；其 `$r` 引用依赖 color.json（本计划补齐后 tablet 深浅仍正确）。
- 扫描统计范围限定 git 跟踪的 `common` + `product/phone` 的 `src/main`（排除 oh_modules、build 产物、临时目录、`.superpowers`）。
- commit 风格：`feat(theme)/refactor(theme)/chore(theme): 中文描述`。
- 皮肤 id 与名称（照抄规格§四）：`bilibili`「B站粉」（默认）、`deepblue`「深海蓝」、`amoled`「AMOLED 纯黑」（浅色模式回落 bilibili 浅色）。
- `ThemePalette`/`SkinValues` 25 字段名（snake_case token → camelCase 字段一一对应）：pageBg, surface, surfaceSoft, surfaceElevated, textPrimary, textMid, textSecondary, textTertiary, textFaint, tabInactive, divider, border, iconSecondary, placeholder, brandPrimary, brandPrimarySoft, onBrand, brandSecondary, success, danger, warning, badgePremium, mask, playerBg, playerControlBg。`start_window_background` 仅资源层（color.json），不进 palette。

## 硬编码 → token 映射决策表（任务 3-6 共用）

取色一律 `theme.字段名`；common 内部文件 `import { theme } from '../theme/ThemeManager'`，phone 页面 `import { theme } from '@ohos/common'`（common/Index.ets 已导出）。

| 硬编码 | token | 备注 |
|---|---|---|
| `#ffffff`/`Color.White` 背景 | surface | 弹窗/浮层/底部抽屉底 → surfaceElevated |
| `#ffffff`/`Color.White` 文字 | textPrimary | 在品牌色底上 → onBrand |
| `#333`/`#333333` | textPrimary | |
| `#666`/`#666666` | textMid | |
| `#888`/`#888888` | textSecondary | |
| `#999`/`#999999` | textTertiary | |
| `#aaa`/`#aaaaaa` | textFaint | |
| `#f5f5f5`/`#f6f6f6` 胶囊/嵌块底 | surfaceSoft | |
| `#fb7299`/`Color.Pink` | brandPrimary | |
| `#23ade5`/`Color.Blue` | brandSecondary | |
| `#eeeeee` 分割线 | divider | |
| `#d6d6d6` 等边框 | border | |
| `#ccc`/`Color.Gray` 图标 | iconSecondary | 作文字用时 → textTertiary |
| `#bbbbbb` 占位 | placeholder | |
| `rgba(0,0,0,.4)`/`#66000000` 等遮罩 | mask | |
| 会员金/黄 `Color.Yellow` | badgePremium | |
| `Color.Red`/红删除点踩 | danger | |
| `Color.Green`/完成/追番完成 | success | |
| `Color.Orange`/过期警告 | warning | |
| `$r('app.color.x')` | theme 同名字段 | snake→camel |
| `Color.Transparent` | 保留原样 | 透明无 token，grep 豁免 |

**Player.ets 特例**：视频叠加层（控制条、进度条、弹幕开关、锁定、全屏按钮、toast）不随皮肤变——黑底 → `theme.playerBg`/`theme.playerControlBg`，白色文字/图标**保留 `'#FFFFFF'` 字面量**（进任务 7 白名单：`Player.ets 视频叠加层 '#FFFFFF'`）；设置弹层/清晰度弹窗/倍速面板等浮层 UI 走标准 token（这正是用户上报 bug 所在）。

## 审查重点（Review Focus）

规格隐含、单任务测试覆盖不到、最可能伤到使用者的五项（对应验证已写入各任务）：

1. **机械替换 token 选错 → 深色模式下文字与底色冲突**（660 个取色点机械替换是最易错面）→ 任务 3-6 每个任务真机深浅两模式走查受影响界面 + 任务 7 全量回归。
2. **`theme` 被 V1 装饰器修饰或依赖未收集 → 切皮肤残留旧色**→ 任务 2 验证设置页/首页切换即时变色。
3. **跟随系统时系统切深浅不重解析**（`onConfigurationUpdate` 钩子）→ 任务 1 接线 + 任务 2 验证。
4. **持久化丢失 → 重启回默认皮肤**→ 任务 2 验证杀进程重启保持。
5. **AMOLED 用户首帧闪浅色**（`ohBiliColorMode` 首帧不在 AppStorage）→ 任务 1 Splash 补重解析 + 任务 2 冷启动走查。

---

### 任务 1：主题引擎与启动接线

**文件：**
- 创建：`common/src/main/ets/theme/SkinDefs.ets`、`common/src/main/ets/theme/SkinStore.ets`、`common/src/main/ets/theme/ThemeManager.ets`
- 修改：`common/Index.ets`、`common/src/main/resources/base/element/color.json`、`common/src/main/resources/dark/element/color.json`、`common/src/main/ets/utils/ThemeUtil.ets`、`product/phone/src/main/ets/phoneability/PhoneAbility.ets`、`product/tablet/src/main/ets/tabletability/TabletAbility.ets`、`product/phone/src/main/ets/pages/Splash.ets`、以及 grep 到的 3 处 `$r('app.color.brand_pink')` 引用文件

- [ ] **步骤 1：创建 `SkinDefs.ets`**

`SkinValues`：普通 class，25 个 `public` string 字段（字段名照全局约束清单）。`SkinDef`：`public id: string`、`public name: string`、`public light: SkinValues`、`public dark: SkinValues`。导出 `const SKINS: SkinDef[] = [...]` 三款皮肤，全部 150 个 hex 值**逐字照抄规格§四色表**（amoled 的 light 用 bilibili light 的同值）；对象字面量写法 `const BILIBILI_LIGHT: SkinValues = { pageBg: '#F3F4F6', ... }`。另导出 `const DEFAULT_SKIN_ID: string = 'bilibili'`。

- [ ] **步骤 2：创建 `SkinStore.ets`**

照 `HistoryLocalStore.ets` 的模式（STORE_NAME `'ohBiliSkin'`、key `'skinId'`、Preferences 实例缓存、`globalThis.appContext`、BusinessError catch + BLog.e）：`static async getSkinId(): Promise<string>`（无记录/失败返回 `DEFAULT_SKIN_ID`）、`static async putSkinId(id: string): Promise<void>`。

- [ ] **步骤 3：创建 `ThemeManager.ets`**

```ts
@ObservedV2
export class ThemePalette { @Trace public pageBg: string = ''; /* …25 字段全部如此 */ }
export const theme: ThemePalette = new ThemePalette();

export class ThemeManager {
  static isDarkMode(): boolean;          // 逻辑从 ThemeUtil.isDarkMode 原样移入（读 AppStorage 'ohBiliColorMode'，回落 globalThis.appContext 配置）
  static currentSkinId(): string;
  static async load(): Promise<void>;    // SkinStore.getSkinId → 记录 skinId → reResolve
  static async setSkin(id: string): Promise<void>;  // 未知 id 忽略；赋值 → reResolve → SkinStore.putSkinId
  static reResolve(): void;              // isDark → SKINS 定位 → 就地重写 theme 全部 25 字段
  static applyBars(): void;              // 原 ThemeUtil.applyThemeBars 逻辑移入，读 theme 字段
}
```

依赖规避循环 import：ThemeManager 只 import SkinDefs/SkinStore/`utils/WindowManager`，**不 import ThemeUtil**；`applyBars` 内 `WindowManager.setLayoutFullScreen(false, theme.surface, theme.textPrimary, theme.surface, theme.textPrimary)` + `getMainWindow()?.setWindowBackgroundColor(theme.pageBg)`（原 `#1E1E1E`/`#E6E6E6`/`#121212`/`#FFFFFF` 硬编码全部由 theme 字段取代）。

- [ ] **步骤 4：`ThemeUtil.ets` 改为委托（API 面不变）**

`isDarkMode()` → `ThemeManager.isDarkMode()`；`applyColorMode()` 原样保留（不依赖 theme）；`statusBarBgColor()` → `theme.surface`；`statusBarContentColor()` → `theme.textPrimary`；`applyThemeBars()` → `ThemeManager.applyBars()`。顶部 `import { theme, ThemeManager } from '../theme/ThemeManager'`。

- [ ] **步骤 5：color.json 补齐 + 改名**

base/dark 两份：25 token 全量补齐（B站粉浅/深值，逐字照规格§四）+ 保留 `start_window_background`；`brand_pink` 改名 `brand_primary`（值 `#fb7299`，dark 同值）。grep `$r('app.color.brand_pink')`（3 处）全部改为 `theme.brandPrimary`（import 相应加入）。

- [ ] **步骤 6：`common/Index.ets` 导出**

`export { theme, ThemeManager, ThemePalette } from './src/main/ets/theme/ThemeManager'`、`export { SkinDef, SkinValues, SKINS, DEFAULT_SKIN_ID } from './src/main/ets/theme/SkinDefs'`。

- [ ] **步骤 7：Ability 与 Splash 接线**

`PhoneAbility.onWindowStageCreate`：现有初始化保持，`ThemeUtil.applyThemeBars()` + `loadContent` 两步挪进 `ThemeManager.load().then(() => { ThemeUtil.applyThemeBars(); windowStage.loadContent('pages/Splash', (err, data) => {...原有回调}); })`。`PhoneAbility.onConfigurationUpdate`：`ThemeManager.reResolve()` 加在 `ThemeUtil.applyThemeBars()` 之前。`TabletAbility` 同样接线（load + onConfigurationUpdate 若存在则同样处理）。`Splash.ets` `aboutToAppear`：现有 `applyColorMode` 调用之后加 `ThemeManager.reResolve()` 与 `ThemeUtil.applyThemeBars()`（保持既有调用顺序，重解析在前）。

- [ ] **步骤 8：验证**

`devecocli check arkts`（本任务全部改动 .ets）→ `devecocli build --modules phone tablet` SUCCESS → 真机部署：App 正常启动进首页；浅色状态栏白底黑字、深色 `#1E1E1E` 底 `#E6E6E6` 字（与改前一致）；窗口底色浅 `#F3F4F6`/深 `#121212`；深浅三态切换状态栏跟随（此时页面仍走资源层，行为应与改前完全一致）。

- [ ] **步骤 9：Commit**

`git add` 上述文件；`git commit -m "feat(theme): 主题色板引擎与启动接线"`

### 任务 2：设置页皮肤选择与深浅联动

**文件：**
- 修改：`product/phone/src/main/ets/pages/Setting.ets`

- [ ] **步骤 1：实现皮肤行与选择菜单**

`import { theme, ThemeManager, SKINS } from '@ohos/common'`。外观区块（深浅模式行下方）加「皮肤」行：`SettingRow` 样式，右侧显示当前皮肤名（`SKINS` 按 `ThemeManager.currentSkinId()` 定位）。行 `.bindMenu` 弹三项菜单：每项 Row{ 三色预览条（该皮肤在**当前深浅模式**下的 brandPrimary/brandSecondary/pageBg 三个色块）+ 皮肤名 + 当前项 `✓` }；点选调 `ThemeManager.setSkin(id)`。既有 `onColorModeChange`（`@Watch`）里加 `ThemeManager.reResolve()`（在现有 `applyColorMode` 之后）。

- [ ] **步骤 2：验证**

check → build SUCCESS → 真机部署走查：
1. 设置→皮肤→「深海蓝」：设置页与首页**即时**变蓝调，状态栏/窗口底同步，无残留旧色（审查重点 2）；
2. 切「AMOLED 纯黑」+ 深色模式：页面底纯黑 `#000000`；
3. 杀进程冷启动：仍是 AMOLED，首帧即深底不闪浅（审查重点 4、5）；
4. 深浅三态（跟随系统/浅色/深色）各切换一次：皮肤取值随深浅正确变化（审查重点 3 部分覆盖）；
5. 恢复「B站粉」。

- [ ] **步骤 3：Commit**

`git commit -m "feat(theme): 设置页皮肤选择与深浅联动"`

### 任务 3：Player.ets 取色接入色板（含深色模式修复）

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`（93 处硬编码 + 文件内全部 `$r('app.color.*')`）

- [ ] **步骤 1：扫描定清单**

`Select-String` 扫 `'#hex'`、`Color.` 枚举、`$r('app.color`，记录处数基线（预期硬编码 ≈93、`$r` 若干）。

- [ ] **步骤 2：按映射决策表替换**

含用户上报的问题点：弹幕/清晰度/解码/倍速**设置弹层**、清晰度弹窗、toast——浮层底 `surfaceElevated`、文字 `textPrimary` 系、选中态 `brandPrimary`。遵守 Player 特例（视频叠加层白字保留 `'#FFFFFF'`，黑底走 playerBg/playerControlBg）。

- [ ] **步骤 3：验证**

check → build SUCCESS → 真机走查（深浅两模式各一遍）：播放页打开设置弹层（弹幕/清晰度/解码/倍速四个面板）深色下全部呈深色（浅色下无错乱）；清晰度弹窗、投币/收藏入口正常；播放/暂停/进度拖动/弹幕开关/全屏/锁定/横屏控制条/3s 细条回归无异常（审查重点 1）。

- [ ] **步骤 4：Commit**

`git commit -m "refactor(theme): 播放器取色接入色板并修复深色模式"`

### 任务 4：视频域组件取色接入色板

**文件：**
- 修改：`common/src/main/ets/components/video/VideoTopBar.ets`、`VideoRelated.ets`、`VideoDialogs.ets`、`CoinDialog.ets`、`ReplyItem.ets`、`ReplyDetail.ets`、`VideoReply.ets`、`common/src/main/ets/components/home/RecommendItem.ets`（合计 ≈57 处硬编码 + 各文件 `$r`）

- [ ] **步骤 1：扫描定清单**（同任务 3 步骤 1，八个文件）

- [ ] **步骤 2：按映射决策表替换**

含用户上报的视频标签胶囊（`#f5f5f5` 底 → `surfaceSoft`，文字 → `textSecondary`）；收藏夹/清晰度弹窗（VideoDialogs）底 → `surfaceElevated`；投币弹窗（CoinDialog）同。

- [ ] **步骤 3：验证**

check → build SUCCESS → 真机走查（深浅两模式）：视频页顶栏（返回/更多菜单）、标题/简介/标签区、收藏/投币/分享弹窗、评论区（评论项/回复详情/展开）、推荐卡片（含 ∨ 不感兴趣菜单）（审查重点 1）。

- [ ] **步骤 4：Commit**

`git commit -m "refactor(theme): 视频域组件取色接入色板"`

### 任务 5：首页/搜索/我的族页面与基础组件取色接入色板

**文件：**
- 修改（phone 页面）：`Index.ets`、`Home.ets`、`Recommend.ets`、`Popular.ets`、`Search.ets`、`TopSearch.ets`、`SearchResult.ets`、`Login.ets`、`Mine.ets`、`Splash.ets`、`Setting.ets`、`About.ets`、`Feedback.ets`、`LogDetail.ets`、`OfflineCache.ets`
- 修改（common 组件）：`components/base/`（SlideTabBar、OhNavBar、SettingRow、SettingSwitchItem、SettingTextItem）、`components/home/`（SearchBar、PopularItem、HomePullToRefresh）、`components/mine/`（UserHead、UserState、MineOpt、MoreServer）
- 修改：`product/phone/src/main/ets/phoneability/PhoneAbility.ets`（ImageKnife 占位色 `'#10a5ff'` → `theme.brandSecondary` 需在 onCreate；onCreate 早于 palette load——改为常量 `'#23ade5'` 字面量并进白名单，避免时序依赖）

- [ ] **步骤 1：扫描定清单**（本任务全部文件；顺带 grep `'#10a5ff'`）

- [ ] **步骤 2：按映射决策表替换**（含 SlideTabBar 指示条与文字色、OhNavBar、搜索框、登录页、我的页九宫格）

- [ ] **步骤 3：验证**

check → build SUCCESS → 真机走查（深浅两模式）：首页三分栏、推荐/热门列表、搜索全链路（搜索页/热搜/结果）、登录页、我的页、设置页、离线缓存（审查重点 1）。

- [ ] **步骤 4：Commit**

`git commit -m "refactor(theme): 首页搜索我的族取色接入色板"`

### 任务 6：视频/番剧/个人页/消息族取色接入色板

**文件：**
- 修改（phone 页面）：`Video.ets`、`Bangumi.ets`、`BingeWatch.ets`、`UserSpace.ets`、`FollowList.ets`、`Chat.ets`、`History.ets`、`WatchLater.ets`、`Message.ets`、`Moments.ets`、`Favorite.ets`、`FavDetail.ets`、`Gallery.ets`
- 修改（common 组件）：`components/dynamic/` 全部 7 文件、`components/message/MessageFeedDataSource.ets`、`components/video/ReplyTextView.ets`、`components/video/VideoOverview.ets`

- [ ] **步骤 1：扫描定清单**

- [ ] **步骤 2：按映射决策表替换**（番剧页选集 chip、追番列表、历史列表删除态 `danger`、稍后再看、动态卡片、消息三 tab、私信气泡）

- [ ] **步骤 3：验证**

check → build SUCCESS → 真机走查（深浅两模式）：视频详情页骨架、番剧详情（选集/追番按钮/评分）、追番页两子 tab、用户主页（关注/粉丝列表）、私信会话页、历史/稍后再看/收藏、动态页、消息中心、图片查看器（审查重点 1）。

- [ ] **步骤 4：Commit**

`git commit -m "refactor(theme): 视频番剧个人页消息族取色接入色板"`

### 任务 7：收尾清零与全量回归

**文件：**
- 修改：`.gitignore`、`CHANGE.md`

- [ ] **步骤 1：`.gitignore` 追加 `.superpowers/`**

- [ ] **步骤 2：白名单化 grep 清零验证**

对 git 跟踪的 `common` + `product/phone` 的 `src/main` 范围（排除 tablet、oh_modules、build 产物）执行：`'#hex'` 字面量、`Color.` 枚举、`$r('app.color.` 三类扫描，**白名单外零命中**。白名单：`start_window_background`（color.json/启动窗）、`WindowManager.ts` 的 COLOR_WHITE/COLOR_BLACK 常量、PhoneAbility ImageKnife `'#23ade5'`、Player.ets 视频叠加层 `'#FFFFFF'`、`Color.Transparent`、ohosTest。有白名单外命中则回到对应任务修（不新增任务）。

- [ ] **步骤 3：全量回归**

`devecocli build --modules phone tablet` SUCCESS → 真机：三皮肤（B站粉/深海蓝/AMOLED）× 两模式全量走查主流程（首页/热门/视频播放+弹层/番剧/追番/历史/我的/设置/搜索），皮肤切换即时、重启持久、状态栏/窗口底正确（审查重点 1-5 总验收）。

- [ ] **步骤 4：CHANGE.md**

追加主题系统条目（通用色表/三皮肤/深色模式修复/设置入口）。

- [ ] **步骤 5：Commit**

`git commit -m "chore(theme): 收尾清零与全量回归"`
