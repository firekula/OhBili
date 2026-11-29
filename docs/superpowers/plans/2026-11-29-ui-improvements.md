# 播放器与界面体验优化（9 项）实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 落实设计书的 9 项改进：全屏按钮移位、锁定图标对调、云端历史同步与续播、用户主页增强（粉丝/关注列表、私信、操作行、动态分栏、投稿自动重试）、视频详情标题/简介/标签、推荐不感兴趣按钮、分栏蓝线滑动动画、控制栏 3s 自动隐藏、弹幕设置改造。

**架构：** 全部改动在既有分层内扩展：`Api.ts`（装饰器声明端点）→ `TaskManager.ts`（taskPool worker + wbi 签名）→ `ApiManager.ets`（业务封装/降级）→ 页面/组件。UI 复用既有组件（OhNavBar、RecommendItemView、DynamicItemView、SettingTextItem 等），新增公共组件仅 `SlideTabBar`。

**技术栈：** ArkTS（API 12+，AvPlayer、@ohos/danmakuflamemaster、PersistentStorage、Preferences、router）。

**规格：** `docs/superpowers/specs/2026-11-29-ui-improvements-design.md`（本计划的论证依据；执行者两份都读）。

## 全局约束

- 每任务验证循环：`devecocli check arkts <本轮全部改动 .ets/.ts 文件>`（每任务一次）→ `devecocli build --modules phone tablet`（必须 SUCCESS）→ 模拟器部署 `devecocli run --skip-build --module phone --device "Mate 90 Pro"` 按任务验收点手工验证 → commit。
- 测试设备：模拟器 Mate 90 Pro（127.0.0.1:5555）。真机 nova 14 Ultra（54RUT25529005845）属用户，禁止部署。包名 com.wathinst.ohbili。
- 项目无单测基建；「测试」即上述验证循环。
- 新持久化键必须在 `product/phone/src/main/ets/pages/Splash.ets`（PersistProp 声明区 :75-106）以 `PersistentStorage.PersistProp` 声明；键值风格沿用现状（中文值，如现有 `'跟随系统'`）。
- 新页面加入 `product/phone/src/main/resources/base/profile/main_pages.json`；页面导航一律经 `NavHelper` 静态方法并复制 `deviceInfo.deviceType !== 'phone'` 门禁（NavHelper.ets:28-31 模式）。
- 网络分层：Api.ts `@GET/@POST`（POST+csrf 先例 Api.ts:575-582、:913）→ TaskManager.ts `taskPool.Task`+`"use concurrent"`（:61）→ ApiManager.ets 封装。wbi 用 `WbiSigner.signParams`（WbiSigner.ets:80）；cookie 用 `LoginHelper`；csrf 用 `ApiManager.getCsrf()`。
- 品牌粉 `#fb7299`；分栏选中蓝 `#1698CE`（各接入点保持现有配色与 inactive 色 `app.color.tab_inactive`）。
- 新代码禁止新增 `any`/类型断言；存量 `any` 不动。对象字面量必须有显式类型上下文。
- 端点不可用按设计书降级链处理（探测→降级→本地保底），任何失败不得白屏/崩溃。
- 未登录态所有新功能优雅降级：写操作引导登录（仿 VideoRelated.ets:147-175 onFollowClick），读操作空态提示。
- Commit 风格沿用现有：`feat(scope): 中文描述`。

## 审查重点（Review Focus）

1. **刚点开就上报污染历史**：播放 <5s 的进度绝不能写入历史（用户点错立刻返回，官方历史不该出现）。→ 任务 7 验证点含「播放 3 秒内退出，历史页无该记录」。
2. **看完仍显示未看完**：距结尾 <30s 必须按完整时长上报。→ 任务 7 验证点含「播至片尾，进度为完整时长」。
3. **自动隐藏误伤操作**：暂停/菜单打开/锁定/弹幕输入聚焦时控制栏不得隐藏；细进度条不得与控制栏同时显示。→ 任务 2 逐排除态验证。
4. **弹幕设置升级突变**：老用户旧倍率字号（如 '1.4X'）升级后不得回退默认或跳变超一档。→ 任务 3 迁移验证。
5. **弹幕区域收缩后库内定位错乱**：1/4 屏区域下滚动/顶部/底部弹幕轨道测量须正常，切换即时生效。→ 任务 3 三档切换逐档目测。

---

### 任务 1：播放器控制微调（①全屏按钮移位＋②锁定图标对调）

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`（控制行 :1896-1910、进度行 :1921 起、锁定按钮 :719/:740）

- [ ] **步骤 1：全屏按钮从控制行移到进度行**

删除控制行 Row 末尾的全屏/半屏按钮块（Player.ets:1896-1910，`!mIsFullScreen` 与 `mIsFullScreen` 两个分支整体），原样移入进度行 Row（Player.ets:1921 起）`Slider` 之后，加 `.margin({ left: 8 })`。Slider 已有 `.layoutWeight(1)`，按钮自然位于行最右。

- [ ] **步骤 2：锁定按钮图标对调**

交换 Player.ets:719 与 :740 两处的资源引用：未锁定态显示 `$r('app.media.ic_player_unlock')`（开锁），锁定态显示 `$r('app.media.ic_player_lock')`（闭合锁）。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/components/video/Player.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 4：模拟器验证**

部署后打开任意视频：竖屏控制栏全屏按钮位于进度条同一行最右侧，点击进全屏正常；控制行（弹幕输入那行）不再有全屏按钮。锁定按钮：未锁定时为开锁样式，点击锁定后变闭合锁样式，再点解锁恢复。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/components/video/Player.ets
git commit -m "feat(player): 全屏按钮移至进度行右端；锁定按钮图标状态对调"
```

