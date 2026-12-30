# 评论与动态富文本（展开 / 链接 / @）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 评论与动态正文支持富文本：长文展开/收起、URL 逐段可点（站内视频/空间直跳、其余外链）、@ 用户（有 mid 才可点）、动态 `rich_text_nodes` 渲染。

**Architecture:** 在 `ReplyTextView` 内扩展统一分段模型（文本/表情/链接/@/视频）与两个解析入口（评论 message 扫描 / 动态 nodes 字段驱动），渲染为带 `onClick` 的 `Span`；`LinkOpener` 负责站内路由与外链拉起；`DynamicTextView` 复用同一渲染器消费 `rich_text_nodes`。私信路径签名保持向后兼容。

**Tech Stack:** HarmonyOS ArkTS（API 26 严格模式）、ArkUI V1、`Span`/`ImageSpan`、`router`、`want` 外链。

**Spec:** `docs/superpowers/specs/2026-12-30-rich-text-comments-dynamic-design.md`

## Global Constraints

- ArkTS 严格模式：无 any/unknown、无解构声明、无未类型化对象字面量；所有接口字段显式类型。
- 颜色只用主题 token：正文 `theme.textPrimary`、链接/@ `theme.brandSecondary`、展开按钮 `theme.brandSecondary`。
- `ReplyTextParser.parse(message, emote, members?)` 必须保持对 `product/phone/src/main/ets/pages/Chat.ets:408` 的兼容（仅传两个参数时行为不变）。
- 不新增定时器/监听器；解析在渲染期完成。
- 不改评论/动态接口请求参数与 DataSource 机制；只扩展响应模型字段。
- 私信、楼中楼预览不折叠（预览固定 2 行）；楼中楼链接/@ 仍可点。
- 专栏/番剧/动态详情/av 链/短链一律外链系统浏览器，不做应用内解析。
- 每任务结束 `devecocli check arkts <改动文件>`（仅既有基线诊断）+ `devecocli build --modules phone tablet` 成功。

## Review Focus

- `Span.onClick` 与 Text 的 `maxLines`+Ellipsis 组合：被截断的链接/@ 段不应在收起态响应点击（Span 命中区是否随截断消失需实测）。
- 解析器误判：URL 尾部中英文标点剔除、括号包裹的链接、邮箱样式的 `a@b.com` 不应识别为 @、`@昵称` 后紧跟中文标点。
- 动态节点字段驱动顺序：话题 `#xx#` 即使带 `jump_url` 也不可点；emoji 节点不得同时产生文本段重复。
- `LinkOpener` 视频链跳转前必须拉全 `view` 详情构造完整 `BaseVideo`；失败时 toast 且不跳转；平板 space 链回退外链。
- LazyForEach 组件复用下 `expanded` 状态不得串到其他评论（rpid key 变化时应重建）。
- 展开阈值 120 与真实 `max_line` 关系：短于阈值但超过 `max_line` 的评论（超宽英文）没有展开入口——记录为已知取舍，不阻塞。

---

### Task 1: 分段模型、评论解析器与模型字段

**Files:**
- Modify: `common/src/main/ets/model/response/ReplyResponse.ts`
- Modify: `common/src/main/ets/model/response/DynamicFeedResponse.ts`
- Modify: `common/src/main/ets/components/video/ReplyTextView.ets`

**Interfaces:**
- Consumes: 既有 `MemberContent { message; max_line; emote }`、`DynamicRichTextNode { type?; text? }`。
- Produces:
  - `export enum RichSegKind { Text = 0, Emote = 1, Link = 2, At = 3, Video = 4 }`
  - `export interface RichTextSegment { key: string; kind: RichSegKind; text: string; emoteUrl: string; emoteBig: boolean; url: string; mid: number; bvid: string }`
  - `ReplyTextParser.parse(message: string, emote: Record<string, ReplyEmote> | null, members?: ReplyMember[]): RichTextSegment[]`
  - `ReplyTextParser.fromNodes(nodes: DynamicRichTextNode[]): RichTextSegment[]`
  - `ReplyMember { mid?: string | number; uname?: string }`，`MemberContent.members?: ReplyMember[]`
  - `DynamicRichTextNode` 扩展 `rid?: number | string; jump_url?: string; orig_text?: string; emoji?: DynamicRichTextEmoji`，`DynamicRichTextEmoji { url?: string; size?: number }`

- [x] **Step 1: 扩展模型字段**

