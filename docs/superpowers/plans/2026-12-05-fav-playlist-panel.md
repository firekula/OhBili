# 收藏夹选集面板 + 合集列表封面/时长修复 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 收藏夹播放会话期间在视频页底部提供悬浮选集条（点击上拉半屏菜单选视频切歌）；合集选集列表加封面缩略图并修复时长恒 00:00。

**架构：** B 站 view 接口 episodes 的封面/时长嵌在 `ep.arc`（pic/duration），模型补 `arc` 嵌套后三处消费点（SeasonCard 列表行、合集会话 entryFromEpisode、选集面板）统一兜底读取。选集面板为新组件 `FavPlaylistBar`（悬浮条 + bindSheet），数据经 `PlaylistController` 新增只读 API（会话收藏夹名/条目快照/当前下标/总数/滚动驱动追加页）。

**技术栈：** HarmonyOS ArkTS（API 26）、ArkUI V1 状态管理、`@ohos/common` 桶导出。

**规格：** `docs/superpowers/specs/2026-12-05-fav-playlist-panel-design.md`（已批准）。

## 全局约束

- ArkTS V1 状态管理；禁 `any`/`unknown`/`as` 断言（豁免：catch 转 BusinessError、TaskManager taskPool 样板）。
- 文案：toast「当前正在播放」；悬浮条位置文案「第 x/共 n 个」（未命中下标时「共 n 个」）。
- 验证循环：`devecocli check arkts <改动 .ets>` 零新增 error（基线 242，作用域 phone+common，对照 f2baced 基线文件 `C:\Users\Firekula\.local\share\deveco\tool-output\tool_23fd30439001dSEz0enSEu9S2m`）→ `devecocli build --modules phone tablet` → 真机 `devecocli run --skip-build --module phone --device "54RUT25529005845"`。
- 改动范围仅 `common/` 与 `product/phone/`（平板零改动；tablet 不得引用新 API 之外的变更）。
- 时长格式化复用 `StringUtil.parseSecondToVideoDuration`；封面占位复用 `$r('app.media.bg_default_show')`；主题色复用 `theme.brandPrimary`/`textSecondary`/`textPrimary`/`textTertiary`/`textFaint`/`divider`/`surfaceSoft`。

## 审查重点（Review Focus）

1. **arc 缺失的老响应/异构响应**：`ep.arc == null` 时必须回退顶层 `ep.cover`/`ep.duration`，再回退占位图/0，不得崩。
2. **收藏夹会话被合集会话替换**：点合集选集（onSeasonEpisodeTap）后悬浮条必须消失（favSession 置 false），不得残留可点。
3. **预取并发**：面板滚动触发追加与连播前进预取并发时，`prefetching` 锁必须防重复追加；追加后快照必须刷新。
4. **大列表性能**：286 条收藏夹打开面板滚动须流畅（ForEach 已加载页快照 ≤ 每页 20 递增，非全量）。
5. **失效视频**：面板内 invalid 条目置灰不可点，不触发切歌；合集条目恒 invalid=false。

---

### 任务 1：模型 arc 嵌套 + 合集列表封面/时长修复

**文件：**
- 修改：`common/src/main/ets/model/response/ViewResponse.ts`（UgcSeasonEpisode）
- 修改：`common/src/main/ets/components/video/SeasonCard.ets`（展开列表行）
- 修改：`common/src/main/ets/playlist/PlaylistController.ets`（entryFromEpisode）

- [X] **步骤 1.1：ViewResponse.ts 增加 SeasonArc 嵌套接口**

```ts
/** 合集内单集的 arc 嵌套（B 站 view 接口封面/时长实际所在；顶层 cover/duration 恒缺失，保留兜底） */
export interface SeasonArc {
    pic?: string
    duration?: number
}
```
`UgcSeasonEpisode` 增加 `arc?: SeasonArc` 字段（带注释：真实接口封面在 arc.pic、时长在 arc.duration）。

- [X] **步骤 1.2：SeasonCard 展开列表行改为「封面 + 标题 + 时长」**

替换原「序号 + 标题 + 时长」行内布局为：
- `Image(this.episodeCover(ep))`：宽 112、高 63（16:9）、borderRadius 8、objectFit Cover、margin right 10
- 标题/时长沿用原字号与高亮配色（isCurrentEpisode 判定），时长数据源改为 `this.episodeDuration(ep)`
- 新增私有方法签名：
  - `episodeCover(ep: UgcSeasonEpisode): ResourceStr` — `ep.arc?.pic ?? ep.cover` 为空串/undefined 时回退 `$r('app.media.bg_default_show')`
  - `episodeDuration(ep: UgcSeasonEpisode): number` — `ep.arc?.duration ?? ep.duration ?? 0`
