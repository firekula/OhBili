# 评论与动态富文本（展开 / 链接 / @）设计

日期：2026-12-30
状态：待确认

## 背景与动机

- 评论区：`ReplyTextView` 目前只把 `[表情]` 换成图片；正文 `maxLines = content.max_line`
  （约 6 行）+ 省略号硬截断，没有「展开」；URL 与 @ 都是纯文本，不可点击。
- 楼中楼预览：固定 2 行，同样只有表情渲染。
- 动态正文：`DynamicTextView` 支持 6 行折叠 + 字符阈值展开，但 `desc.rich_text_nodes`
  未消费（AT/BV/话题/链接/内嵌表情全部按纯文本显示）。
- 私信复用 `ReplyTextParser`，本次不改造（保持现状）。

用户已定：站内视频/个人主页等可识别链接直接跳页面，其余外链用系统浏览器；
@ 仅在拿到 mid 映射时可点；本次覆盖评论链路 + 动态正文。

## 目标

1. 长评论（超过 `max_line` 行）显示「展开 / 收起」，展开后完整显示。
2. 评论与楼中楼预览中的 URL 高亮可点：视频 BV 链、个人主页链应用内跳转，
   其余外链系统浏览器打开。
3. `@用户名` 高亮；`content.members` 提供 mid 时可点进用户空间，无 mid 仅高亮。
4. 动态正文消费 `rich_text_nodes`：文本、内嵌表情、@、BV、链接按节点渲染；
   BV/@ 可点，话题/其他节点按文本显示（不跳转）。
5. 全部渲染在深浅色与三套皮肤下颜色跟随主题。

## 非目标

- 私信气泡不改造（仍只渲染表情）。
- 专栏（read/cv）、番剧（ep/ss）、动态详情（t.bilibili.com）、b23.tv 短链不在应用内打开：
  项目无对应页面或需要额外解析接口，一律外链系统浏览器。
- 话题（#xxx#）、抽奖、投票等节点不做跳转。
- 不做 RichEditor / Web 富文本渲染。
- 不改评论接口请求参数与数据源结构；仅扩展模型字段。

## 约束

- ArkTS 严格模式（API 26）：无 any/解构，显式类型；V1 状态管理。
- `Span` 仅支持 `onClick` / `onHover` 两个通用事件（已查官方文档），
  逐段可点必须用 Span 内联，不能用整段 Text 的 onClick 代替。
- 颜色只用主题 token（链接/@ 用 `theme.brandSecondary`，正文 `theme.textPrimary`）。
- 不引入新三方库；外链用 `want` 拉起系统浏览器。
- 评论区列表性能：解析在渲染期完成，段数受控（普通评论 < 20 段），
  不新增监听器/定时器。

## 备选方案

1. **Token 流解析 + Span 内联渲染（选定）**：扩展解析器为统一分段（文本/表情/链接/@/视频），
   `ReplyTextView` 渲染 Span/ImageSpan，带 onClick 的段可点；动态正文按节点构造同样的分段。
   扩展现有组件、复用表情与主题逻辑，改动可控。
2. 点击正文弹操作菜单（列出链接与 @）：交互多一步、感知差，且无法做到"逐段高亮"。
3. RichText / WebView 渲染：视觉最接近官方，但性能与主题/离屏内容同步成本高，弃用。
4. 引入新组件而不改 `ReplyTextView`：评论区、楼中楼、动态正文三处各自实现，重复量大，弃用。

## 设计

### 1. 统一分段模型（`ReplyTextView.ets` 内扩展）

```ts
export enum RichSegKind {
  Text = 0, Emote = 1, Link = 2, At = 3, Video = 4
}

export interface RichTextSegment {
  key: string
  kind: RichSegKind
  /** 显示文本（Emote 段为原始占位如 [doge]） */
  text: string
  /** Emote 图片 URL（空=非表情段） */
  emoteUrl: string
  emoteBig: boolean
  /** Link 目标 URL（空=非链接段） */
  url: string
  /** At 目标 mid（0=无映射不可点） */
  mid: number
  /** Video 目标 bvid（空=非视频段） */
  bvid: string
}
```