`ReplyResponse.ts` 的 `MemberContent` 增加 `members?: ReplyMember[]`，并新增：

```ts
/** 评论 @ 提及用户（message 中 @昵称 的 mid 映射） */
export interface ReplyMember {
    mid?: string | number
    uname?: string
}
```

`DynamicFeedResponse.ts` 的 `DynamicRichTextNode` 改为：

```ts
export interface DynamicRichTextNode {
  type?: string;
  text?: string;
  /** @ 节点为 mid，BV/AV 节点为 rid，话题为话题 id */
  rid?: number | string;
  orig_text?: string;
  /** 链接节点目标 URL */
  jump_url?: string;
  /** 内嵌表情节点 */
  emoji?: DynamicRichTextEmoji;
}

export interface DynamicRichTextEmoji {
  url?: string;
  size?: number;
}
```

- [x] **Step 2: 分段模型与 `parse` 扩展**

`ReplyTextView.ets` 中：`RichTextSegment` 增加 `kind/url/mid/bvid` 字段（保留 `key/text/emoteUrl/emoteBig`），新增 `RichSegKind` 枚举。`parse` 第三参 `members?: ReplyMember[]`：

1. 先构建 `uname -> mid` 映射（`mid` 可能为 string，统一 `Number()`，非法记 0）。
2. 单次左到右扫描 `message`，每步按序判定：
   - `[` 开始且存在 `]` 且命中 emote（现有逻辑）→ Emote 段；
   - `http://` 或 `https://` 前缀 → 取到下一个空白/中文标点/`）】」` 结束，再循环剔除尾部 `.,;:!?。，；：！？、` → Link 段（`url` 与 `text` 同值）；
   - `@` 且起点为行首或前一字符为空白/中英文标点 → 取到下一个空白/中英文标点（`：:，,。；;！!？?）)`）结束，得到昵称；命中映射时 `mid>0`，否则 `mid=0`；`kind=At`；
   - 其余字符累积为 Text。
3. 相邻 Text 合并且 `key` 用 `t/e/l/a/v + 序号` 唯一化。
4. 无 `members` 时 `@` 段仍生成（高亮不可点）；私信路径只传两参，输出与旧版一致（无 URL/@ 时）。

- [x] **Step 3: `fromNodes` 字段驱动解析**

新增静态方法（判定顺序固定）：

```ts
static fromNodes(nodes: DynamicRichTextNode[]): RichTextSegment[]
```

1. `emoji?.url` 非空 → Emote（`text = node.text ?? node.orig_text ?? ''`，`emoteBig = emoji.size === 2`）。
2. `text` 以 `#` 开头且以 `#` 结尾 → Text（话题不可点，忽略 jump_url）。
3. `text` 以 `@` 开头且 `Number(rid) > 0` → At（`mid = Number(rid)`）。
4. `text` 或 `rid` 以 `BV` 开头（长度 > 2）→ Video（`bvid` 取 BV 串）。
5. `jump_url` 非空 → Link。
6. 其余 → Text。
7. 相邻 Text 合并；空文本节点跳过。

