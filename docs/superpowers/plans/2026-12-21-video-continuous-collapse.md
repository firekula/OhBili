# 竖屏/非横屏视频连续折叠 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 下方评论/推荐上滑时，视频随父级 Scroll 连续缩小到横屏高度；下拉先连续放大回原比例，再允许刷新。

**架构：** 视频作为 Stack 顶层覆盖层；父 Scroll 内放固定占位 + Tabs；Tabs 内 List 使用 `nestedScroll(PARENT_FIRST/SELF_FIRST)`，父级先滚收视频，收满后子列表才滚。

**技术栈：** HarmonyOS ArkTS / ArkUI、Scroll + Tabs + List nestedScroll、DanmakuFlameMaster 播放器组件。

**规格：** `docs/superpowers/specs/2026-12-21-video-continuous-collapse-design.md`

## 全局约束

- 最小折叠高度 = `pageW / max(videoRatio, 16 / 9)`。
- 顶部展开高度 = `min(pageW / videoRatio, pageH - 96)`，极端长视频保留至少 96vp 下方内容。
- 仅非全屏、`videoRatio < 16 / 9` 且 `range > 0` 时启用折叠。
- `nestedScroll`：`scrollForward: PARENT_FIRST`，`scrollBackward: SELF_FIRST`。
- 刷新锁存：本次手势在 Down 时视频未完全展开 → 本次手势只展开视频，不刷新。
- 切集/离页重置为展开态；全屏不启用折叠。
- 不新增第三方依赖；不修改 HAR。

## 审查重点（Review Focus）

- 父级 Scroll 先滚、子列表后滚：收满前列表不能自己滚动；收满后列表正常滚动。
- 列表在顶部下拉：先展开视频，再下一次下拉才刷新。
- 9:16、1:1、4:3、16:9、21:9：前三种可折叠到 16:9；后两种不折叠。
- 极端长视频（9:20 以上）：顶部展开高度被 `pageH - 96` 截断，下方内容仍可操作。
- 视频画面：保持比例居中，两侧/上下留黑，不拉伸、不裁剪。
- 切集、离页、全屏进出：折叠态不残留；评论详情打开/关闭后列表位置不丢。

---

### 任务 1：nestedScroll 交接 spike

**状态：已完成（2026-12-21，nova 14 Ultra 真机）**

**结论：** 父级优先/子级优先交接成立；父 Scroll 的 `onScroll`/`onDidScroll` 在子列表 nestedScroll 驱动时不触发，正式实现必须用 `Scroller.currentOffset()` 16ms 轮询驱动 `headerOffset`。spike 页面已删除，Splash/main_pages 临时入口已还原。

**文件：**
- 创建：`product/phone/src/main/ets/pages/CollapseSpike.ets`（已删除）
- 修改：`product/phone/src/main/resources/base/profile/main_pages.json`（已还原）
- 临时修改：`product/phone/src/main/ets/pages/Splash.ets`（已还原）

- [x] **步骤 1：写最小 spike 页**

结构：

```ts
Stack({ alignContent: Alignment.TopStart }) {
  Scroll(this.scroller) {
    Column() {
      Row().width('100%').height(320).backgroundColor('#00000000') // 占位
      Column() {
        Tabs() {
          TabContent() {
            List() { ForEach(20 项, 每项 80vp) }
              .nestedScroll({ scrollForward: NestedScrollMode.PARENT_FIRST,
                              scrollBackward: NestedScrollMode.SELF_FIRST })
          }
        }.barHeight(40)
      }.height(500)
    }
  }.onDidScroll((x, y) => { this.offset = clamp(y, 0, 200) })
  Row().width('100%').height(320 - this.offset).backgroundColor('#FF3355')
  Text('offset=' + this.offset + ' list=' + this.listOffset)
}
```

- [x] **步骤 2：构建并在模拟器运行**

运行：`devecocli build --modules phone` → `devecocli run --skip-build`
预期：应用直接进入 spike 页。

- [x] **步骤 3：验证交接**

用截图/录屏或人工观察：
1. 上滑列表 → `offset` 先增长、红条变矮；红条减到 200 前列表项不滚动。
2. 红条到底后继续上滑 → 列表项开始滚动。
3. 下拉 → 列表先回顶，再继续下拉 → `offset` 减小、红条变高。

若第 1/2 步不成立，停止并回退设计到“首次上滑吸附折叠”，把结论记入账本。

