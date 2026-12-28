# 播放体验与动态互动增强 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让播放具备弱网反馈/字幕/起播自愈，让动态互动可用，并统一播放页图标与分享文案。

**Architecture:** 播放器侧扩展 IPlayer 缓冲回调 + PlayerView 看门狗/字幕浮层；网络层新增字幕与动态点赞/评论接口；动态详情页复用 DynamicItemView 与 ReplyItemView。全部沿用现有 AvPlayer + LocalDashServer + taskPool/ApiManager 架构，V1 状态管理。

**Tech Stack:** ArkTS API 26、@kit.MediaKit(AvPlayer)、@ohos.net.http、taskPool、@ohos/retrofit、danmakuflamemaster。

**Spec:** `docs/superpowers/specs/2026-12-27-playback-ux-dynamic-detail-design.md`

## Global Constraints

- ArkTS 严格模式：禁止 any/unknown/裸对象字面量/解构/索引签名；对象字面量必须有显式类型上下文。
- 状态管理沿用 V1（@State/@Link/@Prop/@StorageLink），不引入 V2 装饰器。
- 网络请求走 `TaskManager`（taskPool）+ `ApiManager`（主线程聚合）；WBI 签名复用 `WbiSigner`。
- 每个任务完成后运行 `devecocli check arkts <改动 .ets 文件>`，全部任务完成后运行 `devecocli build --modules phone tablet`。
- 构建命令：`"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts <files>` 与 `... build --modules phone tablet`。
- 提交信息使用中文 Conventional Commits；只在任务完成且构建通过后提交。
- `common/Index.ets` 只在导出面变化时修改；新增页面仅注册 phone 的 `main_pages.json`。

## Review Focus

- 弱网/断网起播：15s 内必须出现提示或自动回退，不允许无限转圈；`fetchDurlPlay`/`getBangumiPlayUrl` 的网络异常必须收敛到重试遮罩。
- DASH 挂起：看门狗触发时仅回退一次 durl，回退失败显示重试遮罩，不能循环回退。
- 字幕：无字幕视频不得显示空浮层；切换视频/切清晰度不得串字幕；关闭字幕后 ticker 不再更新。
- 动态 19 位 id：评论写接口必须保持字符串下发，`Number(id_str)` 不得出现在代码中。
- 动态点赞：未登录引导登录；接口失败回滚计数与选中态；LazyForEach 复用不得丢失已赞状态。
- 图标染色：浅色/深色/三套皮肤下 7 个图标颜色一致，选中态用品牌色。

---

### Task 1: 播放加载看门狗与缓冲反馈（问题 1、6）

**Files:**
- Modify: `common/src/main/ets/player/IPlayerCallback.ets`
- Modify: `common/src/main/ets/player/IPlayer.ets`
- Modify: `common/src/main/ets/player/AvPlayer.ets`
- Modify: `common/src/main/ets/components/video/Player.ets`

**Interfaces:**
- Consumes: 现有 `IPlayStatus`、`IPlayer`、`AvPlayer`。
- Produces:
  - `export enum BufferingKind { START = 1, END = 2, PERCENT = 3, CACHED_DURATION = 4 }`
  - `export interface OnBufferingUpdateCallback { onBufferingUpdate(kind: BufferingKind, value: number): void }`
  - `IPlayer.setOnBufferingUpdateCallback(cb: OnBufferingUpdateCallback): void`

- [ ] **Step 1: 扩展 IPlayerCallback / IPlayer**

在 `IPlayerCallback.ets` 末尾新增 `BufferingKind` 与 `OnBufferingUpdateCallback`；在 `IPlayer.ets` 增加 `protected mOnBufferingUpdateCallback` 与 `setOnBufferingUpdateCallback`（写法与 `setOnTimeUpdateCallback` 同构）。

- [ ] **Step 2: AvPlayer 注册缓冲事件并修复静默失败**

`setAVPlayerCallback()` 中新增：
```ts
this.avPlayer.on('bufferingUpdate', (infoType: media.BufferingInfoType, value: number) => {
    if (this.isReleased || this.mOnBufferingUpdateCallback == undefined) {
        return;
    }
    this.mOnBufferingUpdateCallback.onBufferingUpdate(infoType as number, value);
})
```
`createAVPlayer().then(...)` 增加 `.catch((err: BusinessError) => { reject(err); })`；`prepare()` 的失败分支追加 `this.updateState(IPlayStatus.ERROR);`。