- [x] **Step 4: 静态检查 + 构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/ReplyTextView.ets common/src/main/ets/model/response/ReplyResponse.ts common/src/main/ets/model/response/DynamicFeedResponse.ts`
Expected: 仅既有基线诊断，无新增 ERROR。
Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: `Build completed successfully (exitCode=0)`。

- [x] **Step 5: 提交**

```bash
git add common/src/main/ets/model/response/ReplyResponse.ts common/src/main/ets/model/response/DynamicFeedResponse.ts common/src/main/ets/components/video/ReplyTextView.ets
git commit -m "feat(richtext): 分段模型与评论/动态节点解析器"
```

### Task 2: ReplyTextView 渲染升级（展开与逐段点击）

**Files:**
- Modify: `common/src/main/ets/components/video/ReplyTextView.ets`

**Interfaces:**
- Consumes: Task 1 的 `RichSegKind` / `RichTextSegment` / `ReplyTextParser.fromNodes` / `parse`。
- Produces: `ReplyTextView` 新入参 `nodes?: DynamicRichTextNode[]`、`members?: ReplyMember[]`、`expandable?: boolean`、`onLink?: (url: string) => void`、`onAt?: (mid: number) => void`、`onVideo?: (bvid: string) => void`。

- [x] **Step 1: 渲染分支**

改 `build()`：`segments = this.nodes != null && this.nodes.length > 0 ? ReplyTextParser.fromNodes(this.nodes) : ReplyTextParser.parse(this.message, this.emote, this.members)`；`ForEach` 内：

```ets
if (seg.kind === RichSegKind.Emote) {
  ImageSpan(seg.emoteUrl) /* 既有尺寸逻辑不变 */
} else if (seg.kind === RichSegKind.Link || seg.kind === RichSegKind.Video
  || (seg.kind === RichSegKind.At && seg.mid > 0)) {
  Span(seg.text)
    .fontSize(this.fontSize)
    .fontColor(theme.brandSecondary)
    .onClick(() => {
      if (seg.kind === RichSegKind.Link) { this.onLink?.(seg.url) }
      else if (seg.kind === RichSegKind.Video) { this.onVideo?.(seg.bvid) }
      else { this.onAt?.(seg.mid) }
    })
} else if (seg.kind === RichSegKind.At) {
  Span(seg.text).fontSize(this.fontSize).fontColor(theme.brandSecondary)
} else {
  Span(seg.text).fontSize(this.fontSize).fontColor(this.fontColor ?? theme.textPrimary)
}
```

`ForEach` key 使用 `seg.key`（不再拼 text，避免同文本段 key 冲突）。

- [x] **Step 2: 展开状态**

新增 `@State expanded: boolean = false`；`expandable` 时：文本总长 `textLen >= 120` 才渲染「展开/收起」`Text`（12fp、brandSecondary、`margin({top:4})`、`onClick` 翻转 `expanded`）；`maxLines` 用 `this.expanded ? 100 : (this.maxLines > 0 ? this.maxLines : 100)`，`textOverflow` 随 `expanded` 切换 `None`/`Ellipsis`。

- [x] **Step 3: 静态检查 + 构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/ReplyTextView.ets`
Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: 构建成功。

- [x] **Step 4: 模拟器/真机快速回归（评论表情不回归）**

部署后进入任一视频评论区：表情仍为图片、楼中楼预览正常、无崩溃；含长文评论出现「展开」并在点击后完整显示。截图存 `C:/Users/Firekula/AppData/Local/Temp/deveco/`。

- [x] **Step 5: 提交**

```bash
git add common/src/main/ets/components/video/ReplyTextView.ets
git commit -m "feat(richtext): 评论正文展开与逐段点击渲染"
```

### Task 3: LinkOpener、ReplyItem 接线与评论/楼中楼样本走查

**Files:**
- Create: `common/src/main/ets/utils/LinkOpener.ets`
- Modify: `common/src/main/ets/components/video/ReplyItem.ets`

**Interfaces:**
- Consumes: `ApiManager.requestVideoView(bvid): Promise<ViewData | null>`、`EmptyBaseVideo(bvid)`（`model/response/Response`）、`NavHelper.goUserSpace(mid)`、`deviceInfo.deviceType`。
- Produces:
  - `LinkOpener.open(url: string, ui: UIContext): Promise<void>`
  - `LinkOpener.openVideoBvid(bvid: string, ui: UIContext): Promise<void>`

- [x] **Step 1: LinkOpener 实现**

```ets
static async openVideoBvid(bvid: string, ui: UIContext): Promise<void> {
  let data: ViewData | null = await ApiManager.getInstance().requestVideoView(bvid);
  if (data == null) {
    ui.getPromptAction().showToast({ message: '视频信息获取失败' });
    return;
  }
  // 与 switchToEntry 同构：EmptyBaseVideo 起底后照填 title/pic/desc/duration/cid/aid/owner/stat
  let video: BaseVideo = EmptyBaseVideo(bvid);
  /* 字段照填（复制 switchToEntry 的构造块） */
  router.pushUrl({ url: 'pages/Video', params: { vInfo: video } });
}

static async open(url: string, ui: UIContext): Promise<void> {
  // 1) 视频：/video/(BV...) → openVideoBvid
  // 2) 空间：/space.bilibili.com/(\d+) → deviceInfo.deviceType === 'phone'
  //    ? NavHelper.goUserSpace(mid) : 外链
  // 3) http(s) → 外链 startAbility({ action: 'ohos.want.action.viewData', uri: url })
  // 4) 其他 → BLog.w 忽略
}
```

外链 context：`let ctx = ui.getHostContext() as common.UIAbilityContext; await ctx.startAbility({ action: 'ohos.want.action.viewData', uri: url });`（import `common` 自 `@kit.AbilityKit`，失败 BLog.w）。

