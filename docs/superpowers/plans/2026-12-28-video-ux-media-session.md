# 图片预览 / 播控中心 / 弱网反馈 / 横屏面板 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 补齐图片全屏预览、AVSession 播控中心、弱网刷新与缓冲状态、自动清晰度标注，并把手机横屏设置面板改为右侧滑入。

**Architecture:** 图片预览复用现有 Gallery 页；播控中心在 PlayerView 的 AVSession 上补元数据/播放状态/控制命令（封面 PixelMap 下载解码）；弱网刷新在 VideoReply/VideoOverview 内补失败态与刷新入口，状态由页面 `@Link` 下传；缓冲状态用 LocalDashServer 字节统计 + NetworkKit + 现有 buffering 回调；横屏面板在 Player Stack 内自绘并复用现有设置 pane builders。全部 V1 状态管理。

**Tech Stack:** ArkTS API 26、@kit.AVSessionKit、@kit.ImageKit、@kit.NetworkKit(http/connection)、@ohos/pulltorefresh、现有 AvPlayer/LocalDashServer。

**Spec:** `docs/superpowers/specs/2026-12-28-video-ux-media-session-design.md`

## Global Constraints

- ArkTS 严格模式：禁止 any/unknown/裸对象字面量/解构/索引签名；对象字面量必须有显式类型上下文。
- 状态管理沿用 V1（@State/@Link/@Prop/@StorageLink/@Watch）。
- 验证命令：`"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts <改动 .ets 文件>`；基线 103 errors / 2958 warnings，不得新增。全部任务完成后运行 `... build --modules phone tablet`。
- 提交信息用中文 Conventional Commits；每个任务检查通过后提交。
- 图片预览依赖 Gallery，仅 phone 生效（既有 NavHelper 门禁）；右侧设置面板仅 phone 横屏生效，平板保持底部弹层。
- 缓冲网速/分段仅 DASH 代理链路有效；durl/本地播放隐藏对应行，不显示假数据。
- 版本 v0.10.0；CHANGE.md/README.md 单独 docs 提交。

## Review Focus

- 弱网首屏：断网进入视频时评论/推荐必须出现失败提示与重试入口，不能永久空白（Task 3 页面状态写入 + 组件空态渲染）。
- 播控中心状态：普通视频不得出现上一首/下一首按钮；播放队列建立/退出时按钮跟随；切歌/切集后标题、封面、时长必须更新（Task 2 的 `syncAVSessionPlaylistCommands` 与元数据刷新）。
- 横屏面板：不得满高遮挡、不得在竖屏/平板出现；旋转与返回键必须可关闭，遮罩必须拦截播放器手势（Task 6 的 `isPhoneLandscape` 门禁与 `onBackPress`）。
- 缓冲胶囊：正常播放不得常驻；错误重试遮罩不得重复挂胶囊；分段未知时隐藏分段行（Task 4 可见性与降级分支）。
- 自动档：`mCurrentQn <= 0` 时不得输出 `自动()`，必须回落 `自动`（Task 5 守卫）。

---

### Task 1: 评论与私信图片全屏预览

**Files:**
- Modify: `common/src/main/ets/components/video/ReplyItem.ets`（`PictureList`，约 50-66 行）
- Modify: `product/phone/src/main/ets/pages/Chat.ets`（`bubbleRow`，约 451-482 行）

**Interfaces:**
- Consumes: `NavHelper.goGallery(urls: string[], index: number): void`（已存在，phone 门禁）；`NavHelper` 已在 ReplyItem.ets 导入。
- Produces: 无新接口。

- [x] **Step 1: ReplyItem 图片绑定预览**

新增私有方法 `pictureUrls(): string[]`：优先 `item.content.pictures`，为空时用 `[item.content.picture as ReplyPicture]`，过滤 `img_src` 非空后返回。`PictureList` 的 `Image(...)` 增加：
```ts
.onClick(() => {
  NavHelper.goGallery(this.pictureUrls(), index);
})
```

