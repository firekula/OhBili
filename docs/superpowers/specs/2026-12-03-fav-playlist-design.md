# 收藏夹连播与合集播放 设计文档

日期：2026-12-03
状态：待批准

## 意图与原因

用户的主要使用场景：**把收藏夹当歌单**。从收藏夹一键发起连播，按收藏顺序（或用户调整的排序）自动播下一个；视频属于合集（UGC season）时，播放页下方显示合集信息与可展开收起的选集列表，播放行为同样受播放模式控制；播放模式四档：列表顺序播放、列表循环、单曲循环、不自动连播。

参考项目（见 AGENTS.md）：PiliPlus 的播放列表控制器与播放模式、BiliPai 的视频详情页合集展示。本项目为 HarmonyOS ArkTS 实现，只借鉴交互模式，不移植代码。

## 现状（已勘明）

- `FavDetail.ets`：收藏夹内容分页列表（20/页），点单条构造 `BaseVideo` 跳 `pages/Video`；无排序控件、无连播。
- `Video.ets`：单视频页。`PlayerView`（`Player.ets`，约 3200 行）基于 AvPlayer，播完（`IPlayStatus.DONE`）显示重播按钮，无任何连播机制。
- **关键先例**：番剧切集已实现页内换源——`onBangumiEpChanged`（`Player.ets:1241`）：切集前上报旧集进度 → 重置进度/弹幕分段 → `player.switchSource()` 换源起播。视频连播复用此链路。
- `ViewResponse.ts` 无 `ugc_season` 字段；B 站 view 接口（`x/web-interface/view`）实际返回 `ugc_season`（含 `sections[].episodes[]`，每项含 aid/bvid/cid/title/cover/duration）。
- 收藏夹内容接口 `fav/resource/list` 支持 `order=mtime|view|pubtime`，无正倒序参数：mtime 默认最新收藏在前。**"最早收藏优先"需先拉末页再倒翻页实现**（响应含 `info.count` 可算总页数）。

## 目标

1. **收藏夹播放**：`FavDetail` 增加"播放全部"入口与排序控件（收藏时间最新/最早优先、最多播放、最新投稿；名称排序已确认不做）；按排序连播，懒加载分页（接近页尾时预取下一页）。
2. **全局播放列表控制器 `PlaylistController`**（common 模块单例）：持有播放列表（来源类型：收藏夹/合集/单视频）、当前索引、播放模式；提供 `next()/prev()/playAt(index)/setMode()` 等；失效视频自动跳过并 toast。
3. **页内连播**：视频播完由控制器算出下一个，`Video.ets` 解析新视频详情（view 接口取 cid 等）后经 `@Prop @Watch` 传入 `PlayerView` 换源，**不换页面、栈不增长**；评论/相关/收藏状态等随切换重拉。
4. **合集支持**：扩展 `ViewResponse` 模型；播放页"简介"区（VideoInfoView 与操作栏之间）插入合集卡片——合集标题、当前集/总数、进度条、可展开收起的选集列表，当前集高亮；点选集切集并把播放列表来源切到合集，此后连播在合集内进行；未点选集时保持原列表来源（收藏夹连播时合集卡片仅作展示与手动选集入口）。
5. **播放模式四档**：列表顺序（播完列表末尾停止）、列表循环（末尾回到开头）、单曲循环、不自动连播（播完显示重播按钮，即现状行为）；播放器控制栏加模式按钮四态循环点选，toast 提示当前模式；全局持久化（AppStorage 键 + 现有偏好存储）。

## 非目标

- 听视频/黑胶模式、独立播放队列管理页。
- 稍后再看、历史记录、相关推荐的连播（控制器设计上可复用，本期不接）。
- 收藏夹列表（夹与夹之间）的排序管理。
- 平板端（tablet）适配，本期仅 phone。

## 反目标

- 连播导致页面栈增长或每次切歌整页转场重建（必须页内换源）。
- 后台连播中断（DONE 触发切换不得依赖前台可见）。

## 约束

- ArkTS V1 状态管理（现有 Video 页生态为 `@State/@Link/@StorageLink`，不引入 V2 混用）。
- 播放器实例单份：换源走 `player.switchSource`，不销毁重建 PlayerView。
- 新视频 cid 未知时（收藏夹/合集跳转）必须先调 view 接口解析 aid/cid 再换源；解析失败跳过该条并取下一个。
- 跨页排序（"最早收藏优先"）依赖 `info.count` 先算末页，倒序翻页；中途新增收藏导致的页漂移接受静默容错。

## 实现方案（已选定 B）

- **方案 A：连播叠新页**——改动最小，但歌单场景栈无限增长、切歌转场闪烁。已弃。
- **方案 B（选定）：页内换源 + 全局 PlaylistController**——PiliPlus 模式。控制器集中管理列表/索引/模式；播放页热切 vInfo 并复用番剧切集换源链路。改动大但歌单体验正确，控制器后续可复用到其他列表入口。
- **方案 C：router.replaceUrl 替换当前页**——栈不增长但每次整页重建，体验介于两者之间，未采纳。

### 关键流程设计

**发起播放**：`FavDetail` "播放全部" → `PlaylistController.loadFromFav(mediaId, order)` 构建列表元信息（懒加载，不拉全量）→ 跳 `pages/Video`（参数带播放会话标识）→ `Video.ets` 从控制器取当前条目起播。

**播完切换**：`PlayerView` 到达 `DONE` → 经回调通知 `Video.ets`（PlayerView 保持对控制器无感知）→ 控制器按模式算下一索引（单曲循环 → 重播当前；不自动连播 → 不动）→ `Video.ets` 拉新视频 view 详情 → 更新 vInfo、经 `@Prop @Watch` 驱动 PlayerView 换源 → 评论/相关/点赞态等重拉。切走前沿用番剧切集的旧视频进度上报。

**合集卡片**：`Video.ets` 起播时若 view 响应含 `ugc_season` 则渲染合集卡片；选集点击 → `PlaylistController.loadFromSeason(season, clickedIndex)` → 走同一换源流程。

**收藏夹排序**：排序控件变更 → 重拉第一页并重置列表；"最早收藏优先"首次先请求一页拿 `info.count` 算末页，从末页倒翻。

### 留给建造者决定的细节

- `PlaylistController` 与 `Video.ets` 之间的具体通信形态（回调 vs StorageLink 键）——遵循现有代码风格择一。
- 合集卡片视觉细节（对齐 B 站官方/BiliPai 风格、沿用现有 theme 令牌）。
- 预取下一页的触发阈值与并发锁实现。

## 风险

- `PlayerView` 换源路径的状态重置面较广（弹幕、清晰度表、AVSession 元数据、后台任务、DASH 会话），漏重置项需逐项核对番剧切集链路。
- "最早收藏优先"倒翻页与连播懒加载交织，边界（仅一页、末页不满页）需测试覆盖。
- view 接口解析新视频详情是切换链路上的串行请求，弱网下切歌延迟明显——接受（B 站官方同构），加载态沿用现有 loading 遮罩。