- [ ] **Step 3: PlayerView 增加缓冲状态与看门狗**

- 新增状态：`@State mBuffering: boolean = false`、`@State mBufferPercent: number = 0`、`@State mLoadSlow: boolean = false`；私有 `mLoadWatchdog: number = -1`、`mLoadSlowTimer: number = -1`。
- 新增 `startLoadWatchdog()`：`mLoadSlow` 5s 定时置 true；15s 定时调用 `onLoadTimeout()`。`clearLoadWatchdog()` 清理两个定时器并复位 `mLoadSlow`。
- `onLoadTimeout()`：`mErrorRetryVisible` 已显示则返回；`mDashActive && !mDashFallbackUsed` 时调用 `fallbackFromDashOnError()`，否则 `hideLoadIng()` + `mErrorRetryVisible = true` + toast `加载超时，请检查网络`。
- 在 `initPlay()` 开头 `startLoadWatchdog()`；`switchSourceResume()` 开头 `startLoadWatchdog()`；状态回调 `PREPARED/PLAY/ERROR/DONE` 分支调用 `clearLoadWatchdog()`。
- `initPlay()` 中注册 `player.setOnBufferingUpdateCallback`：START→`mBuffering=true`；END→`mBuffering=false`；PERCENT→`mBufferPercent=value`；CACHED_DURATION→`mBufferPercent = min(100, (getCurrentTime()+value)/getDuration()*100)`（duration>0 才计算）。PLAY/PAUSE/ERROR/DONE 时置 `mBuffering=false`。
- `fetchDurlPlay` 追加 `.catch`：`hideLoadIng()` + `mErrorRetryVisible = true` + 日志；`resp == null || resp.data == null` 且非充电专属时同样进入重试遮罩（不再静默 return）。
- `getBangumiPlayUrl` 追加 `.catch`：`hideLoadIng()` + `mErrorRetryVisible = true`。

- [ ] **Step 4: PlayerView loading/缓冲 UI**

- loading 遮罩改为 `LoadingProgress().width(36).height(36)` + `Text('加载中…')`，`mLoadSlow` 时追加 `Text('网络较慢，请稍候')`；保留 `hitTestBehavior(HitTestMode.Transparent)`。
- 新增缓冲胶囊（放在 loading 遮罩之后、控制视图之前）：
```ts
if (this.mBuffering && !this.loadingVisible && this.mState == IPlayStatus.PLAY) {
    Row({ space: 6 }) {
        LoadingProgress().width(18).height(18)
        Text('缓冲中 ' + Math.round(this.mBufferPercent) + '%').fontSize(12).fontColor('#FFFFFF')
    }
    .padding({ left: 10, right: 12, top: 6, bottom: 6 })
    .borderRadius(14)
    .backgroundColor(theme.playerControlBg)
    .hitTestBehavior(HitTestMode.Transparent)
}
```
- `PlayerControlView` 新增 `@Link bufferPercent: number`，构造处传 `bufferPercent: $mBufferPercent`。

- [ ] **Step 5: 进度条缓冲轨道**

`PlayerControlView` 进度行把 `Slider` 包进 `Stack()`：`Stack().layoutWeight(1).height(24)`，底层 `Progress({ value: 100, total: 100, type: ProgressType.Linear })` 用 `theme.divider`，中层 `Progress({ value: this.bufferPercent, total: 100, type: ProgressType.Linear })` 用 `'#B3FFFFFF'`，两层 `.width('100%').height(2)`；Slider 改为 `.width('100%')`、`.trackColor(Color.Transparent)`，其余交互不变。