- [x] **Step 2: Chat 图片绑定预览**

从 `@ohos/common` 导入 `NavHelper`；`bubbleRow` 两处图片消息（self/other）增加：
```ts
.onClick(() => {
  NavHelper.goGallery([this.chatImageUrl(msg)], 0);
})
```

- [x] **Step 3: 静态检查**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/ReplyItem.ets product/phone/src/main/ets/pages/Chat.ets`
Expected: 无新增 error/warning（与基线对比）。

- [x] **Step 4: 提交**

```bash
git add common/src/main/ets/components/video/ReplyItem.ets product/phone/src/main/ets/pages/Chat.ets
git commit -m "feat(reply): 评论与私信图片支持全屏预览"
```

---

### Task 2: AVSession 播控中心完善

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`（SwitchRequest/BangumiEpisodeRequest、PlayerView、AVSession 方法）
- Modify: `product/phone/src/main/ets/pages/Video.ets`（PlayerView 入参、SwitchRequest 构造）
- Modify: `product/tablet/src/main/ets/pages/Video.ets`（两处 PlayerView 入参）
- Modify: `product/phone/src/main/ets/pages/Bangumi.ets`（PlayerView 入参、BangumiEpisodeRequest 构造）

**Interfaces:**
- Consumes: `avSession`（已导入）、`IPlayer.seekTo(ms)`、`IPlayer.getDuration()`、`mSpeed`、`onTimeUpdate(currentMs, totalMs)`。
- Produces:
  - `SwitchRequest(bvid, cid, startAt, aid, title, cover, upName)`
  - `BangumiEpisodeRequest(epId, cid, aid, title, cover, upName)`
  - `PlayerView` 普通成员 `videoCover: string`、`videoUpName: string`
  - `private updateAVSessionMetadata(): void`、`private updateAVPlaybackState(playing: boolean): void`、`private syncAVSessionPlaylistCommands(): void`

- [x] **Step 1: 扩展请求快照并更新构造点**

`SwitchRequest` 增加 `public cover: string = ''`、`public upName: string = ''` 并扩展构造函数；`BangumiEpisodeRequest` 增加 `public title/cover/upName` 并扩展构造函数。更新：Player 内两个哨兵默认值、phone Video 的哨兵与 `switchToEntry` 构造（`data.pic`、`data.owner?.name`）、Bangumi 的哨兵与 `applyEpisode` 构造（`(mSeason?.title ?? '') + ' ' + (ep.long_title ?? ep.index_title ?? '')`、`ep.cover ?? mSeason?.cover ?? ''`、`mSeason?.title ?? ''`）。

- [x] **Step 2: PlayerView 元数据成员与切歌/切集更新**

新增 `private videoCover: string = ''`、`private videoUpName: string = ''`。`onSwitchVideoChanged` 设置三字段并调用 `updateAVSessionMetadata()`；`onBangumiEpChanged` 同样从 `req` 更新三字段并调用 `updateAVSessionMetadata()`。

- [x] **Step 3: 控制命令与元数据/状态上报**

`ensureAVSession` 创建后：
- 注册 `seek`（`time: number` → `seekTo(clamp)`）、`fastForward`/`rewind`（±15000ms 后 seek）。
- 调用 `syncAVSessionPlaylistCommands()`：`playlistActive` 为 true 时 `on('playNext'/'playPrevious')`，false 时 `off`；`playlistActive` 加 `@Watch` 调用该方法。
- `updateAVSessionMetadata`：`title`、`artist = videoUpName`、`duration = player.getDuration()`、`assetId = bvid + '_' + cid`（番剧 `'ep_' + epId`）、`mediaImage = mCoverPixelMap ?? undefined`。
- 新增 `loadCoverPixelMap(url: string)`：`http.createHttp().request(url, { expectDataType: http.HttpDataType.ARRAY_BUFFER })` → `image.createImageSource(buffer)` → `createPixelMap()`；按 URL 去重缓存，切歌/销毁时 `release()`，失败仅日志。
- `updateAVPlaybackState`：`state`、`speed: mSpeed`、`position: { elapsedTime: ms, updateTime: Date.now() }`、`bufferedTime: mCachedMs > 0 ? mCachedMs : undefined`（`mCachedMs` 在 Step 4 由 CACHED_DURATION 写入）。
- `onTimeUpdate` 回调内节流 1s 调 `updateAVPlaybackState(true)`；暂停/seek/切歌立即调用。
- `destroyAVSession`：`off` 各命令、释放 `mCoverPixelMap`、`session.destroy()`。
- 新增 import：`http`（@kit.NetworkKit）、`image`（@kit.ImageKit）。

