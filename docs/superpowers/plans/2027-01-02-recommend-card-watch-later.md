# 推荐卡片三点菜单「稍后再看」开关 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 推荐流视频卡片右下角三点菜单新增「稍后再看 / 从稍后再看移除」开关项，行为与播放页 `VideoTopBar` 的稍后再看一致。

**架构：** 只改共用卡片组件 `RecommendItem.ets`：菜单文案按共享数据源 `WatchLaterDataSource` 的 bvid 快照实时判断；点击复用 `ApiManager.addWatchLater/removeWatchLater`，aid 缺失时用 `StringUtil.bv2av` 离线推导；成功后同步增删数据源并 toast。卡片首现与三点图标点击时以模块级 TTL（20s）+ 在途互斥拉取列表，保证菜单状态正确。

**技术栈：** HarmonyOS ArkTS / ArkUI（Stage 模型），V1 状态管理，`@ohos.router`。

**规格：** `docs/superpowers/specs/2027-01-02-recommend-card-watch-later-design.md`

## 全局约束

- 只改 `common/src/main/ets/components/home/RecommendItem.ets`；手机、平板 Recommend 页与空间投稿页零改动。
- 菜单文案与 toast 文案逐字固定：`稍后再看` / `从稍后再看移除` / `已加入稍后再看` / `已从稍后再看移除` / `加入稍后再看失败，请重试` / `移除失败，请重试` / `视频信息获取失败，请重试`。
- 未登录行为与播放页一致：`NavHelper.goLogin()`，不发起任何请求（tablet 上该函数自身静默返回）。
- TTL 常量 20 秒；模块级在途标志防止并发重复请求；请求失败不写入 `watchLaterLoaded`。
- 不新增依赖、不改 `versionName`（版本以 `CHANGE.md` 为准）；提交信息用中文 Conventional Commits，一条提交只做一件事。
- 本项目**没有可用的单测运行器**（`ohosTest` 仅有脚手架模板且需设备，`devecocli` 无 test 命令）。因此每个任务的验证 = `devecocli check arkts <改动文件>` 无新增告警 + `devecocli build --modules phone tablet` 成功 + 设备可观测行为；纯逻辑以判定表逐行核对。
- 设备：模拟器 MatePad Pro 13（tablet，`127.0.0.1:5555`）可走查菜单/接口链路；phone 真机 nova 14 Ultra `54RUT25529005845` 走查登录门禁与手机布局。

## 审查重点（Review Focus）

1. **未登录点击**：应跳登录页（phone）/ 静默（tablet），不得发请求、不得误 toast「已加入稍后再看」。
2. **请求失败/断网**：toast 失败文案，`WatchLaterDataSource` 不得被污染，再次打开菜单状态与失败前一致。
3. **重复加入**：列表已含该 bvid（如播放页刚加过、本地 TTL 未刷新）时点击加入——接口幂等返回成功，本地 `pushData` 必须先去重，列表不得出现重复条目。
4. **首屏竞态**：列表请求未返回即打开三点菜单——不崩溃、按「未加入」显示；请求返回后再次打开菜单显示正确。
5. **移除越界**：本地按 bvid 查找失败（外部已删/列表未加载）时 `deleteData` 不得调用越界索引；删除后 WatchLater 页 LazyForEach 不崩。
6. **空间投稿页**：同一卡片无菜单（`showDislikeMenu=false`），渲染与行为零变化。

---

### 任务 1：卡片菜单项与稍后再看开关

**文件：**
- 修改：`common/src/main/ets/components/home/RecommendItem.ets`
- 引用（不改）：`common/src/main/ets/network/ApiManager.ets:1532-1589`（`requestWatchLater/addWatchLater/removeWatchLater`）、`common/src/main/ets/model/DataSourceManager.ets:191-229`（`WatchLaterDataSource`）、`common/src/main/ets/utils/StringUtil.ts:118`（`bv2av`）

- [x] **步骤 1：补齐 import 与模块级拉取状态**

在文件顶部 import 区新增：

```ts
import { ApiManager } from './../../network/ApiManager'
import { DataSourceManager } from './../../model/DataSourceManager'
import { NavHelper } from './../../utils/NavHelper'
import { WatchLaterItem, WatchLaterOwner, WatchLaterResult } from './../../model/response/WatchLaterResponse'
```

在 `@Component` 之前新增模块级状态与函数（签名即约束）：

```ts
/** 稍后再看列表刷新 TTL：首现与三点图标点击共用，避免高频请求 */
const WATCH_LATER_REFRESH_TTL_MS: number = 20000;
let watchLaterLastFetchMs: number = 0;
let watchLaterLoading: boolean = false;

/** 已登录且距上次拉取超过 TTL 时后台刷新稍后再看列表（失败静默，下次再试） */
function ensureWatchLaterLoaded(): void;
```