### 任务 2：控制栏 3s 自动隐藏＋细进度条修正（⑧）

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`（细进度条 :620-630、mIsShowCtl :95、单击切换 :2009、PlayerControlView 交互区）
- 修改：`common/src/main/resources/base/element/color.json`（新增 brand_pink）

- [ ] **步骤 1：公共颜色资源**

`common/src/main/resources/base/element/color.json` 新增 `"brand_pink": "#fb7299"`。细进度条（Player.ets:623-628）`.color(Color.Red).height(2)` 改为 `.color($r('app.color.brand_pink')).height(1)`；控制栏 Slider（:1938）`.selectedColor('#fb7299')` 改为 `.selectedColor($r('app.color.brand_pink'))`。其余 `#fb7299` 硬编码不动。

- [ ] **步骤 2：自动隐藏定时器**

PlayerView struct（Player.ets:70）新增 `private mCtlAutoHideTimer: number = -1;`。新增方法：

```
private resetCtlHideTimer(): void
```

逻辑：`clearTimeout` 旧定时器；若处于排除态（`mState != IPlayStatus.PLAY`、`mSheetVisible`、`mIsLocked`、弹幕输入条可见状态变量为真）则不再启动；否则 `setTimeout` 3000ms 后置 `this.mIsShowCtl = false`（先判 `mDestroyed`）。

- [ ] **步骤 3：交互重置收敛**

- `mIsShowCtl` 加 `@Watch('onCtlShown')`，回调内：值为 true 时调 `resetCtlHideTimer()`。
- PlayerControlView 新增回调属性 `onCtlInteract: () => void = () => {}`，在其 Slider `onChange`（:1942）、菜单/清晰度/倍速入口点击处调用；Player.ets 创建 PlayerControlView 处（:638 起）传 `onCtlInteract: () => { this.resetCtlHideTimer(); }`。
- 页面隐藏/销毁路径清理定时器（releasePlayer 与 onPageHide 处，仿 mHideCheckTimer 清理）。

- [ ] **步骤 4：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/components/video/Player.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 5：模拟器验证（逐排除态）**

播放中 3s 无操作：控制栏隐藏，底部出现 1vp 粉色进度条且与播放进度同步；点击屏幕控制栏恢复、细条消失。拖动进度条/打开三点菜单/弹幕输入聚焦：不隐藏或重置计时。暂停态：不隐藏。锁定态：不隐藏。

- [ ] **步骤 6：Commit**

```bash
git add common/src/main/ets/components/video/Player.ets common/src/main/resources/base/element/color.json
git commit -m "feat(player): 控制栏 3 秒自动隐藏；细进度条 1vp 品牌粉"
```

### 任务 3：弹幕设置改造（⑨）

**文件：**
- 修改：`product/phone/src/main/ets/pages/Splash.ets`（PersistProp 区 :80 后）
- 修改：`common/src/main/ets/components/video/Player.ets`（danmakuPane :2270-2327、解析 :1355-1373、DanmakuView 层 :632-636、弹幕上下文配置处）
- 修改：`common/src/main/ets/model/proto/DanmakuParser.ets`（字号解析 :32-33）
- 修改：`product/phone/src/main/ets/pages/Setting.ets`（弹幕设置区 :86-96）

- [ ] **步骤 1：新持久化键与迁移**

Splash.ets:81 后新增：

```
PersistentStorage.PersistProp('danmuFontPx', '25');
PersistentStorage.PersistProp('danmuRenderStyle', '描边');
PersistentStorage.PersistProp('danmuDisplayArea', '1/2屏');
```

一次性迁移（PersistProp 之后执行，AppStorage 布尔键 `ohBiliDanmuMigrated` 防重）：若旧 `danmuFontSize != '1.0X'` 且 `danmuFontPx == '25'`，则 `danmuFontPx = String(Math.round(Number.parseFloat(danmuFontSize) * 25))`，并置迁移标志。

- [ ] **步骤 2：解析层改绝对字号**

DanmakuParser.ets:32-33 的倍率解析改为：读 `danmuFontPx`（AppStorage，缺省 '25'）直接作为字号基准值；旧键 `danmuFontSize` 不再参与解析（保留键声明，不再读取）。

- [ ] **步骤 3：Player 弹幕设置弹层重建（Player.ets danmakuPane）**

四段布局，沿用现有白底弹层样式（标题 15/#333333、数值 13/#fb7299）：
1. 「弹幕字号」：显示 `danmuFontPx + 'vp'`；Slider min 15、max 40、step 1，value=parseFloat(danmuFontPx)，onChange 写回整数字符串并调 `onDanmakuSettingsChanged()`（替换原倍率滑条 :2283-2297）。
2. 「弹幕不透明度」：保留现状（:2298-2324）。
3. 「弹幕渲染」：两段选择「描边｜投影」（胶囊按钮，选中 `#fb7299` 白字），写 `danmuRenderStyle`，onChange 即时应用（见步骤 4）。
4. 「弹幕显示区域」：三段选择「1/4屏｜1/2屏｜3/4屏」，写 `danmuDisplayArea`。