- [x] **Step 4: 记录已缓冲毫秒**

缓冲回调 `CACHED_DURATION` 分支新增 `thisClass.mCachedMs = value;`（保留原百分比计算），`mCachedMs` 为 `private` 数值字段，切歌/起播时归零。

- [x] **Step 5: 页面传入元数据**

phone Video：`PlayerView` 增加 `videoCover: this.vInfo.pic ?? ''`、`videoUpName: this.vInfo.owner?.name ?? ''`。tablet Video 两处 `PlayerView`：`videoTitle: this.vInfo.title ?? ''`、`videoCover: this.vInfo.pic ?? ''`、`videoUpName: this.vInfo.owner?.name ?? ''`。Bangumi：`videoTitle/videoCover/videoUpName` 按当前集/季信息传入。

- [x] **Step 6: 静态检查**

Run: `check arkts` 覆盖上述 4 个文件。Expected: 无新增。

- [x] **Step 7: 提交**

```bash
git add common/src/main/ets/components/video/Player.ets product/phone/src/main/ets/pages/Video.ets product/tablet/src/main/ets/pages/Video.ets product/phone/src/main/ets/pages/Bangumi.ets
git commit -m "feat(player): 播控中心补封面/时长/进度与快进快退/切歌控制"
```

---

### Task 3: 弱网评论与推荐刷新

**Files:**
- Modify: `common/src/main/ets/components/video/VideoReply.ets`
- Modify: `common/src/main/ets/components/video/VideoOverview.ets`
- Modify: `product/phone/src/main/ets/pages/Video.ets`
- Modify: `product/tablet/src/main/ets/pages/Video.ets`

**Interfaces:**
- Consumes: 现有 `ApiManager.requestReply/requestRelated`、`DataSourceManager.getReplySource/getRelatedSource`、`PullToRefreshOpt`。
- Produces:
  - `VideoReply`：`@Link mReplyFailed: boolean`、`@Link mReplyLoaded: boolean`
  - `VideoOverview`：`@Link mRelatedFailed: boolean`、`@Link mRelatedLoaded: boolean`、`onReloadRelated: () => Promise<boolean>`

- [x] **Step 1: VideoReply 失败/空态与状态写入**

新增两个 `@Link` 状态。`onRefresh`/`onLoadMore`/`refreshReplies` 中：`cursor == null` 或 catch → `mReplyFailed = true`；成功 → `false`；请求结束后 `mReplyLoaded = true`。`build()` 的列表块外套 `Stack`：当 `DataSourceManager.getReplySource(this.vInfo.bvid).totalCount() == 0 && this.mReplyLoaded` 时居中显示 `Text(this.mReplyFailed ? '评论加载失败' : '暂无评论')` + 失败时 `Button('重试')`（onClick → `this.refreshReplies()`）；列表非空不渲染。

- [x] **Step 2: VideoOverview 推荐刷新与重试行**

