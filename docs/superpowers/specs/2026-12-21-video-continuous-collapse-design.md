# 竖屏/非横屏视频连续折叠 设计

日期：2026-12-21
状态：已批准并已实现（真机 nova 14 Ultra 验证通过，2026-12-24）

## 意图

竖屏视频按原始比例渲染时，播放器高度远大于横屏视频，把下方评论/推荐挤到屏幕外，用户必须先回到顶部才能操作。

目标：

- 用户在下方评论或推荐区域上滑时，视频随滚动连续缩小，直到高度等于同宽横屏视频（16:9）。
- 收起后评论/推荐可以正常滚动。
- 在内容顶部下拉时，视频先连续放大回原比例，再触发下拉刷新。
- 其他窄于 16:9 的比例同样适用；16:9 及更宽的视频不参与折叠。

## 方案选择

采用**连续跟手折叠**（用户已选）：

- 视频作为页面顶层覆盖层，高度由父级 Scroll 的偏移连续驱动。
- 父级 `Scroll` 内放一个固定高度的占位 + Tabs；子列表通过 `nestedScroll` 把向上滚动优先交给父级，父级收满后子列表才滚动。
- 不使用拖拽条，不改播放器现有亮度/音量手势。

否决的方案：

- 首次上滑一次性吸附折叠：手感不是连续跟手，不满足用户要求。
- 上下滑直接切换：与正常滚动/下拉刷新冲突，手感更差。
- 播放器上手势缩放：与现有单指亮度/音量手势冲突。

## 布局结构

页面内容改为：

```
Stack(TopStart) {
  Scroll(pageScroller) {
    Column {
      Blank().height(expandedH)          // 占位，被视频覆盖
      Column {
        SlideTabBar()
        Tabs(height: tabsH - 40)          // 评论/推荐
      }.height(tabsH)
    }
  }.onDidScroll(更新 headerOffset)

  PlayerView(height: expandedH - headerOffset)   // 顶层视频覆盖
  if (replyItem != null) { ReplyDetail 覆盖层 }   // 从当前视频高度往下
}
```

关键量：

- `pageW`、`pageH`：页面内容区宽高（沉浸式避让后的可用区域）。
- `ratio = aspRatio`：视频原始宽高比，来自 `PlayerView` 的 `OnSizeChange`。
- `naturalH = pageW / ratio`。
- `collapsedH = pageW / max(ratio, 16 / 9)`。
- `expandedH = min(naturalH, pageH - 96)`：保留至少 96vp 的下方内容，避免极端长视频把 Tabs 完全盖住。
- `range = max(0, expandedH - collapsedH)`。
- `tabsH = pageH - collapsedH`：收满时 Tabs 恰好填满剩余空间。
- `headerOffset = clamp(scrollOffset, 0, range)`。
- 视频覆盖层高度 = `expandedH - headerOffset`。

Scroll 内容高度 = `expandedH + tabsH`，滚动范围刚好是 `range`。视频覆盖层始终盖住占位；Tabs 顶部正好贴在视频底部，不出现双倍位移。

## 手势与嵌套滚动

- `VideoOverview` 的 `List` 和 `VideoReply` 的 `List` 增加：

```ts
.nestedScroll({
  scrollForward: NestedScrollMode.PARENT_FIRST,
  scrollBackward: NestedScrollMode.SELF_FIRST
})
```

- 向上滚动：父 Scroll 先滚，视频连续缩小；到 `range` 后子 List 才滚动。
- 向下滚动：子 List 先回到顶部，然后父 Scroll 回滚，视频连续放大；到 0 后不再变化。

## 下拉刷新协调

`VideoReply` 内部是 `PullToRefresh + List`，它的并行 Pan 手势会和父级展开冲突。处理：

- 页面给 `VideoReply` 传 `@Prop headerExpanded: boolean`（`headerOffset <= 0`）。
- `VideoReply` 根节点 `onTouch` 在 `TouchType.Down` 时锁存：
  `this.refreshOpt.enableRefresh = this.headerExpanded;`
- 视频未完全展开时，本次下拉手势只用于展开视频，不触发刷新；完全展开后的下一次下拉才允许刷新（与首页搜索栏下拉同一套“一次手势互斥”规则）。
- 上拉加载更多不受影响。

`VideoOverview` 没有下拉刷新，不需要额外处理。

## 播放器渲染

`PlayerView` 增加显式高度能力：

- 新增 `@Prop displayHeight: number`（0 表示按原比例自然高度）。
- 根 `Stack` 高度改为 `displayHeight > 0 ? displayHeight : 自然高度`。
- XComponent 宽度按当前容器高度计算：
  - `videoW = displayHeight * aspRatio`。
  - `videoW >= pageW` → 宽度 100%（宽视频上下留黑）。
  - 否则宽度 = `videoW / pageW * 100%`（窄视频左右留黑）。
