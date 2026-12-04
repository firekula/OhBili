# 收藏夹选集面板 + 合集列表封面/时长修复 设计文档

日期：2026-12-05
状态：已批准（对话内确认，方案与设计一并批准）

## 意图与原因

播放页目前只有「合集（ugc_season）」列表入口；从收藏夹连播时用户无法挑选夹内
其他视频，只能靠上一曲/下一曲线性移动。用户要求：仿合集卡片布局，在视频页最底部
加一个悬浮条，点击上拉半屏菜单（背景变暗）列出收藏夹条目供点选切歌。

同时修复合集选集列表的两个显示问题：列表项无封面、右侧时长恒为 00:00。

## 目标

1. 收藏夹播放会话期间，视频页（竖屏、非全屏）底部显示选集悬浮条：
   收藏夹名 + 「第 x/共 n 个」+ 细进度条 + 上拉箭头。
2. 点击悬浮条上拉 `bindSheet` 半屏弹层（背景变暗），列表行 = 封面(16:9) + 标题 +
   时长，当前播放条高亮；点选页内切歌并收起；点当前条 toast「当前正在播放」；
   失效视频置灰不可点；滚动近底自动预取下一页追加；打开时自动滚到当前播放条。
3. 合集选集列表行加封面缩略图，时长显示正确。
4. 合集会话 PlaylistEntry 的 cover/durationSec 一并修正（同一数据源缺陷）。

## 非目标

- 不移动/移除简介区合集卡片（仍留在原位，仅改其列表行内容）。
- 菜单为纯选择器：不放取消收藏、排序切换等操作。
- 不做收藏夹封面透传（悬浮条不显示封面）。
- 番剧选集页不动。

## 根因（已用真实接口响应验证）

B 站 view 接口 `ugc_season.sections[].episodes[]` 无顶层 `cover`/`duration` 字段：
封面在 `ep.arc.pic`，时长在 `ep.arc.duration`（秒）。当前模型只声明顶层字段，
运行时恒为 undefined → 无封面 + 00:00。合集会话 `entryFromEpisode` 同样受影响。

## 实现方案

考虑过的方案：
- A（选定）：模型加 `arc` 嵌套（pic/duration），读取处统一 `ep.arc?.pic ?? ep.cover`
  式兜底。单一改动点，合集卡片与合集会话条目同时受益。
- B：在 ApiManager 响应落库时做字段搬移（arc.pic → cover）。否决：模型与真实
  响应结构不一致，后续对照排查困难。

悬浮条与菜单实现：
- 新组件 `FavPlaylistBar`（common/components/video/）：条头（Row：名称/位置文案/
  Progress/箭头）+ `bindSheet` 弹层（List 行：Image 封面 + 标题 + 时长）。
- 数据：`PlaylistController.startFavSession` 增加 `folderTitle: string` 参数并存储，
  暴露 `sessionFolderTitle()`/`getEntries()`/`getCurrentIndex()`（或等价只读访问）；
  预取复用既有 `FavPager` 逻辑，暴露触发入口。
- `Video.ets`：竖屏非全屏且 favMediaId ≥ 0 时渲染悬浮条（Stack 底部对齐悬浮于
  Tabs 内容之上）；点选回调走既有 `switchToEntry`（单对象快照链路）。
- `FavDetail.ets`：启动会话时传入收藏夹名。

## 约束

- ArkTS V1 状态管理；禁 any/unknown/as 断言（豁免同既有约定）。
- 文案与既有风格一致（「当前正在播放」toast 复用合集选集同款文案）。
- 验证：check arkts 零新增 error（对 f2baced 基线 242，作用域 phone+common）→
  双模块 build → 真机走查。

## 留给实现的决定

- 悬浮条与 Tab 内容的层叠细节（遮挡高度、阴影/圆角样式）按主题变量微调。
- 预取触发的滚动阈值（建议复用 PREFETCH_REMAINING=3 的语义）。
- bindSheet 高度 detents 取半屏（约 50%）。