实现要点：`AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false` 为假直接 return；`Date.now() - watchLaterLastFetchMs < TTL` 或 `watchLaterLoading` 为真时 return；置在途标志后 `ApiManager.getInstance().requestWatchLater()`，成功才更新 `watchLaterLastFetchMs`，`then/catch` 两路都复位在途标志。

- [x] **步骤 2：卡片生命周期触发首屏拉取**

`RecommendItemView` 新增：

```ts
aboutToAppear(): void {
  ensureWatchLaterLoaded();
}
```

- [x] **步骤 3：菜单项与点击逻辑**

`DislikeMenuBuilder` 首位新增（排在「不感兴趣」之前）：

```ts
MenuItem({ content: this.isInWatchLater() ? '从稍后再看移除' : '稍后再看' })
  .onClick(() => {
    this.toggleWatchLater();
  })
```

新增私有方法（签名即约束）：

```ts
private isInWatchLater(): boolean;          // 遍历 getWatchLaterSource().getAllData() 按 bvid 匹配
private resolveCardAid(): number;           // item.aid > 0 时直接返回，否则 StringUtil.bv2av(item.bvid ?? '')
private toggleWatchLater(): void;           // 登录门禁 → aid<=0 toast → 在列表走移除、否则走加入
private appendWatchLaterLocal(aid: number): void;   // 构造 WatchLaterItem push（先按 bvid 去重）
private removeWatchLaterLocal(): void;      // 按 bvid 找到下标后 deleteData，找不到直接返回
private showToast(message: string): void;   // this.getUIContext().getPromptAction().showToast({ message })
```

`appendWatchLaterLocal` 构造的条目字段：`aid`、`bvid`、`cid: this.item.cid`、`pic: this.item.pic`、`title: this.item.title`、`pubdate: this.item.pubdate`、`owner: { mid, name, face }`（`WatchLaterOwner` 类型变量）、`add_dt: Math.floor(Date.now() / 1000)`；`duration` 不传（类型不兼容且 WatchLater 页不消费）。

- [x] **步骤 4：三点图标点击触发 TTL 刷新**

`CardContent` 中三点 `Image` 现有空 `onClick`（`RecommendItem.ets:134-136`）改为：

```ts
.onClick(() => {
  ensureWatchLaterLoaded();
})
```

- [x] **步骤 5：静态检查与构建**

运行：`devecocli check arkts common/src/main/ets/components/home/RecommendItem.ets`
预期：无新增错误/告警。

运行：`devecocli build --modules phone tablet`
预期：BUILD SUCCESS。

- [x] **步骤 6：判定表逐行核对**（对照「审查重点」1-6 条读代码确认，记录在案）

- [x] **步骤 7：Commit**

```bash
git add common/src/main/ets/components/home/RecommendItem.ets
git commit -m "feat(home): 推荐卡片三点菜单支持稍后再看开关"
```

### 任务 2：设备走查

**文件：** 无源码改动（只读验证）

- [x] **步骤 1：模拟器（tablet）走查菜单与接口链路**

`devecocli run --skip-build` 部署 tablet 模拟器；登录账号后：推荐流打开任一卡片三点菜单 → 应显示「稍后再看」；点击 → toast「已加入稍后再看」；再次打开同一卡片菜单 → 显示「从稍后再看移除」；进入「稍后再看」页核对该视频存在；回推荐再点移除 → toast「已从稍后再看移除」，稍后再看页不再出现。

- [x] **步骤 2：phone 真机补走查**

nova 14 Ultra `54RUT25529005845`：未登录点菜单项 → 跳登录页；登录后重复步骤 1 的正向链路；断网（`svc wifi disable`）下点击 → toast「加入稍后再看失败，请重试」，菜单文案不变，恢复网络（`svc wifi enable`）后成功。

- [x] **步骤 3：回归空间投稿页**

进入任一 UP 空间投稿页，确认卡片无三点图标、长按无菜单，点击照常进视频页。

### 任务 3：文档同步

**文件：**
- 修改：`CHANGE.md`（顶部新增版本小节）
- 修改：`README.md`（演进图版本行与「← 当前版本」）
- 修改：`docs/superpowers/specs/2027-01-02-recommend-card-watch-later-design.md`（回写实施偏差与验证记录）

- [x] **步骤 1：`CHANGE.md` 顶部新增小节**

版本号在 v0.11.7 基础上 +1（v0.11.8），一条：推荐流卡片三点菜单新增「稍后再看 / 从稍后再看移除」开关，未登录引导登录，与播放页稍后再看一致。

- [x] **步骤 2：README 演进图同步版本行与「← 当前版本」标记**

- [x] **步骤 3：spec 回写实施记录**（实际验证设备、偏差、遗留）

- [x] **步骤 4：Commit**

```bash
git add CHANGE.md README.md docs/superpowers/specs/2027-01-02-recommend-card-watch-later-design.md docs/superpowers/plans/2027-01-02-recommend-card-watch-later.md
git commit -m "docs: 记录 v0.11.8 推荐卡片稍后再看开关"
```