- [ ] **Step 6: 校验**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/player/IPlayerCallback.ets common/src/main/ets/player/IPlayer.ets common/src/main/ets/player/AvPlayer.ets common/src/main/ets/components/video/Player.ets`
Expected: 0 ERROR。然后 `... build --modules phone tablet` 通过。

- [ ] **Step 7: Commit**

```bash
git add common/src/main/ets/player/IPlayerCallback.ets common/src/main/ets/player/IPlayer.ets common/src/main/ets/player/AvPlayer.ets common/src/main/ets/components/video/Player.ets
git commit -m "fix(player): 起播看门狗与缓冲进度反馈，修复弱网无限卡加载"
```

---

### Task 2: 字幕数据层（问题 2）

**Files:**
- Modify: `common/src/main/ets/model/response/PlayerV2Response.ts`
- Modify: `common/src/main/ets/network/TaskManager.ts`
- Modify: `common/src/main/ets/network/ApiManager.ets`
- Modify: `common/Index.ets`

**Interfaces:**
- Consumes: `TaskManager.requestPlayerV2(cookie, bvid, cid, wRid, wts)`、`WbiSigner.signParams`。
- Produces:
  - `export interface SubtitleItem { id?: number; lan?: string; lan_doc?: string; subtitle_url?: string; type?: number; ai_status?: number; ai_type?: number; id_str?: string }`
  - `export interface SubtitleCue { from: number; to: number; content: string }`
  - `export class SubtitleBodyResult { public success: boolean; public body: string }`
  - `ApiManager.requestPlayerSubtitles(bvid: string, cid: number): Promise<SubtitleItem[]>`
  - `ApiManager.requestSubtitleCues(url: string): Promise<SubtitleCue[]>`

- [ ] **Step 1: 扩展 PlayerV2Response 模型**

在 `PlayerV2Response.ts` 增加：
```ts
export interface SubtitleItem {
  id?: number
  lan?: string
  lan_doc?: string
  subtitle_url?: string
  type?: number
  ai_status?: number
  ai_type?: number
  id_str?: string
}

export interface SubtitleData {
  allow_submit?: boolean
  lan?: string
  subtitles?: SubtitleItem[]
}

export interface SubtitleBodyItem {
  from?: number
  to?: number
  content?: string
}

export interface SubtitleBody {
  body?: SubtitleBodyItem[]
}

export interface SubtitleCue {
  from: number
  to: number
  content: string
}

export class SubtitleBodyResult {
  public success: boolean = false;
  public body: string = '';
}
```
并把 `PlayerV2Data` 增加 `subtitle?: SubtitleData`。

- [ ] **Step 2: TaskManager 新增字幕 body 下载任务**

新增：
```ts
async requestSubtitleBody(url: string): Promise<SubtitleBodyResult> {
  var task = new taskPool.Task(requestSubtitleBodyTask, url);
  var response = await taskPool.execute(task) as SubtitleBodyResult;
  return response;
}
```
任务函数用 `http.createHttp().request(fullUrl, { method: GET, header: { 'User-Agent': ApiConstants.userAgent, 'Referer': ApiConstants.biliBase }, connectTimeout: 10000, readTimeout: 15000 })`；`url` 以 `//` 开头时补 `https:`；`responseCode` 200 时 `result.body = data as string`、`success=true`；彻底失败返回 `success=false`（不 throw）。

- [ ] **Step 3: ApiManager 新增字幕列表与字幕句解析**

新增 `requestPlayerSubtitles(bvid, cid)`：
- 未登录也请求（AI 字幕匿名可见）；`WbiSigner.signParams({ 'bvid': bvid, 'cid': cid.toString() })`；
- 复用 `requestLastPlay` 的 8s 超时竞速写法包住 sign + 请求；
- 成功返回 `response.result.data.subtitle?.subtitles ?? []`，异常/业务码非 0 返回 `[]`。

新增 `requestSubtitleCues(url)`：
- `TaskManager.requestSubtitleBody(url)` 成功（`success && body !== ''`）时 `JSON.parse(body) as SubtitleBody`，遍历 `body.body ?? []`，把 `from/to/content` 合法项（`to > from`、`content !== ''`）push 为 `SubtitleCue`，按 from 升序排序后返回；失败返回 `[]`。

- [ ] **Step 4: 导出模型**

`common/Index.ets` 的 PlayerV2 导出行追加 `SubtitleItem, SubtitleData, SubtitleCue, SubtitleBodyResult`。

- [ ] **Step 5: 校验**

