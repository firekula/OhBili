# 图片预览 / 播控中心 / 弱网反馈 / 横屏设置面板 设计文档

**Created**: 2026-12-28
**Status**: Approved（2026-12-28）
**Input**: 用户反馈 6 项体验问题（评论图片不能看大图、播控中心信息与控制缺失、弱网评论/推荐无法刷新、弱网缓冲无状态、自动清晰度不显示实际档位、横屏弹幕设置挡住全屏）

## Overview

本批次覆盖 6 个相对独立但同属「观看与内容互动」的体验点：图片全屏预览补全、AVSession 播控中心完善、弱网失败态与刷新入口、缓冲状态可视化（用户选 B 方案）、自动清晰度标注、横屏右侧设置面板（用户指定右侧横向弹出）。

## Intent / Why

- 图片类内容（评论图、私信图、动态图）是重要信息载体，现行只有动态图可点开，其余点按无响应，用户需要能查看原图。
- 播控中心（系统媒体控制，含锁屏/控制中心）目前只显示标题和播放/暂停，缺封面、时长、进度与上一首/下一首/快进快退，后台控制体验不完整。
- 弱网下视频能播但评论/推荐静默失败，且没有刷新入口，用户只能退出重进。
- 弱网缓冲时只有加载圈与百分比，缺连接状态、下载速度与分段进度，用户无法判断是「在下载」还是「已断网」。
- 自动清晰度只显示「自动」，用户看不到实际生效档位。
- 横屏时底部设置面板（固定 400vp）几乎占满窗口高度（横屏窗口高约 424vp），需要改为右侧横向面板。

## Goals

1. 评论（含楼中楼、动态详情评论区共用组件）与私信图片可点开全屏预览；动态图片保持可用。
2. 播控中心展示封面、标题、总时长、实时进度；支持播放/暂停/停止、快进 15s、快退 15s、seek；有播放队列时支持上一首/下一首。
3. 评论与相关推荐在失败/空数据时提供明确提示与重试入口；评论保留并修复下拉刷新；相关推荐支持下拉刷新。
4. 缓冲时展示状态（下载中/重连中/无法连接）、缓冲百分比、实时网速、当前分段进度；错误时可一键重试。
5. 自动清晰度显示为 `自动(480p)` 形式（实际档位动态取当前 qn）。
6. 横屏设置入口改为右侧滑入面板，面板宽度受限、不遮挡全屏；竖屏保持现有底部弹层。

## Non-Goals

- 不实现图片双指缩放/保存到相册（Gallery 现有能力不变）。
- 不为 durl 直连链路伪造网速/分段进度（无代理统计时降级隐藏）。
- 不新增权限；不改变平板端 Gallery 的 phone-only 门禁。
- 不做弹幕设置项本身的增删（仅更换横屏承载形态）。

## Constraints

- ArkTS API 26 严格模式；沿用 V1 状态管理（@State/@Prop/@Link/@StorageLink/@Watch）。
- 仅修改现有文件为主；新增少量组件/工具需与现有风格一致。
- 真机 nova 14 Ultra 验证；当前设备可能离线，UI 复测后置。
- `Gallery` 页与 `NavHelper.goGallery` 仅 phone 生效（既有设计），tablet 点击图片保持静默。

## Approaches

### 1) 缓冲状态与网速（用户已选 B：完整）

- **A. 轻量文案**：胶囊只加状态词与百分比。
- **B. 完整状态卡（选用）**：胶囊常显「状态 + 百分比 + 网速」，点按展开详情卡（分段进度、已缓冲时长、实时网速、连接状态、重试入口）；起播 loading >5s 同样显示状态行。
- **C. 仅连接状态**：无网速/进度。
- 数据可行性：DASH 分段经 `LocalDashServer` 代理，已有每段 `totalBytes` 与时间戳（LocalDashServer.ets:58-63），headersReceive 已解析 `content-length`（LocalDashServer.ets:633-639）；扩展为进程级滑动窗口统计即可得到网速与分段进度。连接状态用 `@kit.NetworkKit` 监听。

### 2) 横屏设置面板（用户指定右侧横向弹出）

- **A. 系统侧边半模态**（`bindSheet` + `preferType: SheetType.SIDE`，API 20+）：改动小，但侧边弹窗不支持自定义高度（文档明确），手机横屏宽度/行为不可控，内容复用受限。
- **B. 自绘右侧滑入面板（选用）**：在 Player Stack 顶层条件渲染，宽度 `min(360vp, 45%窗口宽)`、满高、滑入动画、遮罩点击关闭；直接复用现有 `menuPane/danmakuPane/qualityPane/subtitlePane/codecPane/speedPane` 构建器。行为完全可控，竖屏仍用现有底部弹层。
- **C. 降低底部弹层高度**：用户已否决。

