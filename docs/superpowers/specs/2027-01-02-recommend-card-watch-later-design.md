# 推荐卡片三点菜单「稍后再看」开关

## 需求

推荐流视频卡片右下角三点菜单新增「稍后再看」：点击即加入稍后再看；若该视频已在稍后再看中，菜单项显示「从稍后再看移除」，点击移除。效果与播放页 `VideoTopBar` 的稍后再看一致（未登录先引导登录、成功/失败 toast）。

## 现状

- 三点菜单只在 `common/src/main/ets/components/home/RecommendItem.ets` 的 `DislikeMenuBuilder`，当前两项：「不感兴趣」「不看该 UP 的视频」。手机、平板 Recommend 页共用此卡片，空间投稿等场景不显示菜单。
- 播放页逻辑在 `common/src/main/ets/components/video/VideoTopBar.ets:346`：未登录跳登录 → aid 缺失经 `archive/stat` 兜底 → 按状态调 `ApiManager.addWatchLater/removeWatchLater` → toast。
- 列表数据源 `WatchLaterDataSource`（`DataSourceManager.getWatchLaterSource()`）由 `requestWatchLater()` 全量写入；推荐接口条目只有 `id`（av 号）没有 `aid` 字段。

## 方案（已选定 A）

只改 `RecommendItem.ets`，页面零改动：

1. 菜单首项文案由 `WatchLaterDataSource` 按 bvid 实时判断（菜单每次打开重建，无需额外状态装饰器）。
2. 点击：未登录 → `NavHelper.goLogin()`；aid 取 `item.aid`，缺失时 `StringUtil.bv2av(bvid)` 离线推导（推荐接口无 aid，免去播放页的 archive/stat 请求）。
3. 成功路径同步数据源：加入时按卡片信息构造 `WatchLaterItem` push；移除时按 bvid `deleteData`，保证再次打开菜单文案正确。
4. 首次加载：卡片 `aboutToAppear` 以模块级标志只拉一次 `requestWatchLater()`（仿 `VideoTopBar.aboutToAppear`），保证第一次打开菜单状态正确；三点图标点击时按 20 秒 TTL 后台刷新，覆盖「播放页加过再回首页」等外部变更。
5. toast 文案与播放页一致：「已加入稍后再看 / 已从稍后再看移除 / 加入稍后再看失败，请重试 / 移除失败，请重试」。

## 边界与取舍

- 列表请求失败或未返回时按「未加入」显示，重复加入由 B 站接口幂等兜底。
- 外部变更（播放页、稍后再看页）在刷新 TTL 内可能短暂滞后，下次打开菜单或 TTL 到期后修正。
- 未采用「卡片回调 + 页面实现」方案：手机/平板各写一份重复逻辑，且列表变化需页面驱动刷新。

## 验证

- `devecocli check arkts` + `devecocli build --modules phone tablet`。
- 模拟器/真机：未登录点击跳登录；已登录点击加入并 toast；再次打开菜单显示「从稍后再看移除」，点击移除；稍后再看页能按预期出现/消失该视频。

## 实施记录（2027-01-02）

- 状态刷新按用户选择「1+2」增强：菜单文案先按缓存即时显示，每次打开菜单（bindContextMenu / 菜单 onAppear）都后台强制刷新；20s TTL 仅保留给卡片首现预取（在途请求去重）。另加 15s 本地加入/移除覆盖并在刷新成功后回放，避免晚到的服务端快照回滚刚操作的结果。
- 修复 `StringUtil.bv2av` 大 aid 截断（超出「只改 RecommendItem.ets」约束，经裁决属根因必修）：原实现用 JS 32 位位运算，BV1s91fzgEr1 真实 aid 117864505809623 被算成 2013272791，加入稍后再看的视频在稍后再看页 404 不显示；改为 51 位安全的算术取模 + 逐位异或，4 组样例（含 2 个大 aid）验证通过。
- 验证设备：phone 真机 nova 14 Ultra `54RUT25529005845`（tablet 模拟器 hdc 长期 Offline，按裁决改用真机走查，tablet 侧仅保证编译通过）；未登录门禁在 Mate 90 Pro 模拟器（未登录态）验证跳「扫码登录」；断网验证需「关闭 WLAN + 飞行模式」双关（仅 `svc wifi disable` 时蜂窝仍在网，请求会成功）。
- 真机实测：加入 → toast「已加入稍后再看」、菜单翻「从稍后再看移除」、稍后再看页出现该视频；移除 → 菜单回「稍后再看」、稍后再看页消失；断网点击 → toast「加入稍后再看失败，请重试」且菜单文案不变，恢复网络后加入成功；空间投稿页卡片无三点图标、长按无菜单、点击正常进视频页。
- 遗留：tablet 专属布局下的菜单交互未在设备上肉眼确认；15s 本地覆盖窗口内极端时序可能显示覆盖态而非服务端真实态。
