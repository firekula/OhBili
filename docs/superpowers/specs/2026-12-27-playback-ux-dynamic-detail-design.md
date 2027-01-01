# 播放体验与动态互动增强 设计文档

**Created**: 2026-12-27
**Status**: Approved（2026-12-27）；v0.11.2 重播收敛修订（2026-12-31）
**Input**: 用户反馈 6 项播放/动态体验问题（网络慢卡住无提示、无字幕、动态底栏不可点、播放页三图标配色不一致、分享格式、偶发起播卡加载）

## Overview

一次性补齐 OhBili 视频播放的「弱网可感知 / 字幕可用 / 异常可恢复」能力，并让动态页底部互动栏真正可用；顺带统一播放页操作图标配色与分享文案格式。

## Intent / Why

- 弱网下播放器黑屏转圈且无任何进度提示，用户不知道是在加载、缓冲还是已经卡死。
- B 站 `player/v2` 已下发 CC 字幕与 AI 字幕，当前客户端完全没有消费，功能缺失。
- 动态页底部「转发/评论/点赞」是静态装饰，点击无反馈，属于明显可用性缺口。
- 播放页 7 个操作图标来自三套资源（PNG 固有色 `#565656`/`#61666D`、SVG 固有色 `#333333` + 一处 `fillColor`），深浅色与皮肤下观感不一致。
- 分享只复制裸链接，不符合站内「【标题】+ 链接」惯例。
- 偶发起播永久卡加载：真机日志证实 21:44:25 以本地 DASH MPD 起播后 AVPlayer 长时间未 prepared，直到 21:49:59 报 5400106 才自动回退 durl 播放，期间无超时、无提示、无恢复入口。

## Goals

1. 弱网/缓冲/起播慢都有明确反馈：缓冲中胶囊、进度条缓冲进度、加载超时提示。
2. 支持 UP 主 CC 字幕与 B 站 AI 字幕：列表 + 语言切换 + 关闭，底部浮层渲染。
3. 动态页「评论 / 点赞 / 分享」真实可用，新增动态详情页承载评论。
4. 播放页 7 个操作图标颜色统一，随主题/皮肤/选中态变化。
5. 分享文案改为「【标题】+ 链接」。
6. 起播挂起有看门狗与自动恢复路径，不再无限转圈。

## Non-Goals

- 不做字幕投稿/字幕样式设置（仅字号随系统、固定底部居中）。
- 不改播放列表/播放记忆/弹幕渲染逻辑。
- 不实现动态转发（转发按钮沿用分享复制链接）。
- 不接入番剧字幕（番剧 playurl 链路无字幕数据）。

## Constraints

- ArkTS API 26，状态管理沿用 V1（@State/@Link/@Prop/@StorageLink），不引入 V2。
- 播放器为系统 AvPlayer（`common/src/main/ets/player/AvPlayer.ets`），DASH 经 `LocalDashServer` 本地代理。
- 网络请求统一走 `TaskManager`（taskPool）+ `ApiManager`（主线程聚合），WBI 签名用现有 `WbiSigner`。
- 验证门禁：`devecocli check arkts` + `devecocli build --modules phone tablet`，真机 nova 14 Ultra 复核。

## Approaches

### 1) 缓冲/加载反馈

- 方案 A（选定）：扩展 `IPlayer` 增加 `bufferingUpdate` 回调；PlayerView 用「缓冲中 xx%」胶囊 + 进度条三层 Stack（底色/已缓冲/播放进度）；loading 遮罩从静态图改为 LoadingProgress + 文案。
- 方案 B：只加一个转圈，不显示缓冲进度 —— 信息量不足，弱网仍像卡死。
- 方案 C：自建下载器统计缓冲 —— 与 AVPlayer 内部缓冲重复，成本高。

### 2) 字幕

