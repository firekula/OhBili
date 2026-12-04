# 收藏夹连播与合集播放 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 收藏夹当歌单：收藏夹按可调排序连播（页内换源、栈不增长），播放模式四档（列表顺序/列表循环/单曲循环/不自动连播），播放页支持合集卡片展示与选集连播。

**架构：** 全局单例 `PlaylistController`（common/playlist/，V1 状态生态外的普通 class + AppStorage 键 `ohBiliPlayMode`/`ohBiliPlaylistActive`）管理单一播放会话（收藏夹经 `FavPager` 懒加载分页 / 合集 episodes 扁平化 / 单视频不入会话）；`Video.ets` 经 `requestVideoView` 解析新视频详情与续播进度，通过 `@Prop @Watch(switchSeq)` 驱动 `PlayerView` 页内换源（复用番剧切集与清晰度切换已验证的换源链路）；合集卡片插在 VideoOverview 相关列表第 2 项位。

**技术栈：** ArkTS（ArkUI V1）、AvPlayer（既有 PlayerView 封装）、Preferences、devecocli。

**规格：** `docs/superpowers/specs/2026-12-03-fav-playlist-design.md`（已定决策表、目标/非目标/反目标、约束都在规格里，执行者必读；本计划与规格一起走）。

## 全局约束

- 每任务验证循环：`devecocli check arkts <本任务改动的 .ets 文件>` 相对基线零新增 error → `devecocli build --modules phone tablet` SUCCESS → 真机走查 → commit。
- 真机部署：`devecocli run --skip-build --module phone --device "54RUT25529005845"`（nova 14 Ultra；不可用时用模拟器并在任务里注明）。
- 新代码禁 `any`/`unknown`/`as` 断言（既有 `catch (error)` 转 `BusinessError` 豁免除外）；对象字面量必须有显式类型上下文；只用 V1 状态装饰器，不与 V2 混用。
- **红线：`PlaylistController` 单例与 `FavPager` 实例不得被任何状态装饰器修饰**，只以普通成员持有；UI 反应经 AppStorage 键传导（`ohBiliPlayMode`: number、`ohBiliPlaylistActive`: boolean）。
- 枚举值照抄：`PlayMode { SEQUENCE=0, LOOP_LIST=1, LOOP_ONE=2, NO_AUTO=3 }`；`FavSort { NEWEST_FAV=0, OLDEST_FAV=1, MOST_VIEW=2, NEWEST_PUB=3 }`。
- 文案照抄：播放模式 toast/标签 `列表顺序播放`/`列表循环播放`/`单曲循环播放`/`不自动连播`；排序菜单 `最新收藏`/`最早收藏`/`最多播放`/`最新投稿`（默认 最新收藏）；失效跳过 toast `已跳过 N 个失效视频`；切歌解析失败 toast `视频信息获取失败`。
- B 站收藏夹内容接口 `x/v3/fav/resource/list` 的 `order` 取值：最新/最早收藏=`mtime`、最多播放=`view`、最新投稿=`pubtime`；总页数经响应 `info.media_count` 计算（注意是 media_count，不是 count）。
- 番剧切集链路（`epId`/`onBangumiEpChanged`）不得回归：本计划的 `switchSeq` 换源路径与番剧路径互不影响（番剧页不传 switch 参数）。
- commit 风格：`feat(playlist)/feat(player)/feat(fav): 中文描述`。

## 审查重点（Review Focus）

规格隐含、单任务测试覆盖不到、最可能伤到使用者的五项：

1. **后台连播断链**（歌单核心场景：按 Home/锁屏挂后台，播完不切下一首）→ 任务 5 真机验证后台/锁屏连播切换。
2. **切歌状态残留**（旧视频弹幕、清晰度表、AVSession 标题、历史进度串台到新视频）→ 任务 3 重置清单 + 任务 5 真机连播 3 首核对弹幕/清晰度胶囊/媒体中心标题/历史记录进度。
3. **失效视频死循环**（advance 遇连续失效跳不出去，或整夹失效时无限重试）→ 任务 2 扫描步数上限（≤ entries.length）+ 任务 5 真机含失效视频收藏夹走查。
4. **「最早收藏」倒翻页边界**（收藏夹仅一页、末页不满页、media_count=0）→ 任务 4 真机小收藏夹（<20 条）最早排序 + 播放全部连到尾。
5. **会话与叠栈串扰**（连播中点相关视频叠新页，返回后歌单丢失或错误切歌）→ 任务 5 真机：叠页返回后续播原会话。