- [x] **Step 2: ReplyItem 接线**

根评论 `ReplyTextView`：传 `members: this.item.content.members`、`expandable: true`、`onLink`（`LinkOpener.open(url, this.getUIContext())`）、`onAt`（`NavHelper.goUserSpace(mid)`）、`onVideo`（`LinkOpener.openVideoBvid`）。楼中楼预览：同样三个回调 + `expandable: false, maxLines: 2`（保持前缀逻辑）。

- [x] **Step 3: 静态检查 + 构建**

Run: `devecocli check arkts` 于 `LinkOpener.ets`、`ReplyItem.ets`；`devecocli build --modules phone tablet`。Expected: 构建成功。

- [x] **Step 4: 真机走查（评论链路）**

找一个评论区含 URL 的视频：链接品牌色显示；点 BV 链进入视频页（标题/UP 正常，非空白）；外链拉起浏览器；含 `@` 样本有 mid 时可进空间；长文「展开/收起」正常。截图留档；找不到合适样本时记录为遗留验收项并说明。

- [x] **Step 5: 提交**

```bash
git add common/src/main/ets/utils/LinkOpener.ets common/src/main/ets/components/video/ReplyItem.ets
git commit -m "feat(richtext): 评论链接/@ 点击路由与展开接线"
```

### Task 4: 动态正文 rich_text_nodes 渲染

**Files:**
- Modify: `common/src/main/ets/components/dynamic/DynamicTextView.ets`
- Modify: `common/src/main/ets/components/dynamic/DynamicItemView.ets`
- Modify: `common/src/main/ets/components/dynamic/DynamicForwardContent.ets`

**Interfaces:**
- Consumes: Task 1/2 的 `DynamicRichTextNode`、`ReplyTextView`（nodes/expandable/回调）。
- Produces: `DynamicTextView` 入参 `nodes?: DynamicRichTextNode[]`、`onLink/onAt/onVideo`；`DynamicForwardContent` 入参 `reasonNodes?: DynamicRichTextNode[]`。

- [x] **Step 1: DynamicTextView 复用 ReplyTextView**

`build()` 改为 `ReplyTextView({ message: this.text, nodes: this.nodes, fontSize: 14, fontColor: theme.textPrimary, maxLines: 6, expandable: true, onLink/onAt/onVideo })`；删除组件内自己的 6 行 Text 与「展开/收起」逻辑（阈值与折叠由 ReplyTextView 统一）。`text` 为空但有 nodes 时仍渲染；两者都空不渲染。

- [x] **Step 2: DynamicItemView 传节点**

新增 `private descNodes(): DynamicRichTextNode[] | undefined { return this.item?.modules?.module_dynamic?.desc?.rich_text_nodes }`；所有 `DynamicTextView({ text: this.descText() })` 调用点（纯文字动态 L211、未知降级 L230、转发分支 L126）追加 `nodes: this.descNodes()`。opus 摘要（L150）保持纯文本。

- [x] **Step 3: DynamicForwardContent 传节点**

新增 `@Prop reasonNodes?: DynamicRichTextNode[]` 与 `origDescNodes()`（读 `orig.desc.rich_text_nodes`）；转发理由与 orig desc 的 `DynamicTextView` 分别传 nodes；`DynamicItemView` 构造 `DynamicForwardContent` 时传 `reasonNodes: this.descNodes()`。

- [x] **Step 4: 静态检查 + 构建**

Run: `devecocli check arkts` 于三个动态组件；`devecocli build --modules phone tablet`。Expected: 构建成功。

- [x] **Step 5: 真机走查（动态正文）**

动态流找含 BV 链接/@/话题/表情的动态：BV/@ 品牌色可点、话题不响应点击、内嵌表情显示图片、6 行长文可展开。截图留档；样本不足时记录遗留。

- [x] **Step 6: 提交**

```bash
git add common/src/main/ets/components/dynamic/DynamicTextView.ets common/src/main/ets/components/dynamic/DynamicItemView.ets common/src/main/ets/components/dynamic/DynamicForwardContent.ets
git commit -m "feat(richtext): 动态正文消费 rich_text_nodes"
```

### Task 5: 回归、文档与收尾

**Files:**
- Modify: `CHANGE.md`（新增 v0.11.0 段）
- Modify: `README.md`（路线图补 v0.11.0 并标记当前版本）
- Modify: `docs/superpowers/plans/2026-12-30-rich-text-comments-dynamic.md`（勾选与实测记录）