Run: `check arkts common/src/main/ets/model/response/PlayerV2Response.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/Index.ets`
Expected: 0 ERROR。

- [ ] **Step 6: Commit**

```bash
git add common/src/main/ets/model/response/PlayerV2Response.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets common/Index.ets
git commit -m "feat(subtitle): 新增 player/v2 字幕列表与字幕文本解析接口"
```

---

### Task 3: 播放器字幕渲染与语言切换（问题 2）

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`

**Interfaces:**
- Consumes: Task 2 的 `SubtitleItem`/`SubtitleCue`/`ApiManager.requestPlayerSubtitles`/`requestSubtitleCues`。
- Produces: 无跨任务接口；AppStorage 键 `ohBiliSubtitleLang`（string，''=关闭，值=lan）。

- [ ] **Step 1: PlayerView 字幕状态与加载**

- import：`SubtitleItem, SubtitleCue` 从 `../../model/response/PlayerV2Response`。
- 新增状态：`@StorageLink('ohBiliSubtitleLang') @Watch('onSubtitleLangChanged') mSubtitleLang: string = ''`、`@State mSubtitleOptions: SubtitleItem[] = []`、`@State mSubtitleText: string = ''`；私有 `mSubtitleCues: SubtitleCue[] = []`、`mSubtitleCid: number = 0`、`mSubtitleTicker: number = -1`。
- `initPlay()`（非本地、非番剧、cid>0）调用 `loadSubtitles(cid)`；`loadSubtitles` 先 `mSubtitleCid = cid`，`ApiManager.requestPlayerSubtitles(this.bvid, cid)` 成功后保存选项并 `applySubtitleSelection()`。
- `applySubtitleSelection()`：`mSubtitleLang === ''` 时清空 cues/文本；否则在选项里找匹配 `lan`，找不到时按「zh/ai-zh 开头、优先 ai_type=0」选最佳中文字幕，仍没有则关闭并清空。
- `onSubtitleLangChanged()`：调用 `applySubtitleSelection()`（切换语言重新下载）。
- `aboutToDisappear/releasePlayer` 清理 `mSubtitleTicker`。

- [ ] **Step 2: 字幕句加载与 ticker**

- `applySubtitleSelection()` 命中条目后：`ApiManager.requestSubtitleCues(item.subtitle_url ?? '')`，回包校验 `mSubtitleCid === cid && mSubtitleLang === lan && !mDestroyed` 后保存 cues，并启动 ticker。
- `startSubtitleTicker()`：`setInterval(250)` 读取 `player.getCurrentTime()/1000`，二分/线性查找 `from <= t < to` 的 cue；变化时更新 `mSubtitleText`；未命中置 `''`；`mState != PLAY` 时不更新。
- 首次进入无 `ohBiliSubtitleLang` 键时：若无选项则不写；有选项则选中最佳中文字幕并写入该键（自动开启）；用户下次关闭写入 ''。

- [ ] **Step 3: 字幕浮层 UI**

在弹幕 Flex 之后、`PlayerControlView` 之前插入（Column 满高 + Blank 底对齐，避免 position 计算受父 Stack 居中对齐影响）：
```ts
if (this.mSubtitleText !== '') {
  Column() {
    Blank()
    Text(this.mSubtitleText)
      .fontSize(this.mIsFullScreen ? 18 : 15)
      .fontColor('#FFFFFF')
      .textShadow({ radius: 3, color: '#CC000000', offsetX: 0, offsetY: 1 })
      .maxLines(2)
      .textAlign(TextAlign.Center)
      .width('90%')
      .margin({ bottom: this.mIsShowCtl ? 104 : 36 })
  }
  .width('100%')
  .height('100%')
  .hitTestBehavior(HitTestMode.None)
}
```

- [ ] **Step 4: 控制栏字幕入口与选择面板**

- `PlayerControlView` 新增 `@Link mSubtitleOptions: SubtitleItem[]`、`@Link mSubtitleLang: string`、`onSwitchSubtitle: (lan: string) => void`。
- `menuPane()` 增加一行 `menuRow('字幕选择', this.subtitleLabel(), ...)`，点击 `mSheetMode = 'subtitle'`；`sheetTitle()` 增加 `'subtitle' → '字幕选择'`；`playerSettingsSheet()` 分支增加 `else if (this.mSheetMode === 'subtitle') { this.subtitlePane() }`。
- `subtitlePane()`：第一行「关闭」（`mSubtitleLang === ''` 打勾），随后 ForEach 选项显示 `lan_doc`（AI 字幕追加灰色「AI」角标），点击 `this.onSwitchSubtitle(lan)` 并收起弹层。
- `subtitleLabel()`：`mSubtitleLang === ''` → `'关闭'`；找到选项返回 `lan_doc`；否则 `'关闭'`。选项为空时值显示 `'本视频暂无字幕'`。
- PlayerView 构造 `PlayerControlView` 时传 `mSubtitleOptions`、`mSubtitleLang`、`onSwitchSubtitle: (lan) => { this.setSubtitleLang(lan); }`；`setSubtitleLang` 写 `AppStorage.setOrCreate('ohBiliSubtitleLang', lan)`（写入即触发 @Watch）。

- [ ] **Step 5: 校验**

Run: `check arkts common/src/main/ets/components/video/Player.ets`
Expected: 0 ERROR；`build --modules phone tablet` 通过。

- [ ] **Step 6: Commit**

```bash
git add common/src/main/ets/components/video/Player.ets
git commit -m "feat(subtitle): 播放器支持 CC/AI 字幕渲染与语言切换"
```

---

### Task 4: 动态评论与点赞接口层（问题 3）

**Files:**
- Modify: `common/src/main/ets/model/response/DynamicFeedResponse.ts`
- Modify: `common/src/main/ets/network/Api.ts`
- Modify: `common/src/main/ets/network/TaskManager.ts`
- Modify: `common/src/main/ets/network/ApiManager.ets`

**Interfaces:**
- Consumes: 现有 `requestReply`、`requestReplyAction/Add/Del`。
- Produces:
  - `ModuleStatCount.status?: number`
  - `ApiManager.requestDynamicReply(oid: string, next: number, sort: number): Promise<ReplyCursor>`
  - `ApiManager.requestDynamicLike(idStr: string, up: boolean): Promise<boolean>`
  - `requestReplyAction(oid: number | string, rpid: number, action: number, type: number = 1)`
  - `requestReplyDel(oid: number | string, rpid: number, type: number = 1)`
  - `requestReplyAdd(oid: number | string, root: number, parent: number, message: string, type: number = 1)`

- [ ] **Step 1: 模型补 status**

`ModuleStatCount` 增加 `status?: number`（1=已赞）。

- [ ] **Step 2: Api.ts 扩展**

- `replyAction/replyHate/replyAdd/replyDel` 的 `@Query('oid') oid: number` 改为 `oid: string`。
- 新增：
```ts
@POST("x/dynamic/feed/dyn/thumb")
@Headers({ 'User-Agent': ApiConstants.userAgent, 'Referer': ApiConstants.biliBase })
async dynamicLike(@Header('Cookie') cookie: string,
                  @Query('dyn_id_str') dynIdStr: string,
                  @Query('up') up: number,
                  @Query('csrf') csrf: string):
  Promise<Response<EmptyResponse>> {
  return <Response<EmptyResponse>>{}
}
```

- [ ] **Step 3: TaskManager 扩展**

- `requestReplyAction/Add/Del` 与对应 task 函数的 `oid` 改为 `string`（retrofit 参数已是 string）。
- 新增 `requestDynamicLike(cookie, dynIdStr, up, csrf)` + `dynamicLikeTask`（`resp.result` 空兜底，返回 `ApiResponse<EmptyResponse>`）。

- [ ] **Step 4: ApiManager 扩展**

- `requestReplyAction/Del/Add` 改为 `oid: number | string` + `type: number = 1`；内部 `let oidStr: string = typeof oid === 'number' ? oid.toString() : oid;` 后传给 TaskManager；`type` 透传（不再硬编码 1）。
- 新增 `requestDynamicReply(oid, next, sort)`：`return this.requestReply(oid, next, 11, sort)`。
- 新增 `requestDynamicLike(idStr, up)`：登录 cookie + csrf，`TaskManager.requestDynamicLike`；`response.result != null && response.result.code == 0` 返回 true，否则 false（不抛）。

- [ ] **Step 5: 校验**

Run: `check arkts common/src/main/ets/model/response/DynamicFeedResponse.ts common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets`
Expected: 0 ERROR（`VideoReply`/`ReplyDetail` 现有调用保持兼容）。

- [ ] **Step 6: Commit**

```bash
git add common/src/main/ets/model/response/DynamicFeedResponse.ts common/src/main/ets/network/Api.ts common/src/main/ets/network/TaskManager.ts common/src/main/ets/network/ApiManager.ets
git commit -m "feat(dynamic): 动态评论接口 type 参数化与动态点赞接口"
```

---

### Task 5: 播放页图标统一、分享格式与动态底栏互动（问题 3、4、5）

**Files:**
- Modify: `common/src/main/ets/utils/ResUtils.ets`
- Modify: `common/src/main/ets/components/video/VideoTopBar.ets`
- Modify: `common/src/main/ets/components/dynamic/DynamicItemView.ets`

**Interfaces:**
- Consumes: Task 4 的 `requestDynamicLike`；`theme`。
- Produces:
  - `ResUtils.tintMatrix(color: string): number[]`
  - `DynamicItemView` 可选回调 `onComment/onLike/onShare` 与 `@Prop detailMode: boolean`

- [ ] **Step 1: ResUtils 增加染色矩阵**

```ts
static tintMatrix(color: string): number[] {
  let hex: string = color.startsWith('#') ? color.substring(1) : color;
  if (hex.length !== 6) {
    return [1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0];
  }
  let r: number = Number.parseInt(hex.substring(0, 2), 16) / 255;
  let g: number = Number.parseInt(hex.substring(2, 4), 16) / 255;
  let b: number = Number.parseInt(hex.substring(4, 6), 16) / 255;
  return [0,0,0,0,r, 0,0,0,0,g, 0,0,0,0,b, 0,0,0,1,0];
}
```

- [ ] **Step 2: VideoTopBar 图标统一与分享格式**

- 7 个 `Image(...)` 统一加 `.colorFilter(ResUtils.tintMatrix(选中 ? theme.brandPrimary : theme.textPrimary))`；删除稍后再看图标上的 `.fillColor(...)`。
- `onShareClick()` 改为：
```ts
let link: string = 'https://www.bilibili.com/video/' + this.vInfo.bvid;
let title: string = this.vInfo.title ?? '';
let text: string = title !== '' ? '【' + title + '】' + link : link;
```
其余粘贴板逻辑不变，toast 改为 `分享文案已复制`。

- [ ] **Step 3: DynamicItemView 扩展状态与回调**

- import `router from '@ohos.router'` 与 `ApiManager`；新增 `@Prop detailMode: boolean = false`；回调默认空实现：`onComment: (item: DynamicItem) => void`、`onLike: (item: DynamicItem) => void`、`onShare: (item: DynamicItem) => void`。
- 新增 `@State mLiked: boolean`、`@State mLikeCount: number`，`aboutToAppear` 从 `module_stat.like.status === 1`、`count ?? 0` 初始化。
- `StatBar()` 三个条目加 `.onClick`：转发 → `onShare(item)`；评论 → `onComment(item)`；点赞 → `toggleLike()`。
- `toggleLike()`：未登录 `NavHelper.goLogin()`；否则乐观更新 `mLiked/mLikeCount` 并写回 `item.modules.module_stat.like`，`ApiManager.requestDynamicLike(id, !wasLiked)` 失败时回滚并 toast。
- `build()` 中把 `this.ContentBody()` 包进 `Column().width('100%').onClick(...)`（`detailMode` 为 false 时 `router.pushUrl({ url: 'pages/DynamicDetail', params: { dynamic: this.item } })`）；作者栏与视频卡/图片自身点击优先级更高，保持不变。
- 新增 `share()`：作者名 + 摘要（`desc.text` → `opus.title/summary` → `archive.title` → `article.title` → `pgc/ugc_season/live.title`，>40 字截断）+ `https://t.bilibili.com/{id_str}`；写剪贴板并 toast。