另有一条已折入任务 5 步骤：弱网下 `requestVideoView` 连续失败导致静默卡死 → 连续失败 3 次停止连播并 toast。

---

### 任务 1：数据模型与网络层扩展（纯增量，无行为变化）

**文件：**
- 修改：`common/src/main/ets/model/response/ViewResponse.ts`（ViewData 加 `ugc_season`；新增 UgcSeason 三接口）
- 修改：`common/src/main/ets/model/response/FavResourceResponse.ts`（新增 `FavPageData` class）
- 修改：`common/src/main/ets/network/TaskManager.ts`（新增 `requestVideoView` 并发 task）
- 修改：`common/src/main/ets/network/ApiManager.ets`（新增 `requestVideoView`、`fetchFavPage`；`requestFavResources` 保留不动）
- 修改：`common/Index.ets`（导出新类型）

- [ ] **步骤 1：扩展 `ViewResponse.ts`**

`ViewData` 增加可选字段 `ugc_season?: UgcSeason`。新增三个接口（对齐 B 站 view 接口 ugc_season 实际结构）：

```ts
export interface UgcSeason {
    id?: number
    title?: string
    cover?: string
    sections?: UgcSeasonSection[]
}
export interface UgcSeasonSection {
    id?: number
    title?: string
    episodes?: UgcSeasonEpisode[]
}
export interface UgcSeasonEpisode {
    aid?: number
    bvid?: string
    cid?: number
    title?: string
    cover?: string
    /** 时长（秒） */
    duration?: number
    page?: number
}
```

- [ ] **步骤 2：`FavResourceResponse.ts` 新增 `FavPageData`**

```ts
/** 收藏夹单页原始数据（FavPager/PlaylistController 用，不写 UI 数据源） */
export class FavPageData {
    public medias: FavMedia[] = [];
    /** 是否还有后续页（方向由 FavPager 语义决定） */
    public hasMore: boolean = false;
    /** 收藏夹总数（info.media_count） */
    public totalCount: number = 0;
}
```

- [ ] **步骤 3：`TaskManager.ts` 新增 `requestVideoView`**

仿 `requestArchiveStatTask`（TaskManager.ts:951）："use concurrent" task 函数调 `dataService.getVideoView(bvid)`，把 `body`（ViewResponse，含 data.ugc_season）整体作为 result 返回 `ApiResponse<ViewResponse>`；公开方法 `async requestVideoView(bvid: string): Promise<ApiResponse<ViewResponse>>` 用 taskPool 包装（照 `requestArchiveStat` 的样板）。

- [ ] **步骤 4：`ApiManager.ets` 新增两个方法**

```ts
/** 视频完整详情（含 cid/ugc_season），失败返回 null */
async requestVideoView(bvid: string): Promise<ViewData | null>
/** 收藏夹单页原始数据（不写 FavMediaDataSource），失败返回 null */
async fetchFavPage(mediaId: number, order: string, pn: number, ps: number): Promise<FavPageData | null>
```

`fetchFavPage` 调既有 `TaskManager.requestFavResources(cookie, mediaId, pn, ps, '', order, 0, 0, 'web')`（order 为新入参，其余实参照 ApiManager.ets:1289 现状），从响应取 `medias`/`has_more`/`info.media_count` 填 `FavPageData`。先核实 `Api.ts` 的 fav resource list 方法是否已带 order Query 参数：若没有则补 `@Query('order')`。既有 `requestFavResources` 本任务不动。

- [ ] **步骤 5：`common/Index.ets` 导出**

导出 `UgcSeason, UgcSeasonSection, UgcSeasonEpisode, FavPageData`，并确认 `ViewData` 已在导出清单（没有则补）。

- [ ] **步骤 6：验证**

`devecocli check arkts`（本任务全部改动 .ets）→ `devecocli build --modules phone tablet` SUCCESS → 真机部署回归：视频页、收藏夹页、番剧页行为与改前完全一致（本任务无 UI 改动）。

- [ ] **步骤 7：Commit**

`git add` 上述文件；`git commit -m "feat(playlist): view 接口 ugc_season 模型与收藏夹分页原始数据层"`