新增两个 `@Link` 与 `onReloadRelated`。用 `PullToRefresh`（`data: $dataList`、`scroller: this.scroller`、`refreshOpt`、`customList` 内保留原 `List`+`LazyForEach`+`nestedScroll`、`onRefresh` → `this.onReloadRelated().then(() => '' as string)`、`customLoad: null`、`customRefresh: null`）包裹列表。List 末尾增加条件 `ListItem`：`mRelatedFailed || (mRelatedLoaded && DataSourceManager.getRelatedSource(bvid).totalCount() <= 2)` 时显示「推荐加载失败 / 暂无推荐」+「重新加载」按钮（onClick → 同 onRefresh 逻辑）。

- [x] **Step 3: phone Video 状态接线**

新增 `@State mReplyFailed/mReplyLoaded/mRelatedFailed/mRelatedLoaded`；`loadVideoData` 中 `requestReply` 的 then/catch 写入评论状态，`requestRelated` 改为 `.then((ok: boolean) => { mRelatedLoaded = true; mRelatedFailed = !ok; })`。传 `VideoReply({ ..., mReplyFailed: $mReplyFailed, mReplyLoaded: $mReplyLoaded })`；传 `VideoOverview({ ..., mRelatedFailed: $mRelatedFailed, mRelatedLoaded: $mRelatedLoaded, onReloadRelated: () => this.reloadRelated() })`。新增 `reloadRelated(): Promise<boolean>`：related 源 `setData([EmptyBaseVideo('VideoInfoView'), EmptyBaseVideo('VideoTopBar')])` 后 `requestRelated(bvid)` 并写状态返回。

- [x] **Step 4: tablet Video 状态接线**

同 Step 3（tablet 有两处 `VideoOverview`/`VideoReply` 挂载则各自传入；共享同一组页面状态）。

- [x] **Step 5: 静态检查**

Run: `check arkts` 覆盖 4 个文件。Expected: 无新增。

- [x] **Step 6: 提交**

```bash
git add common/src/main/ets/components/video/VideoReply.ets common/src/main/ets/components/video/VideoOverview.ets product/phone/src/main/ets/pages/Video.ets product/tablet/src/main/ets/pages/Video.ets
git commit -m "feat(video): 弱网下评论与相关推荐提供失败提示与重试"
```

---

### Task 4: 缓冲状态可视化（B 方案）

**Files:**
- Modify: `common/src/main/ets/player/LocalDashServer.ets`
- Modify: `common/src/main/ets/components/video/Player.ets`

**Interfaces:**
- Consumes: `SegmentStreamContext.totalBytes/startTime/firstByteTime`、headersReceive 的 `content-length`、`BufferingKind`、`connection`（@kit.NetworkKit）。
- Produces:
  - `LocalDashServer.getSpeedBps(): number`（近 2s 转发字节/秒，无流量 0）
  - `LocalDashServer.getSegmentPercent(): number`（活跃分段加权进度 0-100，无活跃分段 -1）
  - PlayerView `@State mNetAvailable/mBufferSpeedBps/mSegmentPercent/mBufferCardVisible`（`mCachedMs` 已在 Task 2 引入为 private 字段）

- [x] **Step 1: LocalDashServer 进程级统计**

新增私有静态：1s 滑桶（3 桶）字节计数与桶秒号、活跃分段表 `Map<number, {received: number, total: number}>`（用流对象 id 或递增 id 关联）。在 `onUpstreamData` 累加当前桶与该流 received；`headersReceive` 解析 `content-length` 写入 total；流结束/清理时移除。实现 `getSpeedBps()`（桶和/窗口秒数）与 `getSegmentPercent()`（∑received/∑total*100，total 全为 0 返回 -1）。

- [x] **Step 2: Player 网络监听与缓冲采集**

新增 import：`connection` from `@kit.NetworkKit`。`aboutToAppear`（或现有初始化入口）注册 `connection.on('netAvailable'/'netLost'/'netUnavailable')` 更新 `mNetAvailable`；`aboutToDisappear` `off`。缓冲中启动 1s ticker（`mBufferTicker`）：`mBufferSpeedBps = LocalDashServer.getSpeedBps()`、`mSegmentPercent = LocalDashServer.getSegmentPercent()`，无新增字节累计 `mStallTicks`，有流量归零；缓冲结束停 ticker。