- 方案 A（选定）：`x/player/wbi/v2` 取 `subtitle.subtitles`（CC 与 AI 同列表），拉取 `subtitle_url` 的 JSON body，前端 250ms ticker 匹配当前句，在播放器底部居中渲染文本浮层；三点菜单加「字幕选择」入口 + 语言选择弹层（受手机竖屏控制行宽度限制，控制栏胶囊方案未采用）。
- 方案 B：AVPlayer `addSubtitleFromFd` 外挂 SRT —— 只能播放前设置，DASH/切集/切清晰度场景受限，样式不可控。
- 方案 C：只显示第一条字幕、无切换 —— 不满足「UP 主字幕 + 自动字幕」并存的选择需求。

### 3) 动态互动

- 方案 A（选定，用户确认）：新增「动态详情页」，上半部分展示动态内容，下半部分为评论列表 + 评论输入；动态卡片底栏评论 → 该页，点赞 → 动态点赞接口（乐观更新），分享 → 剪贴板。
- 方案 B：底部评论弹层 —— 与页面内滚动/输入法冲突更多，且无法承载长评论。
- 方案 C：只做 toast 占位 —— 不解决实际问题。

### 4) 图标配色

- 方案 A（选定）：7 个图标统一用 `colorFilter` 4×5 矩阵染色（默认 `theme.textPrimary`，选中 `theme.brandPrimary`），一次消除 PNG/SVG 固有色差异与 `fillColor` 只对 SVG 生效的问题。
- 方案 B：重做 7 套 SVG 资源 —— 资源改动大，仍需逐状态配色。

### 5) 分享格式

- 方案 A（选定，用户确认）：视频 `【标题】https://www.bilibili.com/video/{bvid}`；动态 `【作者】正文摘要 https://t.bilibili.com/{id_str}`。
- 方案 B：保持裸链接 —— 不符合诉求。

### 6) 起播卡加载

- 方案 A（选定）：起播看门狗（15s）+ 补全所有漏 catch + DASH 一次自动回退 durl + 失败收敛到重试遮罩。
- 方案 B：只加超时提示 —— 弱网能提示但不能自愈。
- 方案 C：放弃 DASH 改回 durl —— 丢高清能力，倒退。

## Design

### A. 播放器基础设施（common/player）

1. `IPlayerCallback.ets` 增加 `BufferingKind` 枚举（START/END/PERCENT/CACHED_DURATION）与 `OnBufferingUpdateCallback`；`IPlayer` 增加 setter。
2. `AvPlayer.ets`：
   - 注册 `bufferingUpdate` 事件，透传 kind/value；
   - `createAVPlayer()` 失败时 reject（不再永挂 Promise）；
   - `prepare()` 失败时 `updateState(IPlayStatus.ERROR)`，交由上层恢复。

### B. PlayerView（common/components/video/Player.ets）

1. 状态：`mBuffering`、`mBufferPercent`、`mLoadSlow`（>5s 提示弱网）。
2. 起播看门狗：`initPlay/switchSource` 开始时启动 15s 定时器；PREPARED/PLAY/ERROR/DONE 清除。超时：DASH 激活且未回退 → `fallbackFromDashOnError()`；否则隐藏 loading、显示重试遮罩并 toast「加载超时，请检查网络」。v0.11.2 起重播（`onReplay`）同样纳入看门狗；断网时重播直接收敛到重试遮罩并提示「网络已断开，请检查网络连接」（原 complete 态 `play()` 画面冻结在末端帧且无反馈）。
3. `fetchDurlPlay`、`getBangumiPlayUrl` 补 `.catch` 收敛到重试遮罩；`requestPlayUrl` 系列用 12s 超时竞速（taskPool 可能不 settle）。
4. UI：
   - loading 遮罩：LoadingProgress + 「加载中…」（超过 5s 追加「网络较慢，请稍候」）。
   - 缓冲胶囊：`mBuffering && 非 loading` 时居中显示「缓冲中 42%」+ 小转圈，`hitTestBehavior(Transparent)`。
   - 进度行 Slider 改为三层 Stack：全量灰轨 / 已缓冲白轨 / Slider（透明轨），缓冲比例来自 `CACHED_DURATION`。