### 任务 2：PlaylistController / FavPager / PlaylistStore

**文件：**
- 创建：`common/src/main/ets/playlist/PlaylistTypes.ets`
- 创建：`common/src/main/ets/playlist/PlaylistStore.ets`
- 创建：`common/src/main/ets/playlist/FavPager.ets`
- 创建：`common/src/main/ets/playlist/PlaylistController.ets`
- 修改：`common/Index.ets`、`product/phone/src/main/ets/phoneability/PhoneAbility.ets`

- [ ] **步骤 1：`PlaylistTypes.ets`**

`PlayMode`/`FavSort` 枚举（值照全局约束）；标签函数 `playModeLabel(mode: PlayMode): string`、`favSortLabel(sort: FavSort): string`（文案照全局约束）；`favSortOrderValue(sort: FavSort): string`（映射 `mtime`/`view`/`pubtime`）；统一条目模型：

```ts
export class PlaylistEntry {
    public bvid: string = '';
    public title: string = '';
    public cover: string = '';
    public aid: number = 0;
    /** 合集条目自带 cid；收藏条目为 0（起播时经 view 接口解析） */
    public cid: number = 0;
    /** 秒 */
    public durationSec: number = 0;
    /** 收藏条目的失效标记（isFavMediaInvalid 结果） */
    public invalid: boolean = false;
}
/** 前进结果：skippedInvalid 为本轮跳过的失效条目数（供调用方 toast） */
export class AdvanceResult {
    public entry: PlaylistEntry | null = null;
    public skippedInvalid: number = 0;
}
```

- [ ] **步骤 2：`PlaylistStore.ets`（播放模式持久化）**

照 `HistoryLocalStore.ets` 模式（STORE_NAME `'ohBiliPlaylist'`、Preferences 实例缓存、`globalThis.appContext`、BusinessError catch + BLog.e）：`static async getPlayMode(): Promise<PlayMode>`（无记录/解析失败返回 `PlayMode.SEQUENCE`）、`static async putPlayMode(mode: PlayMode): Promise<void>`。

- [ ] **步骤 3：`FavPager.ets`（排序感知的分页器，显示与播放共用）**

```ts
export class FavPager {
    /** ps 为每页条数（FavDetail 列表与播放会话共用 20） */
    constructor(mediaId: number, sort: FavSort, ps: number)
    /** 首页：OLDEST_FAV 先经第一页响应 info.media_count 定位末页；请求失败返回 null */
    async firstPage(): Promise<FavPageData | null>
    /** 下一页（OLDEST_FAV 反向 pn 递减）；无更多页或请求失败返回 null */
    async nextPage(): Promise<FavPageData | null>
    /** FavDetail 单条点击接管会话时续传已加载状态（方向由 sort 决定） */
    seed(loadedPn: number, hasMore: boolean, totalCount: number): void
    /** 供会话接管读取：已加载到的页码 / 是否还有更多页 / 总数 */
    lastLoadedPn(): number
    morePages(): boolean
    totalCount(): number
}
```

语义钉死：`NEWEST_FAV`/`MOST_VIEW`/`NEWEST_PUB` 正向 pn=1..N（hasMore 用服务端 `has_more`）；`OLDEST_FAV` 先请求 pn=1 拿 `info.media_count` 算 `lastPn=ceil(totalCount/ps)`，页序 lastPn→1，**每页 medias 反转**后返回，耗尽条件为已取 pn=1。`seed` 后 `nextPage` 从断点继续（正向 loadedPn+1，反向 loadedPn-1）。

- [ ] **步骤 4：`PlaylistController.ets`（单会话单例）**