- [ ] **Step 4: 校验**

Run: `check arkts common/src/main/ets/utils/ResUtils.ets common/src/main/ets/components/video/VideoTopBar.ets common/src/main/ets/components/dynamic/DynamicItemView.ets`
Expected: 0 ERROR。

- [ ] **Step 5: Commit**

```bash
git add common/src/main/ets/utils/ResUtils.ets common/src/main/ets/components/video/VideoTopBar.ets common/src/main/ets/components/dynamic/DynamicItemView.ets
git commit -m "feat(dynamic): 动态底栏评论/点赞/分享可用，统一播放页图标与分享格式"
```

---

### Task 6: 动态详情页（问题 3）

**Files:**
- Create: `product/phone/src/main/ets/pages/DynamicDetail.ets`
- Modify: `product/phone/src/main/resources/base/profile/main_pages.json`
- Modify: `common/Index.ets`（如需导出新模型/组件）

**Interfaces:**
- Consumes: `DynamicItem`、`DynamicItemView`、`ReplyItemView`、`ApiManager.requestDynamicReply/requestReplyAdd/requestReplyAction/requestReplyDel`、`DataSourceManager.getReplySource`、`NavHelper`、`SpatialLayout`、`theme`。
- Produces: 路由 `pages/DynamicDetail`，参数 `{ dynamic: DynamicItem }`。