- [x] **Step 3: 胶囊文案与状态卡**

现有缓冲胶囊（约 1162 行）改为状态文本（优先级）：断网 → `网络已断开，等待重连`；`mStallTicks >= 3` → `网络无响应，正在重连…`；否则 `缓冲中 {round(mBufferPercent)}%` + `mBufferSpeedBps > 0` 时追加 ` · {formatSpeed}/s`（formatSpeed：<1024 KB/s 显示 KB/s，否则 MB/s，一位小数）。胶囊加 `onClick` 切换 `mBufferCardVisible`。状态卡（玩家区内右下浮层，可关闭）：分段进度（`mSegmentPercent >= 0` 时显示进度条+百分比）、已缓冲百分比/时长（`mCachedMs`）、实时网速、连接状态；断网/无响应时显示「重试」按钮（复用 `retryFromError()`）。起播 loading 超过 5s（`mLoadSlow`）时在「网络较慢，请稍候」下追加同一状态行。

- [x] **Step 4: 静态检查**

Run: `check arkts common/src/main/ets/player/LocalDashServer.ets common/src/main/ets/components/video/Player.ets`
Expected: 无新增。

- [x] **Step 5: 提交**

```bash
git add common/src/main/ets/player/LocalDashServer.ets common/src/main/ets/components/video/Player.ets
git commit -m "feat(player): 缓冲状态卡显示分段进度/网速/连接状态"
```

---

### Task 5: 自动清晰度实际档位

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`（`qualityPillLabel`/`currentQualityDesc`，约 4330-4356 行）

**Interfaces:**
- Consumes: `mStoredQn`、`mCurrentQn`、`qualityDescAt(qn)`。
- Produces: `private shortQualityLabel(qn: number): string`

- [x] **Step 1: 抽出短标签并改自动档文案**

将现 token 提取逻辑抽为 `shortQualityLabel(qn)`。`qualityPillLabel()`：`mStoredQn <= 0` 时，`mCurrentQn > 0` 返回 `'自动(' + shortQualityLabel(mCurrentQn) + ')'`，否则返回 `'自动'`；锁定档分支改用 `shortQualityLabel`。`currentQualityDesc()`：自动档且 `mCurrentQn > 0` 返回 `'自动(' + qualityDescAt(mCurrentQn) + ')'`。

- [x] **Step 2: 静态检查**

Run: `check arkts common/src/main/ets/components/video/Player.ets`
Expected: 无新增。

- [x] **Step 3: 提交**

```bash
git add common/src/main/ets/components/video/Player.ets
git commit -m "feat(player): 自动清晰度显示实际档位"
```

---

### Task 6: 横屏右侧设置面板

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`
- Modify: `product/phone/src/main/ets/pages/Video.ets`（`onBackPress`）
- Modify: `product/phone/src/main/ets/pages/Bangumi.ets`（`onBackPress`）

**Interfaces:**
- Consumes: 现有 `menuPane/danmakuPane/qualityPane/subtitlePane/codecPane/speedPane`、`sheetTitle()`、`mWinW/mWinH`、`onSheetVisibleChanged`。
- Produces: AppStorage 键 `'playerSidePanelVisible'`（boolean）；`private isPhoneLandscape(): boolean`

- [x] **Step 1: 面板状态与开关方法**

新增 `@StorageLink('playerSidePanelVisible') mSidePanelVisible: boolean = false`、`private mSidePanelWidth: number = 320`。`isPhoneLandscape()`：`deviceInfo.deviceType === 'phone' && this.mWinW > this.mWinH`（补 `deviceInfo` import）。设置图标 onClick：`isPhoneLandscape()` → `mSidePanelVisible = true`、`mSheetMode = 'menu'`、`onSheetVisibleChanged(true)`；否则保持原 `mSheetVisible = true`。关闭方法：`mSidePanelVisible = false`、`mSheetMode = 'menu'`、`onSheetVisibleChanged(false)`。

