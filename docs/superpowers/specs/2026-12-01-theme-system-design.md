# 通用色表与主题皮肤系统设计书

- 日期：2026-12-01
- 状态：待审阅
- 范围：common + phone 全模块颜色取值改造；tablet 模块本期不改造（沿用资源层，保持深浅正确）
- 来源：用户真机反馈 5 项中的 ②「深色模式补漏」升级而来（处理顺序 ②①④③⑤ 的第一项）

## 一、背景与决策

用户原报：播放器设置/清晰度弹窗、视频标签未跟随深色模式。头脑风暴后需求升级为：**全项目统一语义色表，支持多皮肤（整套全换，含背景/表面色）× 深浅模式**。三项关键决策已确认：

1. **皮肤范围**：整套全换——皮肤不仅换强调色，背景、表面、卡片底色都跟随（如 AMOLED 纯黑改页面底色）。
2. **运行时机制**：ThemeManager 全局色板（`@ObservedV2` + `@Trace`），皮肤切换即时生效。
3. **首批皮肤**：B站粉（默认）+ 深海蓝 + AMOLED 纯黑。

ArkUI 资源系统只有 base/dark 两个限定目录、`$r` 为编译期定值，**不支持运行时换肤**——这是引入运行时色板层的根本原因。

## 二、现状摘要（代码侦察结论）

| 项 | 现状 |
|---|---|
| 语义色资源 | `common/.../base/element/color.json` 15 token + `dark/` 14 token，命名健康（page_bg/surface/text_*/divider/border/brand_pink…） |
| 取色方式 | `$r('app.color.*')` 400 处（common 132 + product 268）；硬编码约 260 处（hex6-8 195 + `Color.` 枚举 61 + WindowManager.ts 3）；Player.ets 一家 93 处居首 |
| 深浅模式 | `ThemeUtil.ets`（isDarkMode / applyColorMode→ApplicationContext.setColorMode / applyThemeBars 状态栏）；Setting.ets 三态（跟随系统/浅色/深色，AppStorage `ohBiliColorMode`，`@StorageLink`+`@Watch` 联动） |
| 深色缺口 | 用户上报：播放器设置弹层（弹幕/清晰度/解码/倍速）、视频标签胶囊；侦察另见 VideoTopBar、CoinDialog、ReplyItem 等同类缺口，一并修 |
| 持久化 | 皮肤选择需新增持久化（Preferences，照 `HistoryLocalStore` 的 appContext + 实例缓存模式新建 SkinStore） |

统计口径：git 跟踪的三模块 `src/main` 范围（排除 oh_modules 内 common 副本、build 产物、临时目录）。硬编码分布 top：Player.ets 93；视频域 8 文件合计约 57（VideoTopBar 15、VideoRelated 10、RecommendItem 10、VideoDialogs 6、CoinDialog 5、ReplyItem 5、ReplyDetail 3、VideoReply 3）；其余散布于 40+ 文件。

## 三、架构

### 分层

```
ThemeManager.ets（单例，common/.../theme/）
  ├─ ThemePalette：@ObservedV2 类，26 个 @Trace string 字段（'#RRGGBB'，可直接喂 backgroundColor/systemBar）
  ├─ 状态：skinId、colorMode（读 AppStorage 'ohBiliColorMode' + 系统变化）
  ├─ load()：Preferences 读 skinId → resolve(skin, mode) → 就地重写 palette 全部字段
  ├─ setSkin(id)：重解析 + 重写 + 状态栏/沉浸栏联动（扩展 applyThemeBars）
  └─ skins.ets：皮肤定义表（ThemeDef 类）
UI 消费：import { theme } → theme.surface / theme.textPrimary / theme.brandPrimary …
```

### 兼容性依据（已文档验证，无需 spike）

官方 FAQ 1037 场景二方案二明确：**V1 `@Component` 以普通成员持有 `@ObservedV2` 实例，`build()` 中读 `@Trace` 属性即被依赖追踪，修改即刷新**（示例：V1 子组件普通成员读 AppStorageV2 共享的 @ObservedV2 实例自动同步）。唯一红线：该实例**不得用 V1 装饰器（@State/@Link 等）修饰**。本项目页面全为 V1 `@Component`，以模块级单例导出 + 直接读取的方式接入，架构成立。`@ObservedV2`/`@Trace` 自 API 12 可用，compileSdkVersion 26 满足。

### 深浅模式与皮肤解析

- 色板 = f(skin, mode)；mode 沿用现有设置项（AppStorage `ohBiliColorMode`，跟随系统时监听系统变化）。
- 切换皮肤/模式 → ThemeManager 重写 palette 字段 → 全 UI 即时刷新，无需重启。
- 两个重解析接线点：① Setting 切深浅（`onColorModeChange`）触发 ThemeManager 重解析；② 跟随系统时 `PhoneAbility.onConfigurationUpdate` 触发重解析。
- `ApplicationContext.setColorMode` 继续调用：native dark 资源目录保留，**过渡期未改造页面深浅依然正确**；`start_window_background` 等启动期颜色只能走资源，不纳入运行时层。
- 皮肤持久化：Preferences `ohBiliSkin`（SkinStore，照 HistoryLocalStore 模式）。