- [x] **步骤 4：还原临时改动**

删除 `CollapseSpike.ets`，还原 `main_pages.json` 与 `Splash.ets`，重新 build 确认主流程正常。

---

### 任务 2：PlayerView 显式高度与画面留黑

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`

- [x] **步骤 1：新增属性**

外层 `Player`：
```ts
@Prop displayHeight: number = 0;
onVideoRatioChange: (ratio: number) => void = (ratio: number) => {
};
```

- [x] **步骤 2：比例回调**

`setOnSizeChangeCallback` 中：
```ts
thisClass.aspRatio = width / height;
thisClass.onVideoRatioChange(thisClass.aspRatio);
```

- [x] **步骤 3：根高度**

根 `Stack` 的 `.aspectRatio(...)` 改为：
```ts
.height(this.displayHeight > 0 && !this.mIsFullScreen
  ? this.displayHeight
  : (this.mWinW > 0 ? this.mWinW / this.effectiveRatio() : 0))
```
`effectiveRatio()`：全屏时 `mWinW / mWinH`，否则 `aspRatio`。

- [x] **步骤 4：XComponent 宽度**

新增：
```ts
private xcWidth(): Length {
  if (this.mIsFullScreen) {
    return this.fsXcWidth();
  }
  if (this.displayHeight <= 0 || this.mWinW <= 0) {
    return '100%';
  }
  let videoW: number = this.displayHeight * this.aspRatio;
  return videoW >= this.mWinW ? '100%' : (videoW / this.mWinW * 100) + '%';
}
```
XComponent 的 `.width(...)` 改为 `this.xcWidth()`；保留 `.aspectRatio(this.aspRatio)`。

- [x] **步骤 5：静态检查**

运行：`devecocli check arkts common/src/main/ets/components/video/Player.ets`
预期：仅既有错误，无新增。

---

### 任务 3：手机视频页父 Scroll + 覆盖层

**文件：**
- 修改：`product/phone/src/main/ets/pages/Video.ets`

- [x] **步骤 1：状态与计算**

新增：
```ts
@State videoRatio: number = 16 / 9;
@State headerOffset: number = 0;
@State pageW: number = 0;
@State pageH: number = 0;
private pageScroller: Scroller = new Scroller();
private headerPollTimer: number = -1;
```

轮询（spike 结论：父 Scroll 回调不触发）：
```ts
private startHeaderPoll(): void {
  if (this.headerPollTimer >= 0) {
    return;
  }
  this.headerPollTimer = setInterval(() => {
    try {
      let off = this.pageScroller.currentOffset();
      if (off != null) {
        let v: number = Math.min(Math.max(off.yOffset, 0), this.playerScrollRange());
        if (v !== this.headerOffset) {
          this.headerOffset = v;
        }
      }
    } catch (err) {
    }
  }, 16);
}