5. 字幕：
   - 新增 `requestPlayerSubtitles(bvid, cid)`（ApiManager，WBI + `requestPlayerV2`，8s 超时）与 `requestSubtitleBody(url)`（TaskManager taskPool，补 `https:` 前缀、UA/Referer）。
   - 解析 `{ body: [{from,to,content}] }` 为 `SubtitleCue[]`；250ms ticker 按 `player.getCurrentTime()` 匹配当前句。
   - 默认策略：AppStorage `ohBiliSubtitleLang`；未设置时自动选中「最佳中文字幕」并开启；用户关闭后写入空串记忆不再自动开。
   - 最佳中文字幕判定：`lan` 小写后以 `zh` 或 `ai-zh` 开头视为中文；优先人工 CC（`ai_type=0`/`type=0`），否则 AI 中文；都没有则保持关闭。
   - 记忆语言在当前视频不存在时：回退最佳中文字幕（没有则关闭），不修改记忆值。
   - 三点菜单「字幕选择」入口（受手机竖屏控制行宽度限制，胶囊方案未采用）：关闭 + 各语言（AI 字幕带「AI」标记）；无字幕时菜单行右侧显示「本视频暂无字幕」。
   - 文本浮层位于视频底部居中（控制栏上方、弹幕区之下），白字 + 黑描边/阴影，最大宽度 90%，最多两行。
6. 分享（VideoTopBar.ets）：`【${vInfo.title}】https://www.bilibili.com/video/${vInfo.bvid}`。

### C. 动态互动（common/components/dynamic + 新页）

1. 模型/接口：
   - `DynamicItem` 增补分享所需字段（已有 `id_str`/`module_author`/`desc` 足够）。
   - `ApiManager.requestDynamicReply(oid, next, sort)` → `requestReply(oid, next, 11, sort)`。
   - `ApiManager.requestDynamicLike(idStr, up)` → 新 `TaskManager` 任务，POST `x/dynamic/feed/dyn/thumb`（csrf、`dyn_id_str`、`up=1/0`）。
   - `requestReplyAction/Add/Del` 增加可选 `type`（默认 1，动态传 11）。
2. `DynamicItemView`：
   - 新增可选回调 `onComment/onLike/onShare` 与 `@Prop detailMode`（详情页隐藏底栏/点击整体不跳转）。
   - 底栏三分栏全部可点：评论 → 详情页；点赞 → 登录校验 + 动态点赞 + 计数/选中态更新；分享 → `【作者】摘要 https://t.bilibili.com/{id_str}`。
   - 内容区点击进入动态详情页；作者头像/昵称保留原有进空间入口（独立点击，不进入详情）。
   - 点赞初始态读 `module_stat.like.status`（1=已赞，模型补字段），点击后同步写回 `DynamicItem`，LazyForEach 回收/刷新后状态不丢。
   - 分享摘要取值顺序：`desc.text` → `opus.title/summary` → `archive.title` → `article.title` → `pgc/ugc_season/live.title`，超过 40 字截断加「…」；全部为空时省略摘要。
   - 动态页（Moments）与用户空间动态标签（UserSpace）均不注入回调，直接复用 `DynamicItemView` 内置默认行为（评论跳详情 / 点赞 / 分享）。