删除 `mDanmakuScaleStr` 相关旧代码（:1355-1362、:1752、:2283-2297）。

- [ ] **步骤 4：渲染方式与显示区域生效**

- 渲染：弹幕上下文配置处按 `danmuRenderStyle`：'投影' → `setDanmakuStyle(DANMAKU_STYLE_SHADOW, 4)`（库原生支持，OhosDisplayer CONFIG_HAS_SHADOW=true；textShadowColor 已由解析链填充）；'描边' → 保持现状默认。`onDanmakuSettingsChanged` 内同步调用（库 DanmakuContext 支持运行时 setDanmakuStyle；若 .d.ts 不支持则重建弹幕上下文，验收不变）。
- 区域：DanmakuView 所在 Flex（Player.ets:632-636）`.height('100%')` 改为 `.height(this.danmakuAreaPercent())`，方法映射 '1/4屏'→'25%'、'1/2屏'→'50%'、'3/4屏'→'75%'；外层保持顶部对齐。`@StorageLink('danmuDisplayArea')` 驱动即时生效。

- [ ] **步骤 5：设置页同步**

Setting.ets：「弹幕字体大小」由 `SettingTextItem`（:94）改为内联滑条行（标题＋数值＋Slider 15-40，同弹层样式），读写 `danmuFontPx`；新增两行 `SettingTextItem`：「弹幕渲染」arr `['描边', '投影']` 键 `danmuRenderStyle`；「弹幕显示区域」arr `['1/4屏', '1/2屏', '3/4屏']` 键 `danmuDisplayArea`。删除旧 `danmuFontSizeArr`（:32）与对应行。

- [ ] **步骤 6：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/components/video/Player.ets common/src/main/ets/model/proto/DanmakuParser.ets product/phone/src/main/ets/pages/Splash.ets product/phone/src/main/ets/pages/Setting.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 7：模拟器验证（含迁移）**

先在旧版本设字号 '1.4X' 再升级（或手动预置 AppStorage）→ 迁移后为 35vp 量级，弹幕大小无突变回退。弹层滑条 15-40 实时改变弹幕大小；描边↔投影切换描边效果随之变化；三档区域切换弹幕仅出现在对应比例内且滚动/顶部/底部弹幕定位正常；杀进程重启设置保留；设置页四行读写一致。

- [ ] **步骤 8：Commit**

```bash
git add common/src/main/ets/components/video/Player.ets common/src/main/ets/model/proto/DanmakuParser.ets product/phone/src/main/ets/pages/Splash.ets product/phone/src/main/ets/pages/Setting.ets
git commit -m "feat(danmaku): 弹幕设置改绝对字号/描边投影切换/显示区域三档"
```

### 任务 4：SlideTabBar 分栏滑动指示器＋Home/Video 接入（⑦）

**文件：**
- 创建：`common/src/main/ets/components/base/SlideTabBar.ets`
- 修改：`common/Index.ets`（组件导出区，仿 :79-105）
- 修改：`product/phone/src/main/ets/pages/Home.ets`（TabBuilder :48-60、Tabs :79-96）
- 修改：`product/phone/src/main/ets/pages/Video.ets`（TabBuilder :265-283、Tabs :295-310）

- [ ] **步骤 1：SlideTabBar 组件**

V1 `@Component export struct SlideTabBar`，Props：

```
tabTitles: (string | Resource)[]   // 标题（静态传入）
@Link currentIndex: number         // 选中下标，双向
activeColor: string = '#1698CE'    // 选中色（含下划线）
barHeightVp: number = 40           // 行高
titleFontSize: number = 16         // 标题字号（Video 传 14）
barWidthPercent: string = '100%'   // 容器宽（Home 传 '80%'）
```

结构：外层 Column（底部 0.5 `app.color.border` 分隔线，保留原样式），内层 `Stack({ alignContent: Alignment.BottomStart })`：
- 标题行：每个标题一个 Column（`layoutWeight(1)`、居中、`height('100%')`），Text 颜色选中 `activeColor`/未选 `app.color.tab_inactive`，onClick 时 `animateTo` 切换 `currentIndex`；
- 下划线：一个 `Row`（高度 2、背景 `activeColor`、`width('100%' / tabTitles.length)`），`.translate({ x: 下划线X })`，X 由 `currentIndex × (行宽 / tabTitles.length)` 计算（行宽经 `onAreaChange` 缓存为 `@State barWidth: number`）；`currentIndex` 用 `@Watch` 驱动 `animateTo({ duration: 250, curve: Curve.Friction })` 更新 translate 的 `@State indicatorX: number`。

- [ ] **步骤 2：导出与接入**

`common/Index.ets` 导出 `SlideTabBar`。Home.ets：删除 TabBuilder，`Tabs({ index: this.currentIndex })`（原无 index 参数，补上）、`.barHeight(0)`，Tabs 上方插入 `SlideTabBar({ tabTitles: [推荐/热门/追番三资源], currentIndex: $currentIndex, barWidthPercent: '80%' })`——原 `barWidth('80%')` 移到 SlideTabBar 容器 `.width('80%')`。Video.ets：同样处理（`tabTitle: ResourceStr[]` 传入、`titleFontSize: 14`、`barHeightVp: 40`），保留 `replyItem != null` 时不渲染分栏的现状条件。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/components/base/SlideTabBar.ets common/Index.ets product/phone/src/main/ets/pages/Home.ets product/phone/src/main/ets/pages/Video.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 4：模拟器验证**

