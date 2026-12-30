# 切歌骨架屏占位 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 视频详情页页内换源（合集选集/收藏夹选集/连播）时，相关与评论列表在数据未就绪期间显示骨架占位，消除白块闪烁。

**Architecture:** 复用页面既有 `@Link mRelatedLoaded` / `@Link mReplyLoaded` 状态：在 `VideoOverview` 的相关 `List` 与 `VideoReply` 的评论 `List` 中追加骨架 `ListItem` 条件分支（未加载时渲染 4 条静态灰色骨架行），数据回包状态翻转后骨架由条件渲染自动移除。不改数据源结构、不改 `listEpoch` 销毁重建机制。

**Tech Stack:** HarmonyOS ArkTS（API 26 严格模式）、ArkUI V1 状态管理、`theme` 主题 token。

**Spec:** `docs/superpowers/specs/2026-12-30-video-switch-skeleton-design.md`

## Global Constraints

- ArkTS 严格模式：禁止 untyped object literal / any / 解构声明；所有 Builder 参数显式类型。
- V1 状态管理（`@Component`、`@Link`、`@State`），不得混入 V2 装饰器。
- 骨架颜色只用 `theme.surfaceSoft`（块）与 `theme.divider`（条），禁止硬编码颜色。
- 静态渲染，禁止动画/定时器。
- 不改 `DataSourceManager` 数据源结构、不改 `listEpoch` 机制。
- 不新增代码注释之外的行为改动；骨架仅在 `mRelatedLoaded/mReplyLoaded === false` 时出现。

## Review Focus

- 骨架条件分支位于 `PullToRefresh` 的 `customList` 内部（`getRelatedListView`/`getListView`），若该子树对 `@Link` 状态翻转不重渲染，骨架会永久驻留——必须实测收包后骨架消失。
- `mRelatedLoaded` 失败路径同样置 true，骨架须让位给「推荐加载失败/重新加载」，不得并存。
- 骨架行高与真实行高（相关行 50% 宽 16:9、评论行 32 头像）接近，收包瞬间不得明显跳动。
- 切歌时 `switchToEntry` 会 `scrollTo(0,0)` 并切回简介 tab；评论骨架只在「首进页立刻切到评论 tab」或「已加载前」可见，校验以相关列表为主。

---

### Task 1: VideoOverview 相关列表骨架

**Files:**
- Modify: `common/src/main/ets/components/video/VideoOverview.ets`（模块级常量 + Builder + `getRelatedListView` 内 List 条件分支）

**Interfaces:**
- Consumes: 既有 `@Link mRelatedLoaded: boolean`（父页 `loadVideoData()` 切歌置 false，`reloadRelated` 回包置 true）。
- Produces: `@Builder private relatedSkeletonRow(): void`；模块级 `const RELATED_SKELETON_IDS: number[] = [0, 1, 2, 3]`。

- [x] **Step 1: 加模块级常量与骨架 Builder**

在 import 之后、`@Component` 之前加：

```ets
/** 相关列表骨架行 id（固定数量，静态灰块占位） */
const RELATED_SKELETON_IDS: number[] = [0, 1, 2, 3];
```

在 `VideoOverview` 内、`relatedListBlock` 之后加：

```ets
/** 相关列表骨架行：左 50% 16:9 灰块 + 右两条灰条，对齐 PopularItemView 行高 */
@Builder
private relatedSkeletonRow() {
  Row() {
    Column()
      .width('50%')
      .aspectRatio(16 / 9)
      .borderRadius(4)
      .backgroundColor(theme.surfaceSoft)
    Column({ space: 10 }) {
      Column()
        .width('80%')
        .height(14)
        .borderRadius(4)
        .backgroundColor(theme.surfaceSoft)
      Column()
        .width('50%')
        .height(12)
        .borderRadius(4)
        .backgroundColor(theme.divider)
    }
    .width('50%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12 })
  }
  .width('100%')
  .margin({ top: 8, bottom: 8 })
}
```

- [x] **Step 2: 在相关 List 中接入骨架分支**

`getRelatedListView` 的 `List { ... }` 内、`LazyForEach(...)` 之后、失败/空态 `if (this.mRelatedFailed || ...)` 之前插入：

```ets
if (!this.mRelatedLoaded) {
  ForEach(RELATED_SKELETON_IDS, (id: number) => {
    ListItem() {
      this.relatedSkeletonRow()
    }
  }, (id: number) => 'relatedSk_' + id)
}
```