- 序号列删除（位置信息由卡片头「第 x/共 n 集」承载）。

- [X] **步骤 1.3：PlaylistController.entryFromEpisode 同步修正**

`entry.cover = ep.arc?.pic ?? ep.cover ?? ''`；`entry.durationSec = ep.arc?.duration ?? ep.duration ?? 0`（合集会话切歌条目数据补全）。

- [X] **步骤 1.4：check arkts 验证**

运行：`devecocli check arkts common/src/main/ets/model/response/ViewResponse.ts common/src/main/ets/components/video/SeasonCard.ets common/src/main/ets/playlist/PlaylistController.ets`
预期：error 总数 = 242（与基线一致，零新增）。

- [X] **步骤 1.5：Commit**

```bash
git add common/src/main/ets/model/response/ViewResponse.ts common/src/main/ets/components/video/SeasonCard.ets common/src/main/ets/playlist/PlaylistController.ets
git commit -m "fix(video): 合集选集列表封面与时长改读 arc 嵌套——修复无封面/00:00"
```

### 任务 2：PlaylistController 面板数据 API + FavDetail 传收藏夹名

**文件：**
- 修改：`common/src/main/ets/playlist/PlaylistController.ets`
- 修改：`product/phone/src/main/ets/pages/FavDetail.ets`（startFavSession 调用点）

- [X] **步骤 2.1：PlaylistController 增加会话标题与新只读 API**

- 新私有字段 `private folderTitle: string = '';`
- `startFavSession` 签名增加首参 `folderTitle: string`（现有调用点仅 FavDetail L445），方法体内 `this.folderTitle = folderTitle;`
- `startSeasonSession`/`endSession` 内 `this.folderTitle = '';`
- 新增公开方法（签名固定）：
  - `sessionFolderTitle(): string` — 返回 `this.folderTitle`
  - `getEntriesSnapshot(): PlaylistEntry[]` — 返回 `this.entries.slice()`
  - `getCurrentIndex(): number` — 返回 `this.index`
  - `getTotalCount(): number` — `pager != null ? pager.totalCount() : this.entries.length`
  - `hasMoreForPanel(): boolean` — `this.pager != null && this.pager.morePages()`
  - `appendNextPageForPanel(onAppended: () => void): void` — pager 为 null/无更多/`prefetching` 锁持有时直接返回；否则置锁复用 `prefetchNextPage(pager)` 后 `.then(() => onAppended())`（追加完成回调驱动面板刷新快照；失败静默）。注意：`prefetchNextPage` 现返回 `Promise<void>`，锁释放在其 finally，回调在其后触发即可。
- 方法均加中文注释（用途一句话）。

- [X] **步骤 2.2：FavDetail 调用点传入收藏夹名**

`FavDetail.ets` L445 调用改为首参传 `this.title`（L45 路由参数收藏夹名，空串允许——面板回退文案「收藏夹」）。

- [X] **步骤 2.3：check arkts 验证**

运行：`devecocli check arkts common/src/main/ets/playlist/PlaylistController.ets product/phone/src/main/ets/pages/FavDetail.ets`
预期：error 总数 = 242（零新增）。

- [X] **步骤 2.4：Commit**

```bash
git add common/src/main/ets/playlist/PlaylistController.ets product/phone/src/main/ets/pages/FavDetail.ets
git commit -m "feat(playlist): 会话收藏夹名存取与选集面板分页/快照只读 API"
```

### 任务 3：FavPlaylistBar 组件

**文件：**
- 创建：`common/src/main/ets/components/video/FavPlaylistBar.ets`
- 修改：`common/src/main/ets/Index.ets`（桶导出）

- [X] **步骤 3.1：创建 FavPlaylistBar 组件**

`@Component export struct FavPlaylistBar`，V1 装饰器，props/回调签名：
- `folderTitle: string = ''`（空串渲染「收藏夹」）
- `currentBvid: string = ''`（当前播放条高亮判定）
- `onEntryTap: (entry: PlaylistEntry) => void`（默认空实现；面板内点选由页面接线切歌）
- 内部状态：`@State sheetVisible: boolean = false`、`@State items: PlaylistEntry[] = []`、`@State currentIdx: number = -1`、`@State totalCount: number = 0`、`scroller: Scroller = new Scroller()`