- `ReplyTextParser.parse(message, emote, members?)`：保留现有签名兼容私信
  （`members` 可选），左到右扫描，优先级：`[表情]` → `http(s)://` URL →
  `@昵称`（起点为行首/空白/标点后，终点为空白或中英文标点）。
  URL 尾部中英文标点（`.,;!?。，；！？）】` 等）剔除。
  @ 昵称按 `members` 的 uname 精确匹配取 mid；未匹配的 @ 仍高亮但 mid=0。
- `ReplyTextParser.fromNodes(nodes)`：动态节点 → 分段（字段驱动，避免硬编码数字枚举）：
  - 有 `emoji.url` → Emote；
  - `text` 以 `#` 开头且以 `#` 结尾（话题）→ Text（即使带 jump_url 也不可点，
    保证话题/抽奖/投票不跳转）；
  - `text` 以 `@` 开头且 `rid` 可解析为数字 → At(mid=rid)；
  - `text`/`rid` 匹配 `BV[0-9A-Za-z]+` → Video(bvid)；
  - 其余有非空 `jump_url` → Link（普通网页链接节点可点，走外链）；
  - 其余 → Text；相邻 Text 合并。

### 2. 渲染组件（`ReplyTextView`）

- 入参新增（均可选，默认不改变既有调用）：`nodes`、`expandable`、
  `onLink: (url: string) => void`、`onAt: (mid: number) => void`、
  `onVideo: (bvid: string) => void`。
- 有 `nodes` 用 `fromNodes`，否则用 `parse(message, emote, members)`。
- Link/At(mid>0)/Video 段：`theme.brandSecondary`，`Span.onClick` 回调；
  At(mid=0)：品牌色但无 onClick（不误导可点）。
- 展开逻辑：`expandable && 文本总长 >= 120` 时，未展开渲染 `maxLines` + Ellipsis，
  下方独立 `Text('展开'/'收起')`（brandSecondary，12fp）；展开后不限行。
  阈值启发式与 `DynamicTextView` 现有 120 字符一致；`onTextLayout` 无法可靠
  测量被截断文本的真实行数，不采用精确测量。
- 楼中楼预览：`expandable=false, maxLines=2`，但链接/@ 仍可点。
- 私信仍调用 `ReplyTextParser.parse(message, emote)`（members 缺省），
  行为不变。

### 3. 链接路由（新增 `common/src/main/ets/utils/LinkOpener.ets`）

- `static async open(url: string, ui: UIContext): Promise<void>`
  1. `bilibili.com/video/(BV[0-9A-Za-z]+)`：先 `requestVideoView` 拉详情，
     构造完整 `BaseVideo`（title/pic/desc/duration/cid/aid/owner/stat，与 switchToEntry
     同构）后再 `router.pushUrl('pages/Video', { vInfo })`；失败 toast
     「视频信息获取失败」并不跳转。**不能只推 EmptyBaseVideo**：Video 页只从 view
     响应回填 season/stat/desc，bvid-only 会造成标题/UP 卡片空白且以 mid=0 请求用户卡片。
  2. `space.bilibili.com/(\d+)` → `NavHelper.goUserSpace(mid)`；平板无 UserSpace 页面
     （NavHelper 仅 phone 生效），平板回退系统浏览器打开空间网页。
  3. 其余 → `UIAbilityContext.startAbility({ action: 'ohos.want.action.viewData', uri })`
     系统浏览器；context 由组件 `this.getUIContext().getHostContext()` 提供。
- 无法解析 URL（含 av 链、短链）时：若 http(s) 直接外链，否则 BLog.w 忽略，不弹错误。

### 4. 评论模型扩展（`ReplyResponse.ts`）

```ts
export interface ReplyMember {
  mid?: string | number
  uname?: string
}
export interface MemberContent {
  // 既有字段不变
  members?: ReplyMember[]
}
```