首页：点击「热门」「追番」蓝线平滑滑动（约 250ms，非瞬移），内容联动；左右滑动内容区蓝线跟随。视频页：「简介/评论 xx」同样动画；评论数标题动态刷新正常；进入二楼评论（replyItem）时分栏消失行为与原一致。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/components/base/SlideTabBar.ets common/Index.ets product/phone/src/main/ets/pages/Home.ets product/phone/src/main/ets/pages/Video.ets
git commit -m "feat(ui): SlideTabBar 分栏滑动指示器接入首页与视频页"
```

### 任务 5：视频详情标题/简介/标签（⑤）

**文件：**
- 修改：`common/src/main/ets/network/Api.ts`（新增 tags 端点）
- 修改：`common/src/main/ets/network/TaskManager.ts`、`common/src/main/ets/network/ApiManager.ets`（requestArchiveTags）
- 创建：`common/src/main/ets/model/response/TagArchiveResponse.ts`
- 修改：`common/Index.ets`（导出 TagArchiveTag）
- 修改：`common/src/main/ets/components/video/VideoRelated.ets`（VideoInfoView）

- [ ] **步骤 1：标签接口**

模型：`export interface TagArchiveTag { tag_id: number; tag_name: string; }`，响应为 data 直出的数组。Api.ts 仿 getHistory（:559）新增 `@GET("x/tag/archive/tags")`，`@Query('bvid') bvid` → `Response<TagArchiveTag[]>`；TaskManager/ApiManager 按现有三层模式封装为：

```
async requestArchiveTags(bvid: string): Promise<TagArchiveTag[]>
```

失败返回空数组（不抛出）。

- [ ] **步骤 2：VideoInfoView 改造**

- 标题行（VideoRelated.ets:72-104）整行加 `.onClick` 切换 `isShowMore`；`.maxLines(this.isShowMore ? 3 : 1)` 改为 `.maxLines(this.isShowMore ? 100 : 1)`（展开即完整标题）；箭头保留。
- 简介移出 isShowMore 块（:126-140 中删除 desc 行、保留 bvid 行）：新增常显简介块 `Text(this.vInfo.desc)`（`.fontSize(12)`、`maxLines(this.isDescExpanded ? 100 : 4)`、Ellipsis），超长时显示「展开/收起」文字按钮切换 `@State isDescExpanded: boolean = false`；desc 为空则整块不渲染。
- 标签：`@State tags: TagArchiveTag[] = []`，`aboutToAppear` 调 `requestArchiveTags(vInfo.bvid)`（失败静默）；简介块下方 `Flex({ wrap: FlexWrap.Wrap })` 平铺胶囊（`padding 4/8`、圆角 4、字号 11、背景 `#f5f5f5`、颜色 `app.color.text_secondary`），点击 `router.pushUrl({ url: "pages/SearchResult", params: { keyword: tag_name } })`（SearchBar.ets:122 先例）。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/network/ApiManager.ets common/src/main/ets/components/video/VideoRelated.ets common/src/main/ets/model/response/TagArchiveResponse.ts` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。（Api.ts/TaskManager.ts 为 .ts，仅需 build 通过。）

- [ ] **步骤 4：模拟器验证**