- [x] **Step 3: 静态检查**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/VideoOverview.ets`
Expected: 仅既有基线 warning（oh_modules），该文件无新增 ERROR/诊断。

- [x] **Step 4: 构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: `Build completed successfully (exitCode=0)`。

- [x] **Step 5: 模拟器实测（切歌骨架出现与消失）**

部署 `devecocli run --skip-build --device 127.0.0.1:5555 --module phone`，进入合集视频 → 展开合集卡 → 点选另一集，用连拍脚本抓切歌过程（`snapshot_display` 循环，见本仓库既有走查脚本），确认：
1. 切歌瞬间相关区出现 4 条骨架行（无白块）；
2. 接口回包后骨架消失、真实相关列表出现；
3. 收包时无明显列表跳动。
预期：三项均满足；截图存 `C:/Users/Firekula/AppData/Local/Temp/deveco/`。

实际（2026-12-30 真机 nova 14 Ultra）：临时 3s 延迟探针下 k1 显示 4 条相关骨架、k2 回包后消失且头部无位移；探针已在提交前完全还原。合集/收藏夹真实切歌复看因当前信息流无合集入口未能完成，按台账 Ruling 保留为遗留验收项。

- [x] **Step 6: 提交**

```bash
git add common/src/main/ets/components/video/VideoOverview.ets
git commit -m "feat(video): 相关列表加载期显示骨架占位"
```

### Task 2: VideoReply 评论列表骨架

**Files:**
- Modify: `common/src/main/ets/components/video/VideoReply.ets`（模块级常量 + Builder + `getListView` 内 List 条件分支）

**Interfaces:**
- Consumes: 既有 `@Link mReplyLoaded: boolean`（父页 `loadVideoData()` 置 false，首拉回包/失败置 true）。
- Produces: `@Builder private replySkeletonRow(): void`；模块级 `const REPLY_SKELETON_IDS: number[] = [0, 1, 2, 3]`。

- [x] **Step 1: 加模块级常量与骨架 Builder**

import 之后加：

```ets
/** 评论列表骨架行 id（固定数量，静态灰块占位） */
const REPLY_SKELETON_IDS: number[] = [0, 1, 2, 3];
```

`VideoReply` 内、`replyListBlock` 之后加：

```ets
/** 评论骨架行：32 圆头像灰块 + 右三条灰条，对齐 ReplyItemView 行高 */
@Builder
private replySkeletonRow() {
  Row() {
    Column()
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor(theme.surfaceSoft)
    Column({ space: 8 }) {
      Column()
        .width('30%')
        .height(12)
        .borderRadius(4)
        .backgroundColor(theme.divider)
      Column()
        .width('90%')
        .height(12)
        .borderRadius(4)
        .backgroundColor(theme.surfaceSoft)
      Column()
        .width('55%')
        .height(12)
        .borderRadius(4)
        .backgroundColor(theme.surfaceSoft)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .margin({ left: 10 })
  }
  .width('100%')
  .padding({ top: 14, bottom: 14 })
  .alignItems(VerticalAlign.Top)
}
```

- [x] **Step 2: 在评论 List 中接入骨架分支**

`getListView` 的 `List { ... }` 内、`LazyForEach(...)` 之前插入：

```ets
if (!this.mReplyLoaded) {
  ForEach(REPLY_SKELETON_IDS, (id: number) => {
    ListItem() {
      this.replySkeletonRow()
    }
  }, (id: number) => 'replySk_' + id)
}
```

- [x] **Step 3: 静态检查**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/VideoReply.ets`
Expected: 仅既有基线 warning，该文件无新增 ERROR/诊断。

- [x] **Step 4: 构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: `Build completed successfully (exitCode=0)`。

- [x] **Step 5: 模拟器实测（首进页评论骨架）**

冷启应用 → 进入视频页后立即切「评论」tab（加载完成前），确认骨架评论行出现、回包后消失且无失败态并存。评论接口过快（<300ms）时以截图证据 + 代码路径审查为准，记录实际观测。

实际（2026-12-30）：临时 3s 延迟探针下 n1 显示 4 条评论骨架、n2 回包后真实评论替换；深色主题下可见，行高较真实评论略短（Minor，已记入台账）。

- [x] **Step 6: 提交**

```bash
git add common/src/main/ets/components/video/VideoReply.ets
git commit -m "feat(video): 评论列表加载期显示骨架占位"
```

### Task 3: 回归、文档与收尾

**Files:**
- Modify: `CHANGE.md`（v0.10.0 追加第 8 条）
- Modify: `docs/superpowers/specs/2026-12-30-video-switch-skeleton-design.md`（如有实测修正）
- Modify: `docs/superpowers/plans/2026-12-30-video-switch-skeleton.md`（勾选完成项）

**Interfaces:**
- Consumes: Task 1/2 的骨架分支。
- Produces: 推送后的 main 提交。

- [x] **Step 1: 失败态回归**

断网/弱网条件不可在模拟器复现（WiFi 开关不影响虚拟网卡，既有结论）；改用代码路径审查 + 既有失败 UI 逻辑确认：`mRelatedLoaded=false` 时骨架出现；失败回包同时置 `mRelatedLoaded=true`，骨架让位给「推荐加载失败/重新加载」；评论失败同理让位给「评论加载失败 + 重试」。将审查结论写入本节勾选说明。

审查结论（2026-12-30）：`fetchRelatedData` 的 then/catch 与 `loadVideoData` 初始评论请求的 then/catch 均同时置 loaded=true 与 failed 标记，骨架条件只依赖 loaded===false，失败态与骨架不会并存；`isReplyEmptyVisible()` 以 `mReplyLoaded` 为门禁，失败/空态文案正常接管。

- [x] **Step 2: 全量构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: `Build completed successfully (exitCode=0)`。

- [x] **Step 3: CHANGE.md 追加条目**

v0.10.0 列表追加：

```markdown
8. 修复视频页内切歌（合集选集/收藏夹选集/连播）时相关列表与评论区短暂白块闪烁：加载期改为骨架占位（静态灰块），回包后无缝替换
```

- [x] **Step 4: 计划勾选与提交**

勾选本计划所有已完成步骤后：

```bash
git add CHANGE.md docs/superpowers/specs/2026-12-30-video-switch-skeleton-design.md docs/superpowers/plans/2026-12-30-video-switch-skeleton.md
git commit -m "docs: 记录切歌骨架占位修复"
git push origin main
```

Expected: push 成功，`main` 领先 origin 0 提交。