```ts
export class PlaylistController {
    static getInstance(): PlaylistController
    /** 启动接线：读 PlaylistStore → AppStorage.setOrCreate('ohBiliPlayMode', mode) */
    async loadMode(): Promise<void>
    getMode(): PlayMode
    setMode(mode: PlayMode): void      // AppStorage + PlaylistStore.putPlayMode
    cycleMode(): PlayMode              // SEQUENCE→LOOP_LIST→LOOP_ONE→NO_AUTO→循环
    hasSession(): boolean
    currentBvid(): string              // entries[index]?.bvid ?? ''
    /** 收藏夹会话：entries 由调用方（FavDetail）传入已加载页转换的 PlaylistEntry[] */
    startFavSession(mediaId: number, sort: FavSort, entries: PlaylistEntry[],
        startIndex: number, loadedPn: number, hasMore: boolean, totalCount: number): boolean
    /** 合集会话：sections 扁平化为 entries，startBvid 定位 index */
    startSeasonSession(season: UgcSeason, startBvid: string): boolean
    endSession(): void                 // AppStorage 'ohBiliPlaylistActive' 置 false，清 entries/pager
    /** DONE 驱动的自动前进：SEQUENCE 越界返回 null；LOOP_LIST 回绕；NO_AUTO/LOOP_ONE 返回 null */
    advanceAuto(): AdvanceResult
    /** 手动前进/后退（控制栏按钮）：LOOP_LIST 回绕，其余方向越界返回 null；±1 */
    advanceManual(delta: number): AdvanceResult
    /** 收藏夹取消收藏同步：按 bvid 移除条目并修正 index */
    removeEntry(bvid: string): void
}
```

钉死的行为：`startFavSession`/`startSeasonSession` 内部创建 `FavPager` 并 `seed`，置 AppStorage `'ohBiliPlaylistActive'` 为 true，`index=startIndex`；`advanceAuto`/`advanceManual` 扫描时跳过 `invalid` 条目，**单次调用扫描步数 ≤ entries.length**（防整夹失效死循环），跳过数累计进 `AdvanceResult.skippedInvalid`；收藏夹会话 `index` 之后剩余条目 ≤3 且 `pager.morePages()` 时在 advance 内异步预取 `nextPage` 追加 entries（`prefetching` 标志防并发重入，失败静默下次重试）；`advanceAuto` 对 `LOOP_ONE` 返回 null（单曲循环由播放器 setLoop 实现，见任务 3）。

- [ ] **步骤 5：启动接线与导出**

`PhoneAbility.onWindowStageCreate`：`DownloadManager.getInstance().init(this.context);` 之后加 `PlaylistController.getInstance().loadMode();`（fire-and-forget）。`common/Index.ets` 导出 `PlayMode, FavSort, PlaylistEntry, AdvanceResult, playModeLabel, favSortLabel, favSortOrderValue, PlaylistController, FavPager`。

- [ ] **步骤 6：验证**

`devecocli check arkts` → `devecocli build --modules phone tablet` SUCCESS → 真机启动回归（App 正常启动，无行为变化；本任务逻辑的真机验证在任务 4/5 走查中体现）。

- [ ] **步骤 7：Commit**

`git commit -m "feat(playlist): 播放列表控制器/收藏夹分页器/播放模式持久化"`