长标题视频：默认 1 行截断，点击标题或箭头展开完整多行标题，再点收起。长简介视频：简介默认可见、4 行截断，「展开」后全文。标签平铺显示、点击进入对应关键词搜索结果页。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/TagArchiveResponse.ts common/Index.ets common/src/main/ets/components/video/VideoRelated.ets
git commit -m "feat(video): 标题整行展开、简介直显可折叠、标签平铺跳搜索"
```

### 任务 6：推荐卡片「⋮」不感兴趣按钮＋dislike 接口（⑥）

**文件：**
- 修改：`common/src/main/ets/components/home/RecommendItem.ets`（封面 Stack :58-90）
- 修改：`common/src/main/ets/network/Api.ts`、`TaskManager.ts`、`ApiManager.ets`（reportFeedDislike）
- 修改：`product/phone/src/main/ets/pages/Recommend.ets`、`product/tablet/src/main/ets/pages/Recommend.ets`（hideFromRecommend/hideUpFromRecommend）

- [ ] **步骤 1：卡片角部按钮**

RecommendItem.ets 封面 Stack 内右上角加半透明黑底圆形按钮：`Text('⋮').fontSize(18).fontColor(Color.White).width(24).height(24).borderRadius(12).backgroundColor('#66000000')`，`.bindMenu(this.DislikeMenuBuilder())` 点击弹出与长按同款的 Menu（:116-132 复用）；长按 `bindContextMenu`（:39）保留。按钮 `.hitTestBehavior` 不拦截卡片点击（按钮区域点击只弹菜单）。

- [ ] **步骤 2：dislike 接口（可降级）**

实现前先对照 bilibili-API-collect「推荐」dislike 小节与 PiliPlus 对应实现确认端点与参数（候选：`POST /x/web-feed/dislike`，wbi 签名，`goto=av`、`id`（av 号）、`reason_id`、`csrf`；reason_id 1=视频不感兴趣、2=UP 主不感兴趣）。按三层模式封装：

```
async reportFeedDislike(aid: number, reasonId: number): Promise<boolean>
```

内部：未登录或 aid 无效直接返回 false；接口业务码非 0 返回 false。端点对 web cookie 不可用（-108/-352/-412）则保留封装并在方法头注释 TODO（设计书预案：仅本地移除）。

- [ ] **步骤 3：调用点**

phone/tablet Recommend.ets 的 `hideFromRecommend`/`hideUpFromRecommend` 内，本地移除后 fire-and-forget 调 `reportFeedDislike(vInfo.aid ?? 0, 1 或 2)`（`.catch(() => {})`），toast 文案不变。

- [ ] **步骤 4：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/components/home/RecommendItem.ets common/src/main/ets/network/ApiManager.ets product/phone/src/main/ets/pages/Recommend.ets product/tablet/src/main/ets/pages/Recommend.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 5：模拟器验证**

推荐卡片右上角「⋮」：点击弹两项菜单；「不感兴趣」移除该卡并 toast；「不看该 UP 的视频」移除该 UP 全部卡并 toast；长按菜单不回退；卡片其余区域点击正常进视频。接口失败时本地移除仍生效。

- [ ] **步骤 6：Commit**

```bash
git add common/src/main/ets/components/home/RecommendItem.ets common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets product/phone/src/main/ets/pages/Recommend.ets product/tablet/src/main/ets/pages/Recommend.ets
git commit -m "feat(home): 推荐卡片⋮不感兴趣按钮（云端 dislike 尝试+本地移除保底）"
```

### 任务 7：历史进度服务——本地记录＋云端上报（③a）

**文件：**
- 创建：`common/src/main/ets/utils/HistoryLocalStore.ets`（Preferences 封装）
- 创建：`common/src/main/ets/utils/HistoryProgressService.ets`（上报编排）
- 修改：`Api.ts`、`TaskManager.ts`、`ApiManager.ets`（report + heartbeat 两端点与封装）
- 修改：`common/src/main/ets/components/video/Player.ets`（心跳钩子、关键事件上报）
- 修改：`product/phone/src/main/ets/pages/Video.ets`（创建 PlayerView 处传 aid；番剧入口同理传 bangumiAid）
- 修改：`common/Index.ets`（导出 HistoryProgressService、LocalHistoryEntry）

- [ ] **步骤 1：本地存储**

`HistoryLocalStore`：Preferences 名 `'ohBiliLocalHistory'`，键=bvid，值=JSON 字符串。模型 `export class LocalHistoryEntry { cid: number = 0; progress: number = 0; ts: number = 0; }`。方法：`put(bvid: string, entry: LocalHistoryEntry): Promise<void>`、`get(bvid: string): Promise<LocalHistoryEntry | null>`（JSON.parse 后按字段拷入严格模型，解析失败返回 null）。

- [ ] **步骤 2：上报端点（探测降级）**

Api.ts 声明两端点（仿 deleteHistory :575 的 POST+csrf 形式）：
- `@POST("x/v2/history/report")`：`@Query` aid、cid、progress、realtime、csrf；
- `@POST("x/click-interface/web/heartbeat")`：web 官方播放器历史写入通道，参数按 bilibili-API-collect「历史记录-heartbeat」章节（注意 `playedTime` 驼峰）；若 Api.ts 装饰器不支持 JSON body，则在 TaskManager worker 内用 `@ohos.net.http` 直发 JSON（先例：TaskManager 现有直接 http 调用）。

ApiManager 封装（端点模式存 AppStorage `'ohBiliHistoryReportMode'`，默认 `'report'`）：

```
async reportHistoryProgress(bvid: string, aid: number, cid: number,
  progressSec: number, realtimeSec: number): Promise<void>