3. 新页 `DynamicDetail.ets`（仅 phone 注册 main_pages；tablet 动态页为登录占位无入口，common 组件仍随 tablet 编译）：
   - 顶栏返回 + 标题「动态详情」；上半部分复用 `DynamicItemView(detailMode)`；下半部分评论列表（复用 `ReplyItemView`，分页加载/下拉刷新）+ 底部输入栏（发评论、回复顶级评论）。
   - 评论点赞/点踩/删除/楼中楼回复全部可用：`requestReplyAction/Add/Del` 的 `oid` 类型放宽为 `number | string`（`String(oid)` 下发；视频 aid 行为不变），评论写接口统一增加 `type` 参数（视频 1、动态 11），规避 19 位 `id_str` 转 number 丢精度。
   - 评论数据源按动态 oid 隔离（`DataSourceManager.getReplySource(oid)`）。

### D. 图标统一（VideoTopBar.ets）

- 新增工具函数 `ResUtils.tintMatrix(color: string): number[]`（4×5 矩阵，RGB 全零 + 目标色偏移，保留 Alpha），经 `new ColorFilter(...)` 应用到 `colorFilter`。
- 7 个图标（赞/踩/币/藏/分享/稍后再看/缓存）统一 `.colorFilter(new ColorFilter(ResUtils.tintMatrix(选中 ? theme.brandPrimary : theme.textPrimary)))`；删除 `fillColor`。

## Decisions made by user

- 字幕范围：字幕列表 + 语言切换（CC 与 AI 同列表）。
- 动态评论形态：新建动态详情页。
- 分享格式：视频【标题】+链接；动态【作者】+摘要+链接。

## Decisions made by builder (my calls)

- 首次播放自动开启第一条中文字幕（用户关闭后记住关闭）。
- 缓冲进度条采用 Slider 下层三层 Stack，不改 Slider 交互。
- 动态点赞接口使用 `x/dynamic/feed/dyn/thumb`（`up=1/0`），失败回滚并 toast。
- 看门狗 15s、playurl 超时 12s，可通过常量调整。

## Verification

1. `devecocli check arkts`（全部改动 .ets）与 `devecocli build --modules phone tablet`。
2. 真机：弱网（网络模拟）起播观察 loading 文案、缓冲胶囊与缓冲条；断网进入视频应 15s 内出现重试遮罩。
3. 真机：带 CC/AI 字幕视频验证字幕显示与切换；无字幕视频提示。
4. 真机：动态页评论→详情页、发表/点赞评论；动态点赞/分享；视频动态进入详情再进视频。
5. 真机：7 图标在浅色/深色/三套皮肤下颜色一致；分享粘贴板内容格式正确。
6. 日志确认 DASH 挂起时看门狗触发并回退 durl（不再出现 5 分钟黑屏）。

## Implementation notes

- 字幕入口最终放在播放器三点菜单「字幕选择」，未做控制栏「字幕」胶囊：手机竖屏控制行宽度不足以稳定容纳胶囊，菜单行右侧直接展示当前语言/「本视频暂无字幕」。
- 动态点赞接口实现为 `x/dynamic/feed/dyn/thumb`（原设计稿写 `x/dynamic/feed/dyn/like`，以实际接口为准），参数为 `dyn_id_str` + `up=1/0` + csrf。
- 字幕语言偏好为会话级记忆：仅存 AppStorage `ohBiliSubtitleLang`，同一次运行内跨视频生效，重启应用不保留（未接 Preferences/PersistentStorage）。
- D 节图标统一在 v0.9.0 只解决了「颜色」：`colorFilter` 能把固有色统一到 textPrimary/brandPrimary，但「稍后再看」「缓存」当时仍是细描边 SVG（2px 空心表盘 + 发丝箭头），细线抗锯齿后在同等色调下观感偏灰偏轻，与左侧实心 PNG（赞/踩/币/藏/分享，字形墨量 52%–70%）不是一种风格。v0.11.7 将两者替换为同规格实心 66px PNG（实心表盘挖空指针、粗杆下载箭头 + 托盘），canvas 与字面尺寸对齐其余五个，染色仍走同一 `colorFilter`；真机逐格取均值为 `#D6`–`#DC`，选中态 brandPrimary 染色同样生效（详见 v0.11.7 变更记录）。