### 初始化时序（builder check 修正）

- 项目无 EntryAbility，实为 **PhoneAbility / TabletAbility** 两处：`ThemeManager.load()` 在两个 Ability 的 `onWindowStageCreate` 内调用（tablet 不换肤也 load 默认皮肤，保持窗口色一致）。
- skinId 读取（Preferences 异步）在 `onWindowStageCreate` 内 await 完成后再 `loadContent`，保证首帧前色板就绪。
- `'ohBiliColorMode'` 要到 Splash 模块 `PersistProp` 执行后才进 AppStorage——**首帧深浅按系统配置判定**（与现状 `applyColorMode` 在 Splash.aboutToAppear 才应用一致）；Splash.aboutToAppear 补一次 ThemeManager 重解析，避免 AMOLED 用户首帧闪默认浅色。

### 状态栏/窗口色联动（builder check 修正）

`ThemeUtil.applyThemeBars` 内的 `setWindowBackgroundColor('#121212'/'#FFFFFF')` 与 statusBar 四色（`#1E1E1E`/`#E6E6E6` 等）全部参数化为读 palette 值，纳入 T0；`WindowManager.setLayoutFullScreen` 的 bar 色参数本就是 string，直接喂 palette。

### 命名迁移

`brand_pink` 更名 `brand_primary`（皮肤无关命名，蓝皮肤下 "pink" 误导）；color.json 同步改名，664 处引用随 sweep 批次统一。

## 四、语义色表（26 token 定稿）

设计值如下（实现时可微调观感，token 集不再增删）：

| token | 语义 | B站粉·浅 | B站粉·深 | 深海蓝·浅 | 深海蓝·深 | AMOLED·深 |
|---|---|---|---|---|---|---|
| page_bg | 页面底 | #F3F4F6 | #121212 | #F0F4F8 | #0C1A26 | #000000 |
| surface | 卡片/面板 | #FFFFFF | #1E1E1E | #FFFFFF | #12232F | #0A0A0A |
| surface_soft | 次级底（胶囊/输入框底） | #F6F6F6 | #2A2A2A | #EEF3F8 | #1A2E3D | #141414 |
| surface_elevated | 弹窗/浮层底 | #FFFFFF | #262626 | #FFFFFF | #1C3245 | #0F0F0F |
| text_primary | 主文字 | #333333 | #E6E6E6 | #2A3540 | #E2EAF2 | #E8E8E8 |
| text_mid | 中文字 | #666666 | #C2C2C2 | #51606E | #B9C6D2 | #C6C6C6 |
| text_secondary | 次文字 | #888888 | #A6A6A6 | #71808E | #94A5B4 | #A8A8A8 |
| text_tertiary | 三级文字 | #999999 | #8E8E8E | #82909E | #7E92A4 | #909090 |
| text_faint | 弱文字 | #AAAAAA | #787878 | #93A1AF | #68809A | #808080 |
| tab_inactive | 未选中标签 | #6B6B6B | #8F8F8F | #75828E | #8FA0B0 | #8C8C8C |
| divider | 分割线 | #EEEEEE | #333333 | #E3E9F0 | #1E3446 | #1C1C1C |
| border | 描边 | #D6D6D6 | #3A3A3A | #C9D4DE | #24405A | #262626 |
| icon_secondary | 次级图标 | #CCCCCC | #6E6E6E | #BFC9D3 | #5A7288 | #666666 |
| placeholder | 占位文字 | #BBBBBB | #5A5A5A | #ACB8C4 | #4E6680 | #5A5A5A |
| brand_primary | 品牌主色 | #FB7299 | #FB7299 | #23ADE5 | #38B6FF | #FB7299 |
| brand_primary_soft | 品牌淡底（选中底） | #FDEBF1 | #3A2A31 | #E3F2FB | #12293A | #2A1A21 |
| on_brand | 品牌色上文字 | #FFFFFF | #FFFFFF | #FFFFFF | #06263A | #FFFFFF |
| brand_secondary | 次品牌色（链接/小电视蓝） | #23ADE5 | #23ADE5 | #FB7299 | #FB7299 | #23ADE5 |
| success | 成功/追番完成 | #2AC864 | #2AC864 | #2AC864 | #3BC96E | #2AC864 |
| danger | 危险/点踩/删除 | #F25D57 | #E85D6A | #F25D57 | #E85D6A | #E85D6A |
| warning | 警告/过期提示 | #FF9F43 | #FF9F43 | #FF9F43 | #FF9F43 | #FF9F43 |
| badge_premium | 大会员标 | #F6BA47 | #F6BA47 | #F6BA47 | #F6BA47 | #F6BA47 |
| mask | 遮罩 | #66000000 | #99000000 | #66000000 | #99000000 | #99000000 |
| player_bg | 播放器底（不随皮肤变） | #000000 | #000000 | #000000 | #000000 | #000000 |
| player_control_bg | 播放器控制底 | #66000000 | #66000000 | #66000000 | #66000000 | #66000000 |
| start_window_background | 启动窗（仅资源层） | #FFFFFF | #121212 | —（资源） | — | — |