### 3) 弱网刷新

- **A. 全页下拉刷新**：与播放器/页签手势冲突，改动大。
- **B. 分区处理（选用）**：评论区保留 PullToRefresh 并补失败/空态重试；相关推荐列表用 PullToRefresh 包裹并以尾部重试行兜底。请求失败都有明确原因提示。

## Design

### 1. 图片全屏预览

- `common/src/main/ets/components/video/ReplyItem.ets`（`ReplyItemView.PictureList`）：
  - 图片增加 `.onClick`：收集当前评论 `content.pictures`（或单图 `content.picture`）中非空 `img_src` 组成 `string[]`，调用 `NavHelper.goGallery(urls, index)`。
  - 覆盖视频评论、楼中楼（ReplyDetail 复用该组件）、动态详情评论区（DynamicDetail 复用 ReplyItemView）。
- `product/phone/src/main/ets/pages/Chat.ets`（`bubbleRow`）：
  - 图片消息（`chatImageUrl(msg).length > 0`）增加 `.onClick` → `NavHelper.goGallery([url], 0)`。
- 动态图片已由 `DynamicDrawGrid` 调 `NavHelper.goGallery`（DynamicDrawGrid.ets:62-75），验收确认即可。

### 2. AVSession 播控中心完善（Player.ets）

- 新增 `PlayerView` props：`videoCover: string = ''`、`videoUpName: string = ''`（普通 private 成员，父页初始化；切歌走 SwitchRequest）。
- `SwitchRequest` 增加 `cover: string`、`upName: string` 字段并更新全部构造点（Video.ets 的 switchToEntry 等）。
- `BangumiEpisodeRequest` 同样增加 `title: string`、`cover: string`、`upName: string` 字段；`onBangumiEpChanged` 更新 `videoTitle`/`videoCover`/`videoUpName` 并调用 `updateAVSessionMetadata()`（否则连播始终显示第一集标题/封面）。
- `product/phone/src/main/ets/pages/Video.ets`：PlayerView 传 `videoCover: this.vInfo.pic`、`videoUpName: this.vInfo.owner.name`。
- `product/phone/src/main/ets/pages/Bangumi.ets`：PlayerView 补 `videoTitle = mSeason.title + ' ' + (ep.long_title ?? ep.index_title)`、`videoCover = ep.cover ?? mSeason.cover`、`videoUpName = mSeason.title`（当前完全未传标题，播控中心显示空）；切集时同步填 BangumiEpisodeRequest 三字段。
- 平板 `product/tablet/.../Video.ets`：PlayerView 同样补 title/cover/UP 名（当前未传），保证播控中心在平板也完整。
- `updateAVSessionMetadata`：
  - `title`、`artist = videoUpName`、`duration = player.getDuration()`、`assetId = bvid + '_' + cid`（番剧用 epId）。
  - `mediaImage`：异步下载封面 → `image.createImageSource(buffer)` → `createPixelMap()`；按 URL 去重缓存，切歌/销毁时 `pixelMap.release()`；失败静默（不带封面）。
- 控制命令（注册即声明支持）：
  - 已有 `play/pause/stop`。
  - 新增 `seek`（time ms）→ `player.seekTo(clamp(time, 0, duration))`。
  - 新增 `fastForward`/`rewind` → ±15000ms 后 seek。
  - `playNext`/`playPrevious` 仅在 `playlistActive` 时注册（`@Watch` 同步 on/off），无用队列时不显示。
- `updateAVPlaybackState`：`state`、`speed = mSpeed`、`position = { elapsedTime: ms, updateTime: Date.now() }`、`bufferedTime = 已缓冲毫秒`（CACHED_DURATION 回调值，缺失不填）。
  - 位置推送节流 1s（`onTimeUpdate` 回调内），seek/暂停/切歌时立即推送。
- `destroyAVSession`：`off` 全部命令、释放封面 PixelMap、`session.destroy()`。

### 3. 弱网刷新（评论 + 相关推荐）

- 职责划分：首屏请求仍由页面发起（`Video.ets` phone/tablet 的 `loadVideoData` 已有 `requestReply`/`requestRelated`，并影响 tab 计数与端屏推荐），页面把加载结果状态以 `@Link` 传入子组件；子组件内部的刷新/加载更多自行维护同一状态。
- `common/src/main/ets/components/video/VideoReply.ets`：
  - 新增 `@Link mReplyFailed: boolean`、`@Link mReplyLoaded: boolean`（页面 `aboutToAppear/loadVideoData` 初始化，首屏请求完成/失败后由页面写入）。
  - `onRefresh`/`onLoadMore`/`refreshReplies`：`cursor == null` 或 catch → `mReplyFailed = true`；成功置 false；请求结束后 `mReplyLoaded = true`。
  - 列表区外层 `Stack`：当 `DataSourceManager.getReplySource(bvid).totalCount() == 0` 时，显示居中状态块：「评论加载失败 / 暂无评论」+「重试」按钮（点击走 `refreshReplies()`）；列表非空时不显示。保留下拉刷新。