- [x] **Step 1: 全量回归**

`devecocli build --modules phone tablet` 成功；真机复看：评论表情/图片/楼中楼/动态详情评论区不回归；私信气泡表情不变。

- [x] **Step 2: 文档**

`CHANGE.md` 顶部新增：

```markdown
### v0.11.0
1. 评论与动态正文富文本：长评论支持展开/收起；正文内 B 站视频与个人主页链接应用内直达、站外链接使用系统浏览器打开；@ 用户在可解析 mid 时点击进入空间；动态正文消费 rich_text_nodes（内嵌表情、BV、@、链接），话题等节点不跳转
```

README 路线图追加 `├── v0.11.0 评论/动态富文本（展开、站内链接、@、动态节点）   ← 当前版本 v0.11.0`，上一行去掉"当前版本"标记。

- [x] **Step 3: 勾选计划、提交、合并推送**

标记本计划全部完成步骤后：

```bash
git add CHANGE.md README.md docs/superpowers/specs/2026-12-30-rich-text-comments-dynamic-design.md docs/superpowers/plans/2026-12-30-rich-text-comments-dynamic.md
git commit -m "docs: 记录评论与动态富文本"
git checkout main && git merge --ff-only feat/rich-text-comments-dynamic
git push origin main
```

Expected: push 成功。

---

## 实际结果（2026-12-31 实施记录）

- 提交：`d48c0c3`（模型字段）、`87c6f78`（解析器+渲染升级）、`d7f4862`（LinkOpener+ReplyItem）、`b8528d0`（动态节点）+ docs。
- 计划两处偏差（已在 SDD 台账记录）：T1/T2 同文件同步完成，拆成「模型 / ReplyTextView」两次提交、一个验证批次；`DynamicTextView` 改为内部自接 `LinkOpener`（不再逐级透传回调，减少整条链路的 prop 透传）。
- 真机 nova 14 Ultra `54RUT25529005845` 验证（临时探针，均提交前还原）：
  - 评论探针：长文 3 行截断 + 「展开/收起」；BV 链（BV1GJ411x7h7）点击进入视频页且标题/UP/统计完整；space 链进入 UserSpace（碧诗）；`@哔哩哔哩` 点击进入 UserSpace。
  - 节点探针：emoji 节点渲染 doge 图片、话题 `#测试话题#` 纯文本不可点、BV 节点蓝色可点并进入视频页、@ 节点蓝色可点。
  - 真实动态流：「曝阳泽的危险手帐」长文 6 行折叠→展开正常；末行 `[doge]` 以图片表情渲染（真实 rich_text_nodes 生效）。
- check arkts 新增诊断仅限既有基线（item/reason 未初始化、accessor 可能 undefined 等噪音），build phone+tablet 均 exitCode=0。
- 已知取舍：短于 120 字符但超 `max_line` 的超宽英文评论没有展开入口；Span 命中随截断收起态自然消失（未单独测被截断链接的误触）。

## 评审修复轮（2026-12-31）

- 评审结论 With fixes，已修复并提交 `3dd611b`：
  - MF1：opus 摘要与转发原 opus 补传 `summary.rich_text_nodes`；`hasOrigContent` 纳入节点（避免只含节点的原动态被判失效）。
  - MF2：真机探针实测——收起态被截断链接区域点击不导航；外链节点（WEB/jump_url）点击拉起系统浏览器 example.com ✓。
  - 一并采纳：@ 扫描边界字符补全（`、`/`.`/`]`/引号/全角空格；复审发现首轮漏改，已由 `fix(richtext): 补齐 @ 边界字符` 提交补上并真机验证 `@昵称、` 与 `前导]@昵称` 均可点）；抽奖/投票/商品类型节点即使带 jump_url 也不跳转；新增 `LinkOpener.openUserSpace`（phone 应用内、平板回退网页空间），评论与动态 @ 统一走它；`requestVideoView`/`startAbility` 异常兜底。
- 已接受不修并记录：
  - 展开态在列表 reload（点赞/加载更多）后重置（实例内 @State；不串项）。如需持久化按 rpid 会话缓存，另行立项。
  - 动态正文行距由显式 20 改为文本默认（复用 ReplyTextView 的代价，真机观感正常）。
  - 真实动态 feed 卡片整体 onClick 与 Span 点击竞争未单测（ArkUI 子组件手势优先，探针场景无冲突）。