- [x] **Step 2: 右侧面板 UI（复用 pane builders）**

Player Stack 顶层条件渲染（`if (this.mSidePanelVisible && this.isPhoneLandscape())`）：
- 遮罩：全屏半透明黑（`#66000000`），`onClick` 关闭。
- 面板：`.height('100%')`、`.width(Math.min(360, this.mWinW * 0.45))`、右对齐、`theme.surfaceElevated`、左侧圆角 16、`hitTestBehavior(HitTestMode.Default)`；`transition(TransitionEffect.translate({ x: 40 }).combine(TransitionEffect.OPACITY))` 或 `animateTo` 滑入；头部：子页返回箭头（`mSheetMode='menu'`）/ `sheetTitle()` / 关闭 X；`Scroll` 内复用各 pane。
- `.hitTestBehavior(HitTestMode.Block)` 阻止事件穿透。

- [x] **Step 3: 旋转与弹层互斥**

给 `mWinW` 加 `@Watch('onWindowSizeChangedForSettings')`：旋转到竖屏且面板打开 → 关闭面板；旋转到横屏且 `mSheetVisible` 为 true → `mSheetVisible = false`（避免系统 sheet 残留）。竖屏 `bindSheet` 保持原样（横屏不打开）。

- [x] **Step 4: 返回键关闭**

phone `Video.ets` 与 `Bangumi.ets` 的 `onBackPress()` 顶部：`if (AppStorage.get<boolean>('playerSidePanelVisible') === true) { AppStorage.setOrCreate('playerSidePanelVisible', false); return true; }`，其余逻辑不变。

- [x] **Step 5: 静态检查**

Run: `check arkts` 覆盖 3 个文件。Expected: 无新增。

- [x] **Step 6: 提交**

```bash
git add common/src/main/ets/components/video/Player.ets product/phone/src/main/ets/pages/Video.ets product/phone/src/main/ets/pages/Bangumi.ets
git commit -m "feat(player): 横屏设置面板改为右侧滑入"
```

---

### Task 7: 文档与整包构建

**Files:**
- Modify: `CHANGE.md`
- Modify: `README.md`

**Interfaces:**
- Consumes: 前 6 个任务。
- Produces: v0.10.0 文档条目。

- [x] **Step 1: 更新 CHANGE.md / README.md**

CHANGE.md 顶部新增 v0.10.0 小节（图片预览、播控中心、弱网刷新、缓冲状态、自动清晰度、横屏面板 6 条）；README.md 演进图版本行更新 v0.10.0 + 「← 当前版本」。

- [x] **Step 2: 整包构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: `Build completed successfully (exitCode=0)`。

- [x] **Step 3: 提交**

```bash
git add CHANGE.md README.md
git commit -m "docs: CHANGE/README 更新至 v0.10.0（图片预览/播控中心/弱网反馈/横屏面板）"
```

---

## Verification (device, after build)

真机 phone（nova 14 Ultra）按设计文档 Verification 节逐项走查；设备离线时后置。平板只回归编译与底部弹层。

---

## 交付后走查修复（2026-12-30）

- [x] **播控中心切页会话冲突（6600101）**
  - 现象：视频页内跳转（相关视频/换集）后，播控中心仍停留在旧视频，新页无会话。
  - 根因（hilog 实证）：新页 `createAVSession failed: 6600101`——旧页隐藏后未释放进程内唯一 AVSession。
  - 修复（`Player.ets`）：onPageHide「页内跳转」分支 `reportProgress` 后 `this.destroyAVSession()`；`createAVSession` 失败增加 800ms 一次性重试（`mSessionRetryTimer`，`releasePlayer` 中清理）；回旧页由 PLAY 分支 `ensureAVSession()` 幂等重建。
  - 待验证：跳转后播控中心元数据/进度/暂停命令、hilog 不再出现 6600101、Back 回旧页与退后台路径。