```

逻辑：未登录（`isOhBiliLoggedIn`）→ 仅写本地；mode='report' 失败码 -108/-352/-412 → mode='heartbeat' 重试，仍失败 → mode='local'；任何路径最后都 `HistoryLocalStore.put`（本地兜底数据总保留）。aid<=0 时不请求（由调用方保证）。

- [ ] **步骤 3：Player 心跳钩子**

PlayerView 新增 `private mAid: number = 0;`（Video.ets 创建 PlayerView 处传 `aid: this.vInfo.aid ?? 0`；番剧场景用现有 `bangumiAid`）、`private mCurSec: number = 0; private mLastReportSec: number = -1;`。
- `onTimeUpdate`（:1421-1433）内更新 `mCurSec = current`，且 `current - mLastReportSec >= 15` 时置 `mLastReportSec` 并调 `reportProgress(current, total)`。
- 新增 `private reportProgress(current: number, total: number): Promise<void>`：抑制规则——`current < 5` 直接返回；`total - current < 30` 按 `progress = total`（看完）；`mAid <= 0` 时先 `ApiManager.requestArchiveStat(this.bvid)` 取 `stat.aid` 回填（失败则本次放弃）；最后调 `reportHistoryProgress(...)`，`realtime` 取本次与上次上报间隔秒。
- 关键事件立即上报（复用 reportProgress，mCurSec 为准）：PAUSE 状态分支、页内跳转分支（:238-243，非后台时）、`releasePlayer()`、清晰度切换成功处、番剧切集处。

- [ ] **步骤 4：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/utils/HistoryLocalStore.ets common/src/main/ets/utils/HistoryProgressService.ets common/src/main/ets/network/ApiManager.ets common/src/main/ets/components/video/Player.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 5：模拟器验证（登录态）**

模拟器登录后：播放视频 >15s → App 内「历史记录」页出现该视频且进度一致（播放 1 分钟，历史显示约 1 分钟）；播放 <5s 退出 → 历史无该记录；播至片尾 → 进度为完整时长；退出页面瞬间再进历史 → 进度为退出时位置。未登录播放 → 无网络错误、无崩溃（本地记录生效由任务 8 验证）。

- [ ] **步骤 6：Commit**

```bash
git add common/src/main/ets/utils/HistoryLocalStore.ets common/src/main/ets/utils/HistoryProgressService.ets common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/src/main/ets/components/video/Player.ets common/Index.ets product/phone/src/main/ets/pages/Video.ets
git commit -m "feat(history): 播放进度 15s 心跳云端上报（端点探测降级）+本地记录"
```

### 任务 8：任意入口续播（③b）

**文件：**
- 修改：`Api.ts`、`TaskManager.ts`、`ApiManager.ets`（requestPlayerV2，wbi）
- 创建：`common/src/main/ets/model/response/PlayerV2Response.ts`（仅取 last_play_time/last_play_cid）
- 修改：`product/phone/src/main/ets/pages/Video.ets`（aboutToAppear 续播合成）
- 修改：`common/Index.ets`（导出）

- [ ] **步骤 1：player/wbi/v2 接口**

Api.ts 新增 `@GET("x/player/wbi/v2")`（wbi 签名，TaskManager 仿 playurl 的 WbiSigner 流程），`@Query('bvid')`、`@Query('cid')` → 模型仅声明 `last_play_time: number`、`last_play_cid: number`（响应其余字段忽略）。ApiManager 封装：

```
async requestLastPlay(bvid: string, cid: number):
  Promise<PlayerV2Info | null>
```

未登录或失败返回 null。

- [ ] **步骤 2：Video.ets 续播合成**

`aboutToAppear` 中（startAt==0 且 localPath=='' 时）：登录且 `vInfo.cid > 0` → `requestLastPlay`，若 `last_play_time > 5` 且（`last_play_cid == vInfo.cid` 或 `last_play_cid == 0`）→ `this.startAt = last_play_time` 并 toast「已从上次位置继续播放」；未登录或接口失败 → `HistoryLocalStore.get(bvid)`，`entry.progress > 5 && entry.cid == vInfo.cid` → 同样合成 startAt＋toast。历史页跳入的 startAt 优先（上述条件天然保证）。`cid == 0` 的入口跳过云端/本地续播（保守）。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/PlayerV2Response.ts product/phone/src/main/ets/pages/Video.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 4：模拟器验证**

登录态：播放视频 A 至 1 分钟退出 → 回首页从推荐卡片重新进入 A → 自动从约 1 分钟处续播并 toast；从相关推荐进入另一未看视频 → 从头播（无误触发）。未登录：同场景本地续播生效。历史页跳入：进度取历史页传值不冲突。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/PlayerV2Response.ts common/Index.ets product/phone/src/main/ets/pages/Video.ets
git commit -m "feat(history): 任意入口云端/本地续播（last_play_time 合成 startAt）"
```

### 任务 9：粉丝/关注列表页（④a）

**文件：**
- 修改：`Api.ts`、`TaskManager.ts`、`ApiManager.ets`（followers/followings）
- 创建：`common/src/main/ets/model/response/RelationListResponse.ts`（`RelationUser { mid, uname, face, sign, attribute }`、`total`）
- 创建：`product/phone/src/main/ets/pages/FollowList.ets`
- 修改：`product/phone/src/main/ets/pages/UserSpace.ets`（ProfileHeader 三列点击）
- 修改：`product/phone/src/main/resources/base/profile/main_pages.json`、`common/src/main/ets/utils/NavHelper.ets`（goFollowList）、`common/Index.ets`

- [ ] **步骤 1：接口**

Api.ts：`@GET("x/relation/followers")` 与 `@GET("x/relation/followings")`，`@Query('vmid')`、`@Query('pn')`、`@Query('ps')`（ps=30，与 requestMyFollowBangumi 一致）→ `Response<RelationListResponse>`。ApiManager 封装：

```
async requestFollowList(mid: number, type: string, pn: number):
  Promise<ApiResponse<RelationListResponse>>
```

`type`：'fans'=followers 端点、'follows'=followings 端点；cookie 必带（粉丝列表需登录）。

- [ ] **步骤 2：页面与路由**

`FollowList.ets`（@Entry，仿 UserSpace.ets 骨架）：路由参数 `{ mid: number, type: string }`；`OhNavBar`（标题「关注列表/粉丝列表」，isBack）；Loading/Error/Content 三态（Error 文案「加载失败或需要登录」）；List 条目＝Row（头像 40 圆形、Column（昵称 14 主色＋签名 11 灰 1 行截断）、Blank）；条目点击 `NavHelper.goUserSpace(item.mid)`；`onReachEnd` pn 分页加载（仿 loadMoreArchives，翻尽显示「没有更多了」）。
`main_pages.json` 加 `"pages/FollowList"`；NavHelper 加：

```
static goFollowList(mid: number, type: string): void
```

（复制设备门禁与 pushUrl 模式）。