- XComponent 保持 `.aspectRatio(aspRatio)`，所以宽度确定后高度就落在容器内并居中。
- 控制栏、弹幕、手势层仍铺满整个视频容器；只有视频画面按比例居中留黑。
- 全屏时 `displayHeight` 不生效，继续走现有全屏比例与 `fsXcWidth()`。

## 页面状态与生命周期

- 页面新增 `@State videoRatio: number = 16 / 9`，由 `PlayerView` 的尺寸回调更新。
- 新增 `@State headerOffset: number = 0`，由父 Scroll 的 `onDidScroll` 更新并 clamp。
- `expandedH`、`collapsedH`、`tabsH` 用 `pageW/pageH/videoRatio` 计算。
- 切集/换视频时把 `pageScroller.scrollTo({ xOffset: 0, yOffset: 0 })`，`headerOffset = 0`，恢复展开态。
- 离页/全屏时折叠状态不保留；回到页面重新展开。

## 评论详情覆盖层

- 打开评论详情时禁用父 Scroll 交互，冻结当前 `headerOffset`。
- `ReplyDetailView` 覆盖在 Tabs 之上，顶部留出当前视频高度（`expandedH - headerOffset`），背景使用页面背景，避免透出下方列表。
- 关闭详情后恢复父 Scroll 和原滚动位置；Tabs/List 始终挂载，滚动位置不丢（与已修复的返回顶部问题一致）。

## 涉及文件

- `product/phone/src/main/ets/pages/Video.ets`：页面结构、Scroll/覆盖层、状态与坐标计算。
- `common/src/main/ets/components/video/Player.ets`：`displayHeight`、视频宽度/留黑、比例回调。
- `common/src/main/ets/components/video/VideoOverview.ets`：List `nestedScroll`。
- `common/src/main/ets/components/video/VideoReply.ets`：List `nestedScroll`、`headerExpanded` 锁存刷新。
- `product/tablet/src/main/ets/pages/Video.ets`：平板竖屏复用同一结构；横屏只有播放器时不启用折叠。

## Spike 结论（2026-12-21，nova 14 Ultra 真机）

最小页面已验证：

- `nestedScroll(PARENT_FIRST/SELF_FIRST)` 的交接成立：上滑时父 Scroll 先滚、子列表保持 offset 0；收满 `range` 后列表才开始滚动；下拉时列表先回顶，再展开父级。
- 覆盖层高度跟随父 Scroll 偏移后，Tabs 顶部正好贴在覆盖层底部，没有双倍位移。
- **父 Scroll 的 `onScroll` / `onDidScroll` 在“子列表 nestedScroll 驱动父级”时不会触发**；子 List 的 `onScroll` 在父级接管阶段也不更新。
- 可用方案：16ms 轮询父 `Scroller.currentOffset().yOffset`，clamp 后仅在值变化时写 `headerOffset`。spike 中该方案能连续驱动覆盖层高度。
- `PullToRefresh` 的并行 Pan 与刷新锁存未在 spike 中覆盖，需在正式页面实现后真机验证。

## 风险与回退

- **已排除**：`nestedScroll` 父级优先交接不成立的风险；spike 已验证。
- **剩余风险**：`PullToRefresh` 的并行 Pan 在父级展开阶段可能误触发刷新；用 `headerExpanded` 在 Down 时锁存 `enableRefresh`，真机验证“先展开、下一次下拉才刷新”。
- XComponent 高度/宽度每帧变化可能带来 surface 重排开销；先按 1:1 跟手实现，若掉帧再对 `headerOffset` 做节流（例如 16ms 合并）。
- 极端长视频（如 9:20 以上）顶部展开高度会被 `pageH - 96` 截断，此时“原始比例”被缩放到可容纳高度，以保证下方内容可操作。
- 平板横屏没有 Tabs，不启用折叠；平板竖屏与手机同一套逻辑。

## 验证

- `devecocli build --modules phone tablet` 必须通过。
- 真机检查：
  - 9:16 视频：在评论区上滑，视频连续缩小到 16:9，Tabs 顶到视频底部，收满后评论正常滚动。
  - 在评论顶部下拉：视频先连续放大到原比例，再下一次下拉触发刷新。
  - 16:9 / 21:9 视频：不发生折叠。
  - 切集/离页再回来：恢复展开态。
  - 打开评论详情再关闭：视频高度不变，评论区滚动位置不变。
  - 全屏进出：折叠态不干扰全屏布局。
  - 弹幕/控制栏在收起态仍可操作，视频画面居中留黑不变形。

## 留给实现者的决定

- `expandedH` 的 96vp 保底值可根据真机观感微调。
- 父 Scroll 的 `onDidScroll` 与 `headerOffset` 更新是否需要在滚动状态为 `Idle` 时再同步一次。
- 平板是否在本轮直接复用手机结构，还是先只改手机。