private stopHeaderPoll(): void {
  if (this.headerPollTimer >= 0) {
    clearInterval(this.headerPollTimer);
    this.headerPollTimer = -1;
  }
}
```
`aboutToAppear` 启动，`aboutToDisappear` 停止。

辅助：
```ts
private expandedPlayerH(): number
private collapsedPlayerH(): number
private playerScrollRange(): number
private tabsBlockH(): number
private currentPlayerH(): number
```
按规格公式实现；`pageW/pageH` 为 0 时返回 0。

- [x] **步骤 2：页面结构**

把原来的 `PlayerView + Tab 区` 替换为：

```ts
Stack({ alignContent: Alignment.TopStart }) {
  Scroll(this.pageScroller) {
    Column() {
      Row().width('100%').height(this.expandedPlayerH())
      Column() {
        SlideTabBar(...)
        Tabs(...) { ... }.layoutWeight(1)
      }
      .width('100%')
      .height(this.tabsBlockH())
    }
    .width('100%')
  }
  .width('100%')
  .height('100%')
  .scrollBar(BarState.Off)

  PlayerView({ ..., displayHeight: this.currentPlayerH(),
    onVideoRatioChange: (ratio: number) => { this.videoRatio = ratio; } })
    .width('100%')
    .height(this.currentPlayerH())

  if (this.replyItem != null) {
    Column() {
      Blank().height(this.currentPlayerH())
      ReplyDetailView({ vInfo: this.vInfo }).layoutWeight(1)
    }
    .width('100%').height('100%')
    .backgroundColor(theme.pageBg)
  }
}
.width('100%')
.layoutWeight(1)
.onAreaChange((oldArea: Area, newArea: Area) => {
  if (typeof newArea.width === 'number') {
    this.pageW = newArea.width;
  }
  if (typeof newArea.height === 'number') {
    this.pageH = newArea.height;
  }
})
```

- [x] **步骤 3：切集/离页/全屏**

- 切集成功、`switchToEntry`、以及 `aboutToDisappear`：`headerOffset = 0`，`pageScroller.scrollTo({ xOffset: 0, yOffset: 0 })`。
- 进入全屏时 `displayHeight` 传 0（或全屏分支不启用折叠），退出全屏恢复。
- 评论详情打开时父 Scroll `enableScrollInteraction(false)`；关闭时恢复 true。

- [x] **步骤 4：静态检查**

运行：`devecocli check arkts product/phone/src/main/ets/pages/Video.ets`
预期：仅既有错误，无新增。

---

### 任务 4：子列表 nestedScroll 与刷新锁存

**文件：**
- 修改：`common/src/main/ets/components/video/VideoOverview.ets`
- 修改：`common/src/main/ets/components/video/VideoReply.ets`
- 修改：`product/phone/src/main/ets/pages/Video.ets`（传 `headerExpanded`）

- [x] **步骤 1：VideoOverview**

`List` 增加：
```ts
.nestedScroll({
  scrollForward: NestedScrollMode.PARENT_FIRST,
  scrollBackward: NestedScrollMode.SELF_FIRST
})
```

- [x] **步骤 2：VideoReply**

`List` 同样增加 `nestedScroll`。

新增：
```ts
@Prop headerExpanded: boolean = true;
```
根 `Column` 增加：
```ts
.onTouch((event: TouchEvent) => {
  if (event.type === TouchType.Down) {
    this.refreshOpt.enableRefresh = this.headerExpanded;
  }
})
```
`aboutToAppear` 里同步一次 `this.refreshOpt.enableRefresh = this.headerExpanded;`。

- [x] **步骤 3：页面传参**

`VideoReply({ vInfo: $vInfo, headerExpanded: this.headerOffset <= 0 })`。

- [x] **步骤 4：静态检查**

运行：`devecocli check arkts common/src/main/ets/components/video/VideoOverview.ets common/src/main/ets/components/video/VideoReply.ets product/phone/src/main/ets/pages/Video.ets`
预期：仅既有错误，无新增。

---

### 任务 5：平板竖屏复用

**文件：**
- 修改：`product/tablet/src/main/ets/pages/Video.ets`

- [x] **步骤 1：按手机结构替换 `if (this.isPortrait)` 分支**

复用同一套 `Scroll + 占位 + PlayerView 覆盖层 + Tabs`；平板横屏保持只有 PlayerView，不启用折叠。

- [x] **步骤 2：静态检查 + 构建**

运行：`devecocli check arkts product/tablet/src/main/ets/pages/Video.ets`
运行：`devecocli build --modules phone tablet`
预期：BUILD SUCCESSFUL。

---

### 任务 6：整体验证

- [x] **步骤 1：全量构建**

运行：`devecocli build --modules phone tablet`
预期：BUILD SUCCESSFUL。

- [x] **步骤 2：真机/模拟器检查**

- 9:16 视频：上滑连续收至 16:9，收满后评论正常滚动；下拉先展开再刷新。
- 1:1、4:3 同样可收；16:9、21:9 不折叠。
- 极端长视频：顶部仍保留 96vp 下方内容。
- 切集/离页/全屏/评论详情：状态正确复位，列表位置不丢。
- 视频画面比例正确，两侧/上下留黑，无拉伸/裁剪。

- [ ] **步骤 3：提交（用户已要求三项一起提交）——待用户确认后执行（2026-12-24 复核轮仍未提交）**

```bash
git add product/phone/src/main/ets/pages/Video.ets product/tablet/src/main/ets/pages/Video.ets common/src/main/ets/components/video/Player.ets common/src/main/ets/components/video/VideoOverview.ets common/src/main/ets/components/video/VideoReply.ets docs/superpowers/specs/2026-12-21-video-continuous-collapse-design.md docs/superpowers/plans/2026-12-21-video-continuous-collapse.md
git commit -m "feat(video): 竖屏/非横屏视频随内容连续折叠"
```
连同前两项一起：最终提交为 `feat(ux): 评论返回位置、主页搜索下拉与视频连续折叠`。