UserSpace.ets ProfileHeader 三列（:211-244）：「关注」列 onClick → `goFollowList(mid, 'follows')`；「粉丝」列 → `goFollowList(mid, 'fans')`；「获赞」列不响应。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/RelationListResponse.ts common/src/main/ets/utils/NavHelper.ets product/phone/src/main/ets/pages/FollowList.ets product/phone/src/main/ets/pages/UserSpace.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 4：模拟器验证**

从任意用户主页（历史页/搜索/粉丝列表条目均可进入）点击「关注」「粉丝」数字列：列表页加载、标题正确、滚动分页、点头像进对应用户主页、返回正常；未登录时 Error 态不崩溃。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/RelationListResponse.ts common/src/main/ets/utils/NavHelper.ets common/Index.ets product/phone/src/main/ets/pages/FollowList.ets product/phone/src/main/ets/pages/UserSpace.ets product/phone/src/main/resources/base/profile/main_pages.json
git commit -m "feat(user): 粉丝/关注列表页（pn 分页、条目进主页）"
```

### 任务 10：私信会话页（④b）

**文件：**
- 修改：`Api.ts`、`TaskManager.ts`、`ApiManager.ets`（messages/msg send，wbi）
- 创建：`common/src/main/ets/model/response/ChatMessagesResponse.ts`（`ChatMessage { msg_key, sender_uid, receiver_id, msg_type, timestamp, content }`，content 为 JSON 字符串）
- 创建：`product/phone/src/main/ets/pages/Chat.ets`
- 修改：`main_pages.json`、`NavHelper.ets`（goChat）、`common/Index.ets`

- [ ] **步骤 1：接口（实现前对照 PiliPlus 源码与 bilibili-API-collect「私信」章节核对参数）**

Api.ts：
- `@GET("x/web-im/v1/wbi/v2/messages")`：`talker_id`、`session_type=1`、`size`（wbi 签名）→ `Response<ChatMessagesResponse>`；
- `@POST("x/web-im/v1/wbi/v2/msg/send")`：`sender_uid`、`receiver_id`、`receiver_type=1`、`msg_type=1`、`msg[content]`（JSON `{"content":"文本"}`）、`csrf`（wbi 签名）→ `Response<EmptyResponse>`。

ApiManager 封装：

```
async requestChatMessages(talkerId: number, size: number): Promise<ChatMessage[]>
async sendChatMsg(receiverId: number, text: string): Promise<boolean>
```

`sender_uid` 取 `Number(AppStorage.get<string>('ohBiliDedeUserId') ?? '0')`；发送失败（-352 风控/-101 未登录）返回 false。若 send 被风控，排查 `LoginHelper` cookie 是否含 buvid（ohBiliBuvid3/4 键已有，Splash.ets:105-106）。

- [ ] **步骤 2：页面与路由**

`Chat.ets`（@Entry）：参数 `{ mid: number, name: string }`；`OhNavBar`（标题 name，isBack）；消息 List（`@State msgs: ChatMessage[]`，进入拉 size=20，正序渲染）：气泡 Row——`sender_uid` 等于本机 mid → 右侧 `#fb7299` 白字圆角气泡，否则左侧白底灰字；显示文本＝`JSON.parse(content).content`（try/catch，非 JSON 原样）。底部输入行：`TextInput`＋「发送」按钮 → `sendChatMsg` 成功后重拉列表、清空输入、失败 toast「发送失败」。10s `setInterval` 轮询重拉最新（`aboutToDisappear` 清理）。下拉刷新可选（`Refresh` 包裹重拉）。
`main_pages.json` 加 `"pages/Chat"`；NavHelper 加 `static goChat(mid: number, name: string): void`（设备门禁同款）。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/ChatMessagesResponse.ts common/src/main/ets/utils/NavHelper.ets product/phone/src/main/ets/pages/Chat.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 4：模拟器验证（登录态）**