悬浮条（收起态，Row 布局）：
- `Text(folderTitle)` fontSize 14 Medium textPrimary，maxLines 1 Ellipsis，constraintSize maxWidth 160
- `Text(位置文案)` fontSize 11 textSecondary：`currentIdx >= 0` 时「第 ${currentIdx + 1}/共 ${totalCount} 个」，否则「共 ${totalCount} 个」
- `Progress({ value: currentIdx + 1, total: Math.max(1, totalCount), type: ProgressType.Linear })` layoutWeight 1 高 3，色 brandPrimary 底 divider，margin left/right 8
- `Image($r('app.media.ic_arrow_down'))` 16×16，sheetVisible 时 rotate 180
- 整条：`backgroundColor(theme.surfaceSoft)`、borderRadius 12（上两角）、padding 12、`shadow({ radius: 8, color: '#22000000', offsetY: -2 })`，onClick 切换 sheetVisible

bindSheet（`$$this.sheetVisible`，builder 为私有 @Builder `panelList()`）：
- options：`{ height: '50%', dragBar: true, showClose: false, onDisappear: () => { this.refreshSnapshot(); } }`
- 打开时（sheetVisible 置 true 的 onClick 内）：`refreshSnapshot()` 后 `this.scroller.scrollToIndex(Math.max(0, this.currentIdx))`（容错 try-catch，索引越界静默）
- 列表：`List({ scroller })` 内 `ForEach(this.items, (item: PlaylistEntry, idx: number) => ...)`，行布局：
  - `Image(item.cover)` 宽 112 高 63 borderRadius 8 Cover，空串回退 bg_default_show
  - `Text(item.title)` fontSize 13，当前条（`item.bvid === currentBvid`）brandPrimary 否则 textPrimary，maxLines 2 Ellipsis，layoutWeight 1
  - `Text(StringUtil.parseSecondToVideoDuration(item.durationSec))` fontSize 11，当前条 brandPrimary 否则 textFaint
  - 失效条目（`item.invalid`）：行 opacity 0.4，onClick 无操作；有效行 onClick：`this.onEntryTap(item)` 后 `this.sheetVisible = false`
  - 行 padding 上下 8、divider 0.5 theme.divider
- `.onReachEnd(() => { PlaylistController.getInstance().appendNextPageForPanel(() => { this.refreshSnapshot(); }); })`
- `refreshSnapshot()` 私有方法：从 `PlaylistController.getInstance()` 取 `getEntriesSnapshot()`/`getCurrentIndex()`/`getTotalCount()` 更新三个 @State
- 面板头部：`Text(folderTitle 空→「收藏夹」)` fontSize 15 加粗居中，padding 12

导入：`PlaylistController`、`PlaylistEntry`（相对 `../../playlist/...`）、`StringUtil`、`theme`、UgcSeasonEpisode 不需要。组件顶部 Mulan PSL 版权头照抄 SeasonCard.ets。

- [X] **步骤 3.2：Index.ets 桶导出**

在 `common/src/main/ets/Index.ets` 组件导出区（PlayerView 等同级）增加：
`export { FavPlaylistBar } from './components/video/FavPlaylistBar'`

- [X] **步骤 3.3：check arkts 验证**

运行：`devecocli check arkts common/src/main/ets/components/video/FavPlaylistBar.ets common/src/main/ets/Index.ets`
预期：error 总数 = 242（零新增）。

- [X] **步骤 3.4：Commit**

```bash
git add common/src/main/ets/components/video/FavPlaylistBar.ets common/src/main/ets/Index.ets
git commit -m "feat(video): 收藏夹选集悬浮条与上拉面板组件"
```

### 任务 4：Video.ets 集成

**文件：**
- 修改：`product/phone/src/main/ets/pages/Video.ets`

- [X] **步骤 4.1：favSession 会话判定**

- 新增 `@State favSession: boolean = false;`（注释：收藏夹会话绑定，悬浮选集条显隐；合集会话/无会话为 false）
- `aboutToAppear` L99 `this.sessionActive = ...` 之后：`this.favSession = this.sessionActive && PlaylistController.getInstance().sessionFavMediaId() >= 0;`
- `onSeasonEpisodeTap` 内 `startSeasonSession` 成功后（`this.sessionActive = true;` 旁）：`this.favSession = false;`

- [X] **步骤 4.2：根布局包 Stack 渲染悬浮条**

- `build()` 根节点由 Column 改为 `Stack({ alignContent: Alignment.Bottom })`：原 Column（保留全部子节点与 .padding）为第一个子节点；第二个子节点：
```
if (this.favSession && this.isPortrait && !this.playerFullScreen) {
  FavPlaylistBar({
    folderTitle: PlaylistController.getInstance().sessionFolderTitle(),
    currentBvid: this.vInfo.bvid ?? '',
    onEntryTap: (entry: PlaylistEntry) => { this.onPanelEntryTap(entry); }
  }).margin({ left: 12, right: 12, bottom: this.navBarPad })
}
```
- 新增私有方法 `onPanelEntryTap(entry: PlaylistEntry): void`：`switching` 时 return；`entry.bvid === (this.vInfo.bvid ?? '')` 时 toast「当前正在播放」return；否则构造 `PlaylistEntry` 不可变副本后调既有 `this.switchToEntry(entry)`（复用 P0 修复后的单对象快照链路；面板点选不改排序/不动控制器 index——与合集选集「替换会话」不同，收藏夹会话内点选仅页内切歌）。注意：若 switchToEntry 签名要求特定入参形态，以现文件内实现为准适配，不改 switchToEntry 本体。