- `ReplyItem` 把 `content.members` 传入 `ReplyTextView`；根评论 `expandable=true`，
  `maxLines = content.max_line`；楼中楼预览 `expandable=false, maxLines=2`。

### 5. 动态正文（`DynamicTextView` + 模型）

- `DynamicRichTextNode` 扩展：`rid?: number|string`、`orig_text?: string`、
  `jump_url?: string`、`emoji?: { url?: string; size?: number }`。
- `DynamicTextView` 入参新增 `nodes?: DynamicRichTextNode[]`、`onLink/onAt/onVideo`
  回调；内部改为复用 `ReplyTextView` 的分段渲染（保持 6 行折叠 + 展开阈值），
  展开按钮与折叠逻辑沿用现有形态；无 nodes 时回退纯文本（现状不变）。
- `DynamicItemView`（纯文字/opus 摘要/未知降级）与 `DynamicForwardContent`
  （转发理由、orig desc）在模型有 `rich_text_nodes` 时传入 nodes。
- 转发理由同样消费 `rich_text_nodes`（若接口返回）；无节点时回退纯文本。

### 6. 状态与刷新

- 全部为渲染期计算，不新增缓存与状态同步；切皮肤即时生效（颜色渲染期读取）。
- 点击回调由各使用方注入：评论区用 LinkOpener；动态区同样用 LinkOpener。

## 留给实现者的决定

- URL/@ 扫描的标点边界集合与顺序（以真实评论样本验证，避免误切中文标点）。
- 分段 key 生成方式与合并相邻文本的具体实现。
- 展开阈值常量命名与是否抽到模块级 const。
- 动态节点字段驱动判定的先后顺序（以 emoji → jump_url → @ → BV → 文本实现）。
- 外链拉起的具体 want 参数细节（action/uri/entities）。

## 验收标准

1. 含长文的评论显示「展开/收起」，展开后完整显示，收起恢复 `max_line` 行。
2. 评论中 `https://www.bilibili.com/video/BV...` 点击进入对应视频页；
   `https://space.bilibili.com/123` 点击进入用户空间；其他 http(s) 链接拉起系统浏览器。
3. `@昵称`（members 有 mid）点击进入用户空间；无 mid 时高亮不可点。
4. 动态正文的 BV/@ 节点可点，内嵌表情显示为图片，话题/其他节点按文本显示。
5. 楼中楼预览 2 行内链接可点；私信气泡行为不变。
6. 深浅色 / 三套皮肤下颜色正确；`devecocli check arkts` 无新增诊断，
   `devecocli build --modules phone tablet` 通过。
7. 真机走查：评论区、楼中楼、动态详情评论区、动态正文各至少 1 个含链接/@ 的样本。

## 已知取舍

- 专栏/番剧/动态详情/短链应用内跳转不可用 → 外链（无对应页面或需新接口）。
- 展开判定为字符启发式（120），极端宽度下可能与真实行数不完全一致。
- B站评论接口 `jump_url` 元数据不消费（模型不引入），以正文 URL 自动识别为准。

---

## 实施结果（2026-12-31）

- 已按本设计实现（提交 `d48c0c3`/`87c6f78`/`d7f4862`/`b8528d0`）。
- 偏差：`DynamicTextView` 默认自接 `LinkOpener`（组件内部 `getUIContext()` 取上下文），未新增逐层回调 props；`LinkOpener.openExternal` 返回 Promise 便于调用链等待。
- 验证：真机评论/节点探针 + 真实动态流（含真实 emoji 节点）通过；BV/space/@ 三种点击路由实测可跳转。
- 遗留/接受项：超宽英文短评论无展开入口；展开态在列表 reload 后重置；动态正文字距改默认；卡片点击与 Span 点击竞争未单测。已补：opus 摘要节点、平板 @ 回退网页空间、抽奖/投票/商品节点不跳转、@ 边界字符扩展。
