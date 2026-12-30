# 切歌骨架屏占位设计（视频页内换源白闪修复）

日期：2026-12-30
状态：已确认（骨架屏占位方案）

## 背景

视频详情页页内换源（合集选集、收藏夹选集、自动连播）走 `switchToEntry`：
新视频详情预取完成后整体替换 `vInfo`，`VideoOverview` / `VideoReply` 经
`listEpoch` 翻转 if/else 分支销毁重建列表。重建瞬间新数据源只有
`VideoInfoView` / `VideoTopBar` 两条占位 + 空评论源，评论/相关接口回包前
列表区为纯白块（实测 0.3~0.8s），形成"切歌白闪"。

点相关推荐进入新视频页是整页滑入转场（Navigation push），属正常动画，不在本设计范围。

## 目标

- 页内换源后，相关/评论列表在数据未就绪时显示骨架占位，白块变为明确的"加载中"。
- 数据回包后骨架无缝让位给真实内容，行高接近避免列表跳动。
- 首次进入视频页同样受益（骨架替代白块）。

## 非目标

- 不改播放器黑屏加载（起播 loading 已有"加载中…"遮罩）。
- 不改相关推荐点击的页面转场动画。
- 不改数据源结构、不改 `listEpoch` 销毁重建机制。
- 不做 shimmer 动画（静态灰块，省电且避免视觉干扰）。

## 备选方案

1. **骨架屏占位（选定）**：加载中渲染固定数量的灰色骨架行，数据到达自然替换。
   改动小（两个组件 build 分支），无状态机重构，风险低。
2. 旧内容驻留：旧评论/相关继续显示到新数据就绪再整体替换。无空白但存在
   "新标题配旧列表"的错位窗口，需要双源切换逻辑，改动与感知成本更高。
3. 原地平滑替换：去掉列表销毁重建，稳定数据源增量更新。视觉最佳但需重构
   `VideoOverview` / `VideoReply` 的 LazyForEach 数据绑定，回归风险最大。

## 设计

### VideoOverview（相关列表）

- 在 `List` 内、条件失败/空态 `ListItem` 之前追加骨架分支：
  `if (!this.mRelatedLoaded) { ForEach 4 条骨架行 }`。
  `mRelatedLoaded=false` 覆盖切歌重置与首载；失败时 `mRelatedLoaded=true`，
  骨架自动让位给既有"推荐加载失败/重新加载"。
- 骨架行结构：`Row`（左 50% 宽 16:9 圆角灰块 + 右 Column 两条灰条），
  与 `PopularItemView`（左右各 50%、16:9 封面）行高一致；颜色
  `theme.surfaceSoft`（块）与 `theme.divider`（条）。
- 置顶的 `VideoInfoView` / `VideoTopBar` 占位项不受影响，信息区仍即时更新。

### VideoReply（评论列表）

- 在评论列表块内追加骨架分支：`if (!this.mReplyLoaded) { ForEach 4 条骨架评论 }`。
  骨架项使用固定 key（如 `skeleton_0..3`）。
- 骨架结构：`Row`（32 圆头像灰块 + 右 Column 三条灰条），与 `ReplyItemView`
  头像尺寸（32）行高接近。
- 空态/失败态判定不变：骨架仅在未加载时显示，加载完成后由既有
  "暂无评论/评论加载失败"接管。

### 状态来源

复用页面既有 `@Link mRelatedLoaded` / `@Link mReplyLoaded`：
`loadVideoData()` 切歌时置 false → 骨架出现；接口回包置 true → 骨架消失。
不新增状态。

## 约束

- ArkTS 严格模式（无 untyped object literal、显式类型）；V1 状态管理。
- 骨架颜色必须走主题 token，深浅色与三套皮肤下可读。
- 静态渲染，不加动画定时器。

## 验收标准

- 合集选集/收藏夹选集/连播页内切歌：相关与评论区显示骨架行，回包后无白块、
  无明显跳动。
- 首进视频页：加载期显示骨架。
- 弱网失败：骨架 → "评论加载失败/推荐加载失败 + 重试"正常切换。
- 深浅色/皮肤下骨架可见且不刺眼。
- `devecocli check arkts` 无新增诊断，`devecocli build --modules phone tablet` 通过。