- [X] **步骤 4.3：check arkts 验证**

运行：`devecocli check arkts product/phone/src/main/ets/pages/Video.ets`
预期：error 总数 = 242（零新增；Video.ets 既有 18 个 error 保持不变）。

- [X] **步骤 4.4：Commit**

```bash
git add product/phone/src/main/ets/pages/Video.ets
git commit -m "feat(video): 收藏夹会话底部悬浮选集条集成与页内切歌接线"
```

### 任务 5：构建部署与真机走查

- [X] **步骤 5.1：双模块构建**

运行：`devecocli build --modules phone tablet`
预期：BUILD SUCCESSFUL。

- [X] **步骤 5.2：真机部署**

运行：`devecocli run --skip-build --module phone --device "54RUT25529005845"`
预期：安装启动成功。

- [X] **步骤 5.3：真机走查（hilog 清缓冲 + ui layout 转储取证）**

场景清单（对照 ui layout 文本转储验证，截图存 walkthrough-tmp/）：
1. 收藏夹「喜欢的歌」播放全部 → 视频页底部出现悬浮条（名称/第 x/共 n 个/进度/箭头）
2. 点悬浮条 → 上拉半屏面板背景变暗，列表含封面+标题+时长，当前条高亮且滚动定位
3. 面板点选另一视频 → 面板收起、切歌起播（hilog 链路干净：session released → getDanmaku → session created → DASH play）、悬浮条位置文案 +1
4. 面板点当前视频 → toast「当前正在播放」，不切歌
5. 面板滚动近底 → 追加下一页（条目数增长）
6. 失效视频行置灰不可点（夹内若有）
7. 合集视频页展开选集列表 → 行含封面缩略图、时长非 00:00（对照「纯音乐合集」8/29）
8. 点合集选集切集 → 悬浮条消失（favSession false），合集列表封面/时长正常
9. 非收藏夹入口（首页推荐点入）→ 无悬浮条
10. 全屏播放 → 悬浮条隐藏；退出全屏恢复

- [X] **步骤 5.4：走查通过后 Commit（如走查产生修复）**

修复提交信息按 `fix(video): ...` 风格。

---

## 自检记录

- 规格覆盖：设计文档目标 1（任务 3/4）、2（任务 3/4/5 场景 1-6）、3（任务 1）、4（任务 1 步骤 1.3）——全覆盖。
- 类型一致性：`SeasonArc`/`arc` 字段名任务 1 定义、任务 1.3 消费；`getEntriesSnapshot`/`getCurrentIndex`/`getTotalCount`/`hasMoreForPanel`/`appendNextPageForPanel`/`sessionFolderTitle` 任务 2 定义、任务 3.1/4.2 消费——一致。
- 审查重点映射：①任务 1.2 兜底链 ②任务 4.1 ③任务 2.1 锁+回调 ④任务 3.1 快照 ForEach ⑤任务 3.1 invalid 行——均有实现点，走查场景 4/6/8 钉住。

---

## 走查结果（2026-12-05，真机 nova 14 Ultra，API 26）

10 个场景全部通过。走查产生 3 类修复，已随 `ea722fd` 提交（每处均过 check 门禁 244=244 + phone/tablet 双模块构建）：

1. **失效判定漏判（严重）**：实测失效视频带 bvid 且 attr 无 0x200、仅 title='已失效视频'，原 `isFavMediaInvalid` 判定不生效，导致失效视频被「播放全部」当起播项。补占位标题兜底后，列表灰显/点击拦截/连播跳过/面板置灰/播放全部跳过五处同步恢复。
2. **悬浮条快照时机**：原「仅面板开/关时刷新」导致首帧「共 0 个」且切歌/自动连播位置不更新。改为挂载时（aboutToAppear）+ `@Prop @Watch('onBvidChanged') currentBvid` 双时机刷新。
3. **面板滚动定位**：sheet 未布局时 `scrollToIndex` 被吞。移入 bindSheet `onAppear` 回调（sheet 布局完成后执行），当前条目可靠置顶。

验证方式备注：封面类断言用截图像素采样（ui layout 转储不含非 clickable Image 节点）；toast 用行为证据（不切歌/面板收起/位置不变）+ 代码路径判定；置灰用 top 2% 亮度对比。证据截图存 `walkthrough-tmp/`（未跟踪）。