- `common/src/main/ets/components/video/VideoOverview.ets`（相关推荐，`List` 现状）：
  - 新增 `@Link mRelatedFailed: boolean`、`@Link mRelatedLoaded: boolean`（页面首屏 `requestRelated` 完成后写入）与 `onReloadRelated: () => Promise<boolean>` 回调（页面实现：related 源重置为两个占位项 → `requestRelated(bvid)`）。
  - 用 `PullToRefresh`（`@ohos/pulltorefresh`，与 VideoReply 同用法）包裹列表，`onRefresh` 调 `onReloadRelated()` 并按返回值更新状态。
  - 列表尾部（或空态）渲染重试行：「推荐加载失败 / 暂无推荐」+「重新加载」，点击重走刷新。
  - 保留 `nestedScroll` 与现有 ListItem 排版；端屏推荐（Player.loadReplayRelated）读取同一数据源，行为不变。

### 4. 缓冲状态可视化（B 方案）

- 数据模型（Player.ets 内）：
  - `@State mBufferStatusText: string`、`@State mBufferSpeedBps: number`、`@State mSegmentPercent: number`（-1=未知）、`@State mCachedMs: number`、`@State mNetAvailable: boolean`、`@State mBufferCardVisible: boolean`。
- 数据采集：
  - `common/src/main/ets/player/LocalDashServer.ets` 增加进程级统计：3 个 1s 滑窗桶累计转发字节 → `getSpeedBps()`；活跃分段 `receivedBytes/contentLength` 求加权进度 → `getSegmentPercent()`；无活跃分段返回 -1。
  - NetworkKit：`connection.on('netAvailable'/'netLost'/'netUnavailable')` 维护 `mNetAvailable`（aboutToAppear 注册，aboutToDisappear 注销）。
  - 现有 `BufferingKind.PERCENT/CACHED_DURATION` 继续维护百分比与已缓冲毫秒。
- 状态判定（优先级从高到低，仅在缓冲胶囊/状态卡可见时生效）：
  1. 网络断开 → `网络已断开，等待重连`。
  2. 缓冲中且 3s 无新增字节 → `网络无响应，正在重连…`。
  3. 缓冲中且有流量 → `缓冲中 {percent}% · {speed}/s`。
  4. 无代理统计（durl/回退）→ `缓冲中 {percent}%`（隐藏网速/分段行）。
- 可见性：缓冲胶囊仅当 `mBuffering && !loadingVisible` 时显示（与现状一致）；正常播放中即使断网也不强制显示胶囊（避免常驻干扰）。错误重试遮罩保留其自身提示与重试按钮，不重复挂胶囊。
- UI：
  - 现有缓冲胶囊（Player.ets:1162-1166）改为显示状态文案 + 网速；点击展开/收起状态卡。
  - 状态卡（玩家区内浮层，右下角、可手动关闭）：分段下载进度（进度条+百分比）、已缓冲百分比与时长、实时网速、连接状态；失败态加「重试」按钮（复用 `retryFromError`）。
  - 起播 loading 遮罩超过 5s（`mLoadSlow`）时，在「网络较慢」文案下追加同一状态行（连接状态 + 网速）。
  - 缓冲中 1s ticker 刷新网速/分段；结束停止。
- 兼容：游标/分段信息缺失时对应行隐藏，不展示假数据。

### 5. 自动清晰度标注

- `PlayerControlView.qualityPillLabel()`：`mStoredQn <= 0` 时，若 `mCurrentQn > 0` → `自动(` + 现有短标签提取(`mCurrentQn`) + `)`；否则 `自动`。
- `currentQualityDesc()`（菜单行）：自动档同样追加实际档位，格式 `自动(高清 1080P)`。
- 短标签继续复用现有 token 规则（优先含数字/`HDR`/`杜比视界`）。

### 6. 横屏右侧设置面板