### 任务 3：Player.ets 页内换源与控制栏改造

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`
- 创建：`common/src/main/resources/base/media/` 下 6 个 SVG：`ic_player_prev.svg`、`ic_player_next.svg`、`ic_play_mode_sequence.svg`、`ic_play_mode_loop_list.svg`、`ic_play_mode_loop_one.svg`、`ic_play_mode_no_auto.svg`

- [ ] **步骤 1：新增图标资源**

Material Symbols（Apache 2.0）路径手写 SVG：skip_previous→`ic_player_prev`、skip_next→`ic_player_next`、playlist_play→`ic_play_mode_sequence`、repeat→`ic_play_mode_loop_list`、repeat_one→`ic_play_mode_loop_one`、playlist_remove→`ic_play_mode_no_auto`；24dp、`fill="#FFFFFF"`，风格对照既有 `ic_player_lock.svg`。

- [ ] **步骤 2：PlayerView 新增换源入参与回调**

在 PlayerView（struct 定义区，Player.ets:77 起）加：

```ts
/** 页内切歌序号：Video.ets 每次切歌 +1 触发 onSwitchVideoChanged */
@Prop @Watch('onSwitchVideoChanged') switchSeq: number = 0
@Prop switchBvid: string = ''
@Prop switchCid: number = 0
@Prop switchStartAt: number = 0
@Prop switchAid: number = 0
/** 切歌后的新标题（AVSession 元数据） */
@Prop switchTitle: string = ''
/** 本页是否绑定播放会话（控制上一曲/下一曲按钮显隐；模式按钮恒显） */
playlistActive: boolean = false
/** 播完回调：返回 true 表示已接管（切歌中），播放器不再显示重播遮罩 */
onPlayFinished: () => boolean = (): boolean => false
onPrevTrack: () => void = (): void => {}
onNextTrack: () => void = (): void => {}
```

- [ ] **步骤 3：实现 `onSwitchVideoChanged()`（对照 `onBangumiEpChanged`，Player.ets:1241）**

流程：`mDestroyed || switchSeq<=0` 直接返回 → **上报旧视频进度**（`mCurSec >= HistoryProgressService.MIN_PLAY_SEC && mAid > 0` 时 `reportProgress`，同番剧切集前置段）→ 接管新参：`this.bvid/cid/aid/startAt/videoTitle = switchBvid/switchCid/switchAid/switchStartAt/switchTitle`，`mAid=0` → 状态重置清单（逐项）：`mCurSec=0`、`mLastReportSec=-1`、`progressValue=0`、`currentTime='00:00'`、`totalTime='00:00'`、`danmakuPn=1`、`mDanmakuResumeAtMs=-1`、`mDashFallbackUsed=false`、`mDashActive=false`、`mElecExclusiveVisible=false`、`mErrorRetryVisible=false`、`replayVisible=false`、`mAcceptQuality=[]`、`mAcceptDesc=[]`、`mCurrentQn=0` → DASH 旧会话释放（若 `mDashSid` 非空：对照 `releasePlayer` 内 stopSession 清理段释放并置空，**先释放再走新链路**）→ `showLoadIng()` → `cid>0 ? (getDanmaku(true) + getPlayUrl(bvid, cid)) : getPageList(bvid)`。

起播方式说明：`getPlayUrl`→`tryDashPlay`/`fetchDurlPlay` 链路内部最终走 `initPlay`/`switchSource`（与清晰度切换、错误重试同构，DONE/PLAY 态换源已被重播与切清晰度场景验证），本步骤不新造取流调用。

- [ ] **步骤 4：单曲循环改由播放模式驱动，移除旧开关**

- 删 `@State mLoopPlay`（Player.ets:129）与 `menuPane` 里「循环播放」Toggle 行（Player.ets:2761-2772）及 `PlayerControlView` 的 `@Link mLoopPlay`（Player.ets:2105）和实例化传参 `mLoopPlay: $mLoopPlay`（Player.ets:766）。
- PlayerView 加 `@StorageLink('ohBiliPlayMode') @Watch('onModeChanged') playMode: number = PlayMode.SEQUENCE`；`onModeChanged()` → `this.player.setLoop(this.playMode == PlayMode.LOOP_ONE)`。
- `initPlay` 的 PREPARED 分支（Player.ets:1768-1770）：`if (thisClass.mLoopPlay)` 改为 `if (thisClass.playMode == PlayMode.LOOP_ONE) { thisClass.player.setLoop(true); }`。
- `PlayerControlView` 加 `@StorageLink('ohBiliPlayMode') playMode: number = PlayMode.SEQUENCE`。

- [ ] **步骤 5：DONE 分支接 `onPlayFinished`**

`initPlay` 状态回调 DONE 分支（Player.ets:1803-1808）改为：`updateAVPlaybackState(false)` 与 `stopBackgroundTask()` 保持，`showRePlay()`/`slideEnable=false` 仅在 `!thisClass.onPlayFinished()` 时执行（返回 true = 切歌接管，遮罩由换源流程的 `replayVisible=false` 复位）。

- [ ] **步骤 6：控制栏按钮（PlayerControlView，竖屏/全屏共用一套）**

控制行（Player.ets:2266 起）：播放/暂停键两侧加 `ic_player_prev`/`ic_player_next` 按钮（28x28，`playlistActive` 为 false 时不渲染）；点击调 `onPrevTrack()`/`onNextTrack()`。行尾弹幕开关左侧加播放模式按钮：图标按 `playMode` 映射四个 `ic_play_mode_*`，点击调 `PlaylistController.getInstance().cycleMode()` 并 toast `playModeLabel(新 mode)`（`this.getUIContext().getPromptAction()`，toast 后调 `onCtlInteract()` 保持控制栏计时）。这两个按钮的回调经 PlayerView 实例化 `PlayerControlView` 处透传（照 `requestEnterFullScreen` 的箭头闭包样板，Player.ets:772-777），`playlistActive` 同样透传给 `PlayerControlView`。

- [ ] **步骤 7：验证**

`devecocli check arkts`（含 Player.ets）→ `devecocli build --modules phone tablet` SUCCESS → 真机走查：
1. 无会话普通视频：无上一曲/下一曲按钮；模式按钮四态循环点选，toast 文案正确，切换持久化（杀进程重启保持）；
2. `单曲循环播放`：同一视频播完自动重播（setLoop 生效）；切到其他模式后不再循环；
3. `不自动连播`/无会话顺序模式：播完显示重播遮罩（现状不变），点重播可重播；
4. 番剧页回归：番剧切集（`epId` 路径）正常，菜单里「循环播放」行已消失、无残留引用；
5. 清晰度切换/倍速/弹幕设置回归正常。

- [ ] **步骤 8：Commit**

`git commit -m "feat(player): 页内换源链路与播放模式四档控制栏"`

### 任务 4：FavDetail 排序控件与播放入口

**文件：**
- 修改：`product/phone/src/main/ets/pages/FavDetail.ets`

- [ ] **步骤 1：排序子栏与本地镜像**

OhNavBar 下方加一行子栏：左侧「播放全部」按钮（`ic_player_play` 小图标 + 文案 + 已加载条数），右侧「排序」入口显示 `favSortLabel(this.sort)`，`.bindMenu` 四项（当前项 `✓`）。页状态加 `@State sort: FavSort = FavSort.NEWEST_FAV`；私有成员 `pager: FavPager | null`、`loadedMedias: FavMedia[]`（已加载列表镜像，setData/addAllData 时同步维护，供会话接管与播放全部用）。

- [ ] **步骤 2：加载链路改走 FavPager**

`loadFirst()`：`pager = new FavPager(mediaId, this.sort, FAV_PAGE_SIZE)` → `firstPage()` → null 置 Error 态；否则 `loadedMedias = result.medias`、`source().setData(result.medias)`、`hasMore = result.hasMore`。`loadMore()`：`pager.nextPage()` → null 则 `hasMore=false`；否则 addAllData + 镜像 append。`refresh()` 同构。排序菜单点选：`this.sort = 新值` → `loadFirst()`。

- [ ] **步骤 3：会话发起**

抽取 `buildBaseVideo(item: FavMedia): BaseVideo`（现 `onItemClick` 内构造逻辑原样移入）。「播放全部」：列表空 toast `收藏夹是空的`；否则从 index 0 起找第一个 `!isFavMediaInvalid` 条目（全部失效 toast `暂无可播放的视频`），调 `PlaylistController.getInstance().startFavSession(mediaId, this.sort, 转换 loadedMedias, 0, pager.lastLoadedPn(), pager.morePages(), pager.totalCount())` 后 `router.pushUrl` 播放页（参数同现 onItemClick）。`onItemClick`：失效条目维持不可点；有效条目改走 `startFavSession(..., startIndex=点击下标, ...)` + 跳转。`FavMedia → PlaylistEntry` 转换写在本页私有方法（title/cover/aid/bvid/durationSec/invalid 照字段拷贝）。

- [ ] **步骤 4：取消收藏同步会话**

`doUnfav` 成功分支：现 `source().deleteData(index)` 之外补 `loadedMedias.splice(index, 1)`；若 `PlaylistController.getInstance()` 当前会话 `mediaId` 相同则调 `removeEntry(item.bvid)`。

- [ ] **步骤 5：验证**

`devecocli check arkts` → `devecocli build --modules phone tablet` SUCCESS → 真机走查：
1. 排序四项切换：列表按新排序重载（准备一个 ≥2 页的收藏夹）；
2. **「最早收藏」边界**（审查重点 4）：用 <20 条的小收藏夹切「最早收藏」，列表为最早优先且「播放全部」从第一条起播（打开的是最早收藏的那条即算通过，连播走查在任务 5）；
3. 「播放全部」与单条点击都进入播放页且起播条目正确；失效条目仍置灰不可点；
4. 取消收藏后列表正确移除，无崩溃；
5. 下拉刷新/上拉加载/空态/错误态回归正常。

- [ ] **步骤 6：Commit**

`git commit -m "feat(fav): 收藏夹排序控件与播放会话入口"`

### 任务 5：Video.ets 会话接线与页内连播

**文件：**
- 修改：`product/phone/src/main/ets/pages/Video.ets`
- 修改：`common/src/main/ets/model/DataSourceManager.ets`（仅当需要删除 `requestFavResources` 时同步清理其引用）

- [ ] **步骤 1：会话绑定与数据装载抽取**

`aboutToAppear` 里加 `this.sessionActive = PlaylistController.getInstance().currentBvid() === this.vInfo.bvid;`（`private sessionActive: boolean = false`）。把 `aboutToAppear` 中 stat/desc/reply/related/用户卡片/点赞投币的装载段抽为私有方法 `loadVideoData()`（以 `this.vInfo` 为输入），`aboutToAppear` 调它；`loadVideoData` 内追加：`ApiManager.requestVideoView(this.vInfo.bvid)` 成功时 `this.season = data.ugc_season ?? null`（`@State season: UgcSeason | null = null`），stat/desc 缺失时用响应补齐（不覆盖已有值）。

- [ ] **步骤 2：切歌执行（`switchToEntry`）与失败链保护**

新增切歌状态：`@State switchSeq: number = 0`、`@State switchBvid/switchCid/switchStartAt/switchAid/switchTitle`（string/number 按任务 3 类型）、`private switching: boolean = false`、`private switchFailChain: number = 0`。`private async switchToEntry(entry: PlaylistEntry): Promise<void>`：

1. `switching` 为 true 直接返回，否则置 true（finally 复位）；
2. `requestVideoView(entry.bvid)` 失败：`switchFailChain++`；≥3 则 toast `连播已停止` 并 `endSession()`；否则 toast `视频信息获取失败` 后调 `advanceAuto()`（仍为 null 则结束）继续尝试下一条；
3. 成功则 `switchFailChain=0`：续播合成 `startAt = await this.resolveResumeStart(bvid, data.cid, data.duration)`（步骤 3）→ 构造新 `BaseVideo`（title/pic/desc/duration/owner/stat/cid/aid 照响应，`EmptyBaseVideo` 起底）→ 清理旧源 `deleteRelatedMapSource(旧bvid)`/`deleteReplyMapSource(旧bvid)` → `this.vInfo = 新 video`、`this.season = data.ugc_season ?? null` → 重置 `isLiked=false`、`isCoined=false`、`replyItem=null`、`currentIndex=0` → 依次调 `loadVideoData()`（内部重建 reply/related 源与请求）与 `loadLikeCoinState()` → 置 `switchBvid/switchCid/switchStartAt/switchAid/switchTitle` 并 `this.switchSeq++`。

- [ ] **步骤 3：续播合成抽取**

把 `composeResumeStart`/`composeFromLocalHistory`/`isWatchedToEnd` 的核心逻辑抽为 `private async resolveResumeStart(bvid: string, cid: number, durationSec: number): Promise<number>`（登录态 `requestLastPlay` → 本地 `HistoryLocalStore` 兜底，>5s 且未看完才返回进度，否则 0；命中时 toast `已从上次位置继续播放`）。`composeResumeStart` 改为调它（行为不变）；`switchToEntry` 用新视频的 view 响应 cid/duration 调它。

- [ ] **步骤 4：播完/上一曲/下一曲接线**

PlayerView 实例化（Video.ets:386）加：`playlistActive: this.sessionActive`、`switchSeq: this.switchSeq`（及四个 switch 数据参数）、三个回调：

```ts
onPlayFinished: (): boolean => {
  if (!this.sessionActive) { return false; }
  let r: AdvanceResult = PlaylistController.getInstance().advanceAuto();
  if (r.skippedInvalid > 0) { this.showToast(`已跳过 ${r.skippedInvalid} 个失效视频`); }
  if (r.entry == null) { return false; }
  this.switchToEntry(r.entry);
  return true;
},
onPrevTrack: (): void => { /* sessionActive 时 advanceManual(-1)，有 entry 则 switchToEntry（跳过数同样 toast） */ },
onNextTrack: (): void => { /* advanceManual(+1) 同上 */ }
```

- [ ] **步骤 5：验证**

`devecocli check arkts` → `devecocli build --modules phone tablet` SUCCESS → 真机走查（用 ≥2 页、含失效视频的收藏夹，播放模式在控制栏切换）：
1. `列表顺序播放`：单条点击起播后播完自动切下一首直到末尾显示重播；「播放全部」从第一条连到尾；
2. `列表循环播放`：末尾回绕到第一条；`单曲循环播放`：同一首重播；`不自动连播`：播完停在重播遮罩，手动点下一曲按钮可切；
3. **切歌状态核对**（审查重点 2）：连播 3 首，逐首核对：弹幕是新视频的、清晰度胶囊正确、媒体中心（通知栏播控）标题随切歌更新、历史记录里三条进度各自正确；
4. **后台连播**（审查重点 1）：按 Home 挂后台，播完自动切下一首（通知栏标题变化、声音连续）；
5. **失效跳过**（审查重点 3）：连续失效条目被跳过并 toast，不卡死不循环；
6. **叠栈串扰**（审查重点 5）：连播中点相关视频叠新播放页 → 新页无上一曲/下一曲、返回原页后继续连播原会话；
7. 弱网保护：开发者选项限速下连续 3 次切歌失败后连播停止并 toast；
8. 番剧页、离线缓存播放、历史记录跳转（带 startAt）回归正常。

- [ ] **步骤 6：Commit**

`git commit -m "feat(playlist): 视频页会话接线与页内连播"`

### 任务 6：合集卡片与合集连播

**文件：**
- 创建：`common/src/main/ets/components/video/SeasonCard.ets`
- 修改：`common/src/main/ets/components/video/VideoOverview.ets`
- 修改：`common/src/main/ets/pages/Video.ets`（选集回调接线）
- 修改：`common/Index.ets`（导出 SeasonCard）

- [ ] **步骤 1：`SeasonCard.ets` 组件**

`@Component export struct SeasonCard`，入参：`season: UgcSeason | null`、`onEpisodeTap: (ep: UgcSeasonEpisode) => void`、`@Link vInfo: BaseVideo`（取当前 bvid）。私有：`@State expanded: boolean = false`、扁平化 `episodes(): UgcSeasonEpisode[]`（sections 顺序拼接）。布局（theme 令牌取色、对照 B 站官方/BiliPai 风格）：

- 收起态卡片：Row{ 合集封面（40x40 圆角，`season.cover`，叠加「合集」小角标）| Column{ 合集标题（maxLines 1）、`第 x/共 n 集` + 位置指示 Progress 条（x = 当前 bvid 在扁平列表中的序号+1，value=x total=n）} | 展开箭头（`expanded` 时旋转 180°）}；点击整行切换 `expanded`；
- 展开态：追加选集列表（每行：序号 + 标题 + 时长 `mm:ss`；当前条 `theme.brandPrimary` 高亮），区域高度上限 40% 屏高、内部 List 可滚动；行点击调 `onEpisodeTap(ep)` 后收起。

- [ ] **步骤 2：VideoOverview 插入卡片**

`VideoOverview` 入参加 `@Prop season: UgcSeason | null = null`、`onSeasonEpisodeTap: (ep: UgcSeasonEpisode) => void = (ep) => {}`。LazyForEach 渲染分支（VideoOverview.ets:36-46）：`index == 2` 的 ListItem 改为 Column{ `if (this.season != null) SeasonCard({...})`；PopularItemView(item) }（即卡片插在第 2 项相关视频上方，无合集时不渲染，相关视频不丢失）。

- [ ] **步骤 3：Video.ets 选集接线**

`VideoOverview` 实例化传 `season: this.season` 与回调：`startSeasonSession(this.season, ep.bvid)` 返回 true 且 entry 非当前 bvid 时 `switchToEntry(该 entry)`；已是当前集则仅 toast 无操作。`startSeasonSession` 后 `sessionActive` 保持 true（收藏夹会话被替换为合集会话——单会话设计，规格已定）。

- [ ] **步骤 4：验证**

`devecocli check arkts` → `devecocli build --modules phone tablet` SUCCESS → 真机走查（准备一个含合集（ugc_season）的视频与一个无合集视频）：
1. 合集视频：卡片出现在标题/操作栏与相关视频之间，显示合集名与`第 x/共 n 集`；展开收起动画正常、当前集高亮；点其他集页内切集（无转场、栈不增）；
2. 合集连播：选集起播后播完按播放模式在合集内自动前进（四种模式各验一次）；收藏夹会话中播放合集成员时卡片显示，点选集后会话切到合集并连播；
3. 无合集视频：不渲染卡片，相关视频列表完整；
4. 选集切换后合集卡片当前集高亮与位置指示跟随。

- [ ] **步骤 5：Commit**

`git commit -m "feat(playlist): 合集卡片展示与选集连播"`