- [ ] **Step 1: 创建页面骨架**

`@Entry @Component struct DynamicDetail`，`private dynamic: DynamicItem = router.getParams()['dynamic']`；`Navigation(new NavPathStack())` + `OhPageTitle({ title: '动态详情', isBack: true })` 结构对齐 `WatchLater.ets`。

- [ ] **Step 2: 动态内容 + 评论列表**

- 新增状态：`@State next: number = 0`、`@State isEnd: boolean = false`、`@State isLoading: boolean = false`、`@State replyTarget: ReplyItem | null = null`、`@State inputText: string = ''`、`@State isSending: boolean = false`。
- `List` 第一个 `ListItem` 放 `DynamicItemView({ item: this.dynamic, detailMode: true })` + `Text('评论 ' + this.replyCountText())`（计数取 `module_stat.comment.count ?? 0`）。
- 后续 `LazyForEach(DataSourceManager.getReplySource(this.oid()), (item: ReplyItem) => ListItem { ReplyItemView({ item: item, onAction: ..., onReply: ..., onShare: ..., onDelete: ... }) }, item => item.rpid.toString())`。
- `onReachEnd` 加载下一页：`next = cursor?.next ?? 0`，`isEnd = cursor?.is_end ?? true`；加载中/结束占位。
- 首屏 `aboutToAppear` 调 `loadReplies(0)`。