进入会话页：历史消息渲染（有历史私信账号时）；发送一条文本 → 成功上屏、无崩溃；对方回复由用户真机自测。未登录进入 → 不崩溃、发送失败 toast。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/response/ChatMessagesResponse.ts common/src/main/ets/utils/NavHelper.ets common/Index.ets product/phone/src/main/ets/pages/Chat.ets product/phone/src/main/resources/base/profile/main_pages.json
git commit -m "feat(im): 私信会话页（wbi messages 拉取+msg/send 发送+10s 轮询）"
```

### 任务 11：用户主页操作行＋投稿自动重试（④c）

**文件：**
- 修改：`Api.ts`、`TaskManager.ts`、`ApiManager.ets`（relation 状态查询）
- 修改：`product/phone/src/main/ets/pages/UserSpace.ets`（操作行、三列点击、自动重试）

- [ ] **步骤 1：关注状态查询**

Api.ts `@GET("x/relation")` `@Query('fid')` → 模型 `attribute` 字段（2=已关注、6=已拉黑）。ApiManager：

```
async requestRelationAttribute(fid: number): Promise<number>
```

未登录/失败返回 -1。

- [ ] **步骤 2：操作行**

UserSpace.ets `ProfileHeader` 下方新增操作行（登录时进页调 `requestRelationAttribute` 缓存 `@State relationAttr: number`）：
- 「+关注 / 已关注」按钮：仿 VideoRelated.ets:147-175 `onFollowClick`（未登录引导登录、22002 容错、-101 重新登录）；成功后刷新 relationAttr。
- 「私信」按钮 → `NavHelper.goChat(mid, profileName())`。
- 「拉黑 / 取消拉黑」按钮：relationAttr==6 显示「取消拉黑」；点击先 `AlertDialog` 二次确认 → `modifyUserRelation(mid, 6 或 7)`（ApiManager.ets:1316 现有接口，act 6=拉黑 7=取消），成功 toast＋刷新 relationAttr。

- [ ] **步骤 3：投稿失败自动重试**

- 新增 `@State arcRetrying: boolean = false`；`loadData` 中 arcResult 失败时不再直接置 `arcFailed`，改调 `retryArchivesWithBackoff(attempt: number)`：attempt>3 → `arcFailed = true` 结束；否则 `arcRetrying = true`，`setTimeout(500 * attempt * attempt)`（500/1000/2000ms… 递增）后重试 `requestSpaceArchives(mid, true)`，成功清 arcRetrying/arcFailed。刷新（refreshArchives）走重试链但 `isRefreshing` 正常复位。
- 投稿区 UI：`arcRetrying` 时显示 `LoadingProgress`；`arcFailed` 空态（:89-99）删除「重试」Button，改 Text「加载失败，下拉刷新重试」（下拉刷新现状保留 :111-153）。

- [ ] **步骤 4：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/network/ApiManager.ets product/phone/src/main/ets/pages/UserSpace.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 5：模拟器验证**

关注/取关切换生效（toast、按钮态）；私信按钮进入会话页；拉黑弹确认、成功 toast、按钮变「取消拉黑」、取消生效；断网进用户主页 → 投稿区自动重试 3 次（可见 LoadingProgress）后空态，恢复网络下拉刷新成功；三列点击与列表页无回归；正常网络无回归。

- [ ] **步骤 6：Commit**

```bash
git add common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets product/phone/src/main/ets/pages/UserSpace.ets
git commit -m "feat(user): 主页操作行（关注/私信/拉黑）+投稿失败自动重试"
```

### 任务 12：用户主页动态分栏（④d）

**文件：**
- 修改：`Api.ts`、`TaskManager.ts`、`ApiManager.ets`（feed/space，wbi）
- 修改：`common/src/main/ets/model/DataSourceManager.ets`（SpaceDynamicDataSource，仿 SpaceArcSource 的 get/delete by mid）
- 修改：`product/phone/src/main/ets/pages/UserSpace.ets`（SlideTabBar 分栏＋动态 TabContent）
- 修改：`common/Index.ets`

- [ ] **步骤 1：用户动态接口**

Api.ts `@GET("x/polymer/web-dynamic/v1/feed/space")`（wbi 签名）：`@Query('host_mid')`、`@Query('offset')`（游标，首页空串）→ 响应与现有动态 feed 同构，复用 requestDynamicFeed 所用的响应模型类（ApiManager.ets:636 现有链路）。TaskManager 仿 `requestDynamicFeed` 增加 host_mid 透传。ApiManager：

```
async requestSpaceDynamics(mid: number, offset: string, isRefresh: boolean):
  Promise<DynamicFeedResult>
```

（返回结构与 :636 requestDynamicFeed 相同，含 has_more/offset/items）。

- [ ] **步骤 2：UserSpace 分栏**

- DataSourceManager 新增 `SpaceDynamicDataSource`（数据源逻辑仿 `SpaceArcDataSource`，offset 游标分页状态存 ApiManager 侧或 Source 侧，与 requestDynamicFeed 的 DynamicDataSource 现有模式一致——实现时跟随 `getSpaceArcSource`/`getDynamicSource` 两者中更贴近的一种）。
- UserSpace.ets：`ProfileHeader`＋操作行之后插入 `SlideTabBar({ tabTitles: ['投稿', '动态'], currentIndex: $spaceTab, titleFontSize: 14 })`；`Tabs({ index: this.spaceTab })` `.barHeight(0)`：TabContent 0＝现有投稿 Refresh+网格整体移入；TabContent 1＝动态 List（LazyForEach SpaceDynamicDataSource、`DynamicItemView` 渲染、`onReachEnd` offset 续拉、首屏加载态/空态/失败自动重试与投稿一致）。切 tab 不销毁另一侧数据（Tabs 默认缓存）。

- [ ] **步骤 3：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/DataSourceManager.ets product/phone/src/main/ets/pages/UserSpace.ets` → 0 error；`devecocli build --modules phone tablet` → SUCCESS。

- [ ] **步骤 4：模拟器验证**

用户主页「投稿｜动态」蓝线滑动动画切换；动态列表加载、上拉分页、动态卡片点击进视频；切回投稿分栏数据保留、原功能不回退；无动态用户空态正常。

- [ ] **步骤 5：Commit**

```bash
git add common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/src/main/ets/model/DataSourceManager.ets common/Index.ets product/phone/src/main/ets/pages/UserSpace.ets
git commit -m "feat(user): 用户主页投稿/动态分栏（feed/space 游标分页）"
```

---

## 收尾

- [ ] **全量回归**：12 个任务完成后，按设计书「七、验收与回归」在模拟器执行 9 项全部验收点回归（部署 → 逐项验证 → 确认零崩溃），截图存 `.deveco-tmp/`。
- [ ] **真机交付**：通知用户真机（nova 14 Ultra）自测清单（云端历史与官方 App 互通、私信对方回复、粉丝列表等需真实账号场景）。