说明：
- AMOLED 皮肤浅色模式回落 B站粉浅色（设置项标注「深色」）；深海蓝皮肤浅/深均完整调校。
- `player_bg`/`player_control_bg` 三皮肤同值，纳入色表是为了让播放器取色也走统一通道（消灭 Player.ets 的 165 处硬编码）。
- color.json 补齐 26 token 的 base/dark 两份（B站粉值），作为 `$r` 兜底与过渡期原生深色；运行时层为准。

## 五、设置页

- 「外观」区块：现有深浅模式项 + 新增「皮肤」项。
- 皮肤选择：列表项 = 品牌色块预览条（brand_primary/brand_secondary/page_bg 三色条）+ 名称，点选即时生效并写 Preferences。
- 切换后 ThemeManager 联动重设状态栏/沉浸栏颜色（扩展 ThemeUtil.applyThemeBars 接受 palette 参数）。

## 六、改造批次（SDD 任务预览）

| 批 | 内容 | 规模 |
|---|---|---|
| T0 | 主题系统骨架：ThemeManager/ThemePalette/skins 三皮肤定义/SkinStore(Preferences)/PhoneAbility+TabletAbility 接线/Splash 重解析/设置页皮肤项/applyThemeBars+窗口色参数化/color.json 补齐改名 | 新增 ~4 文件 + Setting/ThemeUtil/两 Ability/Splash 改动 |
| T1 | Player.ets sweep：93 处硬编码 → theme token（含用户上报的设置弹层、清晰度弹窗）+ 文件内 `$r` 一并替换 | 93+ |
| T2 | 视频域组件 sweep：VideoTopBar/VideoRelated/VideoDialogs/CoinDialog/ReplyItem/ReplyDetail/VideoReply/RecommendItem（含视频标签胶囊），约 57 处 + 各文件 `$r` | ~57 |
| T3a | 页面层 sweep（首页/推荐/热门/搜索族）：Home/Recommend/Hot/Search/Login 等 + 对应 `$r` 替换 + PhoneAbility ImageKnife 占位色 `#10a5ff` | ~100+ |
| T3b | 页面层 sweep（视频/番剧/个人页族）：Video/Bangumi/BingeWatch/UserSpace/FollowList/Chat/History/WatchLater/Setting/SlideTabBar 等 + 对应 `$r` 替换 | ~200+ |
| T4 | 收尾：白名单化 grep 清零验证（限定 git 跟踪 src/main；白名单：start_window_background、WindowManager 常量、ImageKnife 占位色若留用、ohosTest）、`.superpowers` 加入 .gitignore、全模块 build、真机深浅/三皮肤切换回归、CHANGE.md | — |

每批独立成值（check → build → 真机验证 → commit），T0 完成即具备换肤能力，后续为纯机械替换。

## 七、风险与对策

| 风险 | 对策 |
|---|---|
| `@Trace` 在 V1 build 中追踪失效 | 文档已证实可行（FAQ 1037 场景二方案二）；T0 完成后真机先验设置页切皮肤，再进 T1 |
| 全量替换漏改/错改 | 收尾 grep 清单：hex 字面量、`Color.` 枚举、`$r('app.color.*')` 白名单化（仅 start_window_background）；check arkts + 真机回归兜底 |
| 性能 | `@Trace` 属性级更新；切换时一次性全 UI 刷新可接受；不切换时零额外开销 |
| tablet 不同步 | tablet 沿用资源层（color.json 补齐后深浅仍正确）；tablet 皮肤化列 backlog |
| 中途中断 | T0 独立成值，T1-T3 每批独立成值可暂停 |

## 八、验收标准

1. 深色模式下：播放器设置弹层、清晰度弹窗、视频标签、VideoTopBar、投币弹窗等全部正确呈深色。
2. 设置→皮肤：三款皮肤点选即时生效（不重启）；深浅模式切换后皮肤取值同步正确。
3. AMOLED 皮肤深色：页面底纯黑 `#000000`；深海蓝皮肤页面底呈深蓝调。
4. 收尾 grep（限定 git 跟踪的 `src/main` 范围）：白名单外硬编码与 `$r` 颜色引用清零（白名单：start_window_background、WindowManager 常量、ohosTest）。
5. `devecocli build --modules phone tablet` 通过；真机回归首页/视频/番剧/设置主流程。

## 九、与其他四项反馈的关系

- ①分栏滑动跟手：SlideTabBar 指示条色改用 `theme.brandPrimary`，色表先行铺路。
- ④番剧评论区：新评论区组件直接按 theme 取色。
- ③番剧索引、⑤分区页：新页面一律 theme 取色；color.json 不再新增 UI token。