- [ ] **Step 3: 评论输入与操作**

- 底部输入栏（复用 VideoReply 的 TextInput + 发送样式）：`ApiManager.requestReplyAdd(this.oid(), 0, 0, text, 11)` 成功后清空并重新加载第一页。
- `onAction`: `requestReplyAction(this.oid(), item.rpid, action, 11)` + 本地计数/action 更新。
- `onReply`: 设置 `replyTarget`，发送时 `root=replyTarget.rpid`。
- `onDelete`: 仅 `item.mid == 当前用户 mid` 时显示，走 `requestReplyDel(oid, rpid, 11)` 后从数据源删除。
- `onShare`: 复制 `【评论】内容 https://t.bilibili.com/{id}`。
- `oid()` 返回 `this.dynamic.id_str`（字符串，禁止 Number 转换）。

- [ ] **Step 4: 注册路由**

`product/phone/src/main/resources/base/profile/main_pages.json` 的 `src` 数组追加 `"pages/DynamicDetail"`。

- [ ] **Step 5: 校验**

Run: `check arkts product/phone/src/main/ets/pages/DynamicDetail.ets`
Expected: 0 ERROR；`build --modules phone tablet` 通过。

- [ ] **Step 6: Commit**

```bash
git add product/phone/src/main/ets/pages/DynamicDetail.ets product/phone/src/main/resources/base/profile/main_pages.json common/Index.ets
git commit -m "feat(dynamic): 新增动态详情页与评论互动"
```

---

### Task 7: 全量验证与文档同步

**Files:**
- Modify: `CHANGE.md`
- Modify: `README.md`