- 判定：`deviceInfo.deviceType === 'phone' && mWinW > mWinH`（phone 横屏）。竖屏与平板完全保持现状（bindSheet，height 400；平板横屏是常态，不替换为侧面板）。
- 入口：控制层右上设置图标（Player.ets:3235-3243）→ 横屏置 `mSidePanelVisible = true`；竖屏保持 `mSheetVisible = true`。
- 面板结构（Player Stack 顶层条件渲染）：
  - 遮罩：全屏 `Color.Transparent→#66000000` 渐变或纯半透明，`onClick` 关闭，拦截手势。
  - 面板：右对齐，宽 `min(360vp, 45% mWinW)`、高 100%、背景 `theme.surfaceElevated`、左侧圆角 16、滑入动画（translateX + 220ms）、`hitTestBehavior` 默认拦截。
  - 头部：子页显示返回箭头（回主菜单），标题复用 `sheetTitle()`，右侧关闭 X。
  - 内容：`Scroll` + 现有 `menuPane/danmakuPane/qualityPane/subtitlePane/codecPane/speedPane`。
- 状态互斥：面板打开时控制栏不自动隐藏（等价 `onSheetVisibleChanged(true)`）；关闭恢复倒计时。
- 关闭路径：遮罩点击、关闭 X、系统返回键（AppStorage `playerSidePanelVisible`；phone 的 `Video.ets` 与 `Bangumi.ets` 的 `onBackPress` 优先关闭面板并 `return true`，再走原有返回逻辑）。
- 横屏旋转：旋转到竖屏时若面板打开则关闭面板并回到控制栏；竖屏弹层打开时旋转到横屏则关闭弹层（避免系统 sheet 残留）。
- 平板不改：侧面板仅 phone 生效，平板仍走底部弹层（设备门禁同 `NavHelper` 先例）。

## Decisions made by user

- 第 4 项采用 B（完整状态：胶囊 + 详情卡 + 网速/分段/连接状态/重试）。
- 第 6 项横屏改为右侧横向弹出面板，不再使用底部弹层。

## Decisions made by builder (my calls)

- 横屏面板采用自绘实现（方案 B），不用系统 `SheetType.SIDE`：侧边半模态不支持自定义高度/宽度且手机横屏行为不确定。
- 侧面板仅 phone 生效（平板横屏是常态，保留底部弹层）；返回键关闭由 phone 的 Video/Bangumi 页 `onBackPress` 处理。
- 首屏评论/推荐请求仍由页面发起并写入数据源，加载/失败状态以 `@Link` 下传子组件；组件内刷新更新同一状态，避免重复请求与 tab 计数时序变化。
- 播控中心：`BangumiEpisodeRequest` 携带 title/cover/UP 名，切集即刷新元数据；平板视频页同样补传元数据 props。
- 弱网刷新采用「评论区下拉刷新 + 失败/空态重试；推荐区 PullToRefresh + 尾部重试行」，不做整页下拉。
- 播控中心上一首/下一首仅在播放队列存在时注册；快进/快退固定 ±15s。
- 封面以 PixelMap 形式提供（下载解码），不使用远程 URL 字符串。
- 网速/分段仅对 DASH 代理链路生效，durl 降级隐藏。
- 缓冲胶囊仅在缓冲中显示，正常播放断网不强制常驻；错误重试遮罩不重复挂胶囊。

## Verification

- `devecocli check arkts`：以当前基线（103 errors/2958 warnings）为准，不得新增；后跑 `devecocli build --modules phone tablet`。
- 真机（phone）：
  1. 评论图/楼中楼图/动态详情评论图/私信图点击 → 全屏 Gallery，可滑动、返回正常；动态主页图片回归可用。
  2. 播控中心：封面/标题/时长/进度显示；播放、暂停、快进 15s、快退 15s、seek；收藏夹连播时上一首/下一首可用，普通视频不出现。
  3. 断网进入视频：评论区/推荐区出现失败提示与重试；恢复网络后点重试或下拉可加载。
  4. 弱网缓冲：胶囊显示状态/百分比/网速；点击展开详情卡；断网显示等待重连；durl 场景隐藏网速。
  5. 自动档清晰度胶囊显示 `自动(实际档位)`；锁定档不变。
  6. 横屏：设置面板从右侧滑入、宽度受限、内部滚动正常；遮罩/关闭/返回键可关闭；竖屏仍为底部弹层。
- 平板：编译通过、视频页与设置弹层行为不回归（Gallery 仍 phone-only）。

## Implementation notes

- 版本：v0.10.0；同步 `CHANGE.md` 与 `README.md`（单独 docs 提交）。
- 现有基线与工作流见项目记忆（验证门禁、提交拆分、合并 main 后推送）。
- 与上一批次（v0.9.0）的缓冲胶囊/看门狗改动叠加时，注意 `mBufferPercent` 与 CACHED_DURATION 的既有更新路径不重复写入。