- [ ] **Step 1: 全量构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: BUILD SUCCESSFUL。

- [ ] **Step 2: 真机验证**

按设计文档 Verification 第 2-6 条在 nova 14 Ultra 上逐项验证；弱网可用 `devecocli device network-sim` 或开关飞行模式复现；关注日志中看门狗是否在 15s 触发并回退 durl。

- [ ] **Step 3: 文档更新**

`CHANGE.md` 顶部新增版本小节（播放加载反馈/字幕/动态详情/图标与分享），`README.md` 演进图版本行同步；版本号沿用 CHANGE.md 约定。

- [ ] **Step 4: Commit**

```bash
git add CHANGE.md README.md
git commit -m "docs: CHANGE/README 更新至 v0.9.0（播放体验与动态互动）"
```


---

### Task 8: 补齐 playurl 超时与动态详情下拉刷新（评审补充）

**Files:**
- Modify: `common/src/main/ets/network/ApiManager.ets`
- Modify: `common/src/main/ets/components/video/Player.ets`
- Modify: `product/phone/src/main/ets/pages/DynamicDetail.ets`

**Interfaces:**
- Consumes: 现有 `ApiManager.requestPlayUrl/requestBangumiPlayUrl/requestPlayUrlWbiDashDetail`、`DynamicDetail.loadReplies`。
- Produces: 12s playurl 超时竞速（DASH/bangumi/durl 三链路）；动态详情评论列表下拉刷新。

**Why:** 设计文档承诺「requestPlayUrl 系列用 12s 超时竞速」与「评论列表分页加载/下拉刷新」，Task 1/6 未覆盖；taskPool 可能永不 settle（`requestLastPlay` 注释已记录），当前 durl/bangumi 请求挂起时仍会无限 loading。

- [ ] **Step 1: ApiManager 增加超时竞速**

新增私有静态方法：
```ts
private static raceTimeout<T>(work: Promise<T>, fallback: T, ms: number): Promise<T> {
  let timeout: Promise<T> = new Promise<T>((resolve) => {
    setTimeout(() => resolve(fallback), ms);
  });
  return Promise.race([work, timeout]);
}
```
- `requestPlayUrlWbiDashDetail`：把现有实现改名为私有 `fetchPlayUrlWbiDashDetail`，公开方法返回 `ApiManager.raceTimeout(this.fetchPlayUrlWbiDashDetail(bvid, cid, qn), failResult, 12000)`（failResult 每次新建）。
- `requestBangumiPlayUrl`：返回 `ApiManager.raceTimeout(TaskManager...requestBangumiPlayUrl(...), new ApiResponse<PlayUrlResponse>(undefined, -1, 'playurl timeout'), 12000)`。

- [ ] **Step 2: Player durl 链路超时**

新增：
```ts
private requestDurlTimed(bvid: string, cid: number, qn?: number): Promise<PlayUrlResponse | null> {
  let work: Promise<PlayUrlResponse | null> = ApiManager.getInstance().requestPlayUrl(bvid, cid, qn);
  return ApiManager 暴露的 raceTimeout（或本地同构实现，避免扩大 ApiManager 公开面）;
}
```
替换 `fetchDurlPlay`、`switchQuality`（durl 分支）、`fallbackFromDashOnError` 中的 `ApiManager...requestPlayUrl` 调用；`null` 结果按各自现有失败分支处理（hideLoadIng + toast/重试遮罩）。

- [ ] **Step 3: 动态详情下拉刷新**

`DynamicDetail` 的 List 外层包 `Refresh({ refreshing: $$this.isRefreshing })`，`onRefreshing` → `this.loadReplies(0)`；新增 `@State isRefreshing: boolean = false`，`loadReplies` 的完成回调（成功/失败）置 false。

- [ ] **Step 4: 校验**

`check arkts` 三个文件（零新增消息）+ `build --modules phone tablet` 通过。

- [ ] **Step 5: Commit**

```bash
git add common/src/main/ets/network/ApiManager.ets common/src/main/ets/components/video/Player.ets product/phone/src/main/ets/pages/DynamicDetail.ets
git commit -m "fix(player): playurl 12s 超时竞速；动态评论支持下拉刷新"
```
