# 播放器横屏防误触 + 播放中卡流自恢复 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 subagent-driven-development（推荐）或 executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 横屏全屏播放时过滤边缘/多指/大面接触造成的误滑动与误双击；播放中卡流不再无限停在「正在重连」，而是如实提示、自动恢复一次、失败给出明确重试入口。

**架构：** 误触侧新增纯函数模块 `MistouchGuard.ets` 存放档位阈值与判定，`Player` 在触点序列的 Down 时一次性裁决并守卫四个手势回调；卡流侧由 `LocalDashServer` 提供真实时间口径与 5s 空闲止损，`Player` 用同一信号驱动「3s 提示 / 6s 全链路恢复 / 8s 亮重试遮罩」状态机。

**技术栈：** HarmonyOS ArkTS / ArkUI（Stage 模型），`@kit.NetworkKit`（http / connection / socket），`@ohos.xlog`（BLog）。

**规格：** `docs/superpowers/specs/2027-01-01-player-mistouch-and-stall-recovery-design.md`

## 全局约束

- 仅 phone 横屏生效；竖屏、平板、番剧页手势行为必须零变化。
- 防误触默认档「标准」：边缘死区 12vp、双击最大落点距离 60vp、大面接触不启用；「严格」档：24vp / 32vp / 24vp；Pan 触发距离一律 8vp → 16vp。
- 卡流阈值：无进展 ≥ 3000ms 提示、≥ 6000ms 自动恢复、恢复发起后 8000ms 未恢复亮遮罩；健康推进满 10000ms 复位 episode；代理空闲止损 5000ms；`readTimeout` 30000 → 120000。
- 每个卡流 episode 最多 1 次自动恢复；`!mNetAvailable` 期间不消耗该配额。
- 不新增依赖、不改 `versionName`（版本以 `CHANGE.md` 为准）；提交信息用中文 Conventional Commits，一条提交只做一件事。
- 本项目**没有可用的单测运行器**（`ohosTest` 仅有脚手架模板且需设备，`devecocli` 无 test 命令）。因此每个任务的验证 = `devecocli check arkts <改动文件>` 无新增告警 + `devecocli build --modules phone tablet` 成功 + 真机可观测行为；纯函数任务额外以判定表逐行核对。
- 真机：nova 14 Ultra `54RUT25529005845`（`hdc -t 54RUT25529005845`）。启动：`aa start -a PhoneAbility -b com.wathinst.ohbili`。注入触摸用 `hdc -t <sn> shell "uitest uiInput <click|doubleClick|swipe|drag> ..."`（`.gesture()` 热区对 `devecocli ui click` 不响应）。
- 播放器控制栏 3s 自动隐藏；双击暂停稳定做法是双击视频底部空白区。

## 审查重点（Review Focus）

1. **边缘死区误杀合法操作**：进度条两端、横向拖进度从边缘起手、控制栏贴边按钮（全屏切换/锁定）——期待行为：按钮与进度条照常可用，只有整屏手势层的边缘起手被忽略。
2. **自动恢复无限重启**：弱网下恢复成功只播几秒又卡——期待行为：最多自动恢复一次，之后只亮遮罩，不循环重启。
3. **断网期间烧掉唯一一次恢复**：飞行模式下卡 6s 就发起必然失败的恢复——期待行为：`!mNetAvailable` 时不消耗配额，网络回来后自动补一次。
4. **代理空闲止损误杀正常慢速分段**：慢网下分段持续有字节但整段未完成——期待行为：只要有字节流入就不止损，30 分钟连续播放零 `idle abort`。
5. **`onTouch` 与子组件交互冲突**：控制栏按钮、Slider、弹幕层——期待行为：记录按下点不消费事件，所有原有点击/拖拽完全不受影响。

---

### 任务 1：防误触判定模块（纯函数）

**文件：**
- 创建：`common/src/main/ets/components/video/MistouchGuard.ets`
- 引用方（本任务不修改）：`common/src/main/ets/components/video/Player.ets`

- [x] **步骤 1：按判定表编写 `MistouchGuard.ets`**

导出以下成员（签名即实现约束）：

```ts
export const MISTOUCH_GUARD_KEY: string = 'ohBiliMistouchGuard';

export class GestureGuardParams {
  edgeDeadVp: number = 0;
  doubleTapMaxVp: number = 0;
  contactMaxVp: number = 0;
}

export function resolveGestureGuardParams(setting: string): GestureGuardParams | null;
export function isEdgeBlocked(params: GestureGuardParams, x: number, containerW: number): boolean;
export function isContactBlocked(params: GestureGuardParams, contactW: number, contactH: number): boolean;
export function isDoubleTapTooFar(params: GestureGuardParams, x1: number, y1: number,
  x2: number, y2: number): boolean;
```

判定表（逐行核对，实现必须全部满足）：

| 函数 | 输入 | 期望 |
|---|---|---|
| `resolveGestureGuardParams` | `'标准'` | `{edgeDeadVp:12, doubleTapMaxVp:60, contactMaxVp:0}` |
| `resolveGestureGuardParams` | `'严格'` | `{edgeDeadVp:24, doubleTapMaxVp:32, contactMaxVp:24}` |
| `resolveGestureGuardParams` | `'关'` / `''` / 未知值 | `null` |
| `isEdgeBlocked` | `x=8`，`containerW=1000`，标准档 | `true` |
| `isEdgeBlocked` | `x=992`，`containerW=1000`，标准档 | `true` |
| `isEdgeBlocked` | `x=13`，`containerW=1000`，标准档 | `false` |
| `isEdgeBlocked` | `containerW=0` 或 `x` 为 `NaN` | `false`（尺寸未就绪时一律放行） |
| `isContactBlocked` | `contactMaxVp=0`（标准档） | 永远 `false` |
| `isContactBlocked` | 严格档，`contactW=30`，`contactH=10` | `true` |
| `isDoubleTapTooFar` | 标准档，(100,100) 与 (200,100) | `true` |
| `isDoubleTapTooFar` | 标准档，(100,100) 与 (150,100) | `false` |

实现约定：距离用欧氏距离；`isEdgeBlocked` 只判左右两边（`x < edgeDeadVp || x > containerW - edgeDeadVp`），不判上下；`containerW <= 0` 时恒 `false`。

- [x] **步骤 2：静态检查**

运行：`"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/MistouchGuard.ets`
预期：无 ERROR（不得引入任何新的 ArkTS 违规：禁止 `any`/`object`、禁止未类型化对象字面量、禁止可选链之外的非空断言）。

- [x] **步骤 3：Commit**

```bash
git add common/src/main/ets/components/video/MistouchGuard.ets
git commit -m "feat(player): 新增横屏防误触判定模块"
```

---

### 任务 2：设置项与持久化（phone + tablet）

**文件：**
- 修改：`product/phone/src/main/ets/pages/Splash.ets:112-114`（`videoQuality`/`playSpeed` 旁）
- 修改：`product/tablet/src/main/ets/pages/Splash.ets:87-89`
- 修改：`product/phone/src/main/ets/pages/Setting.ets:37-39`（`@StorageLink` 区）与 `:266-283`（`VideoSettingComponent`）
- 修改：`product/tablet/src/main/ets/pages/Setting.ets`（`VideoSettingComponent`，`偏好画质`/`播放速度` 同级）

- [x] **步骤 1：注册持久化键**

两个 `Splash.ets` 在 `pagePlayOver` / `videoQuality` / `playSpeed` 三行之间新增：

```ts
PersistentStorage.PersistProp('ohBiliMistouchGuard', '标准');
```

- [x] **步骤 2：设置页新增一行**

两个 `Setting.ets` 的状态区新增：

```ts
@StorageLink('ohBiliMistouchGuard') mistouchGuard: string = '标准';
```

选项常量与 `videoQualityArr` 同级：

```ts
private mistouchGuardArr: string[] = ['关', '标准', '严格'];
```

`VideoSettingComponent` 中「播放速度」之后追加：

```ts
this.ItemDivider()
SettingTextItem({ title: "横屏防误触", value: $mistouchGuard, arr: this.mistouchGuardArr })
```

- [x] **步骤 3：静态检查 + 双产品构建**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts product/phone/src/main/ets/pages/Splash.ets product/phone/src/main/ets/pages/Setting.ets product/tablet/src/main/ets/pages/Splash.ets product/tablet/src/main/ets/pages/Setting.ets
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet
```

预期：无 ERROR；build SUCCESS。

- [x] **步骤 4：真机验证设置项**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" run --skip-build --module phone --device 54RUT25529005845
```

进「我的 → 设置 → 视频设置」：确认「横屏防误触」一行存在，默认显示「标准」；改为「严格」后 `aa force-stop` + `aa start` 重启，再次进入设置仍为「严格」。
预期：行为如上，且改动不影响「偏好画质」「播放速度」两行。

- [x] **步骤 5：Commit**

```bash
git add product/phone/src/main/ets/pages/Splash.ets product/phone/src/main/ets/pages/Setting.ets product/tablet/src/main/ets/pages/Splash.ets product/tablet/src/main/ets/pages/Setting.ets
git commit -m "feat(setting): 新增横屏防误触档位设置项"
```

---

### 任务 3：播放器手势接入

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`（import 区、字段区 `:418-448` 附近、`build()` 手势宿主 `:4899-4936`、手势回调 `:4916-4935`）

- [x] **步骤 1：新增字段与采集方法**

import 区新增 `import { GestureGuardParams, resolveGestureGuardParams, isEdgeBlocked, isContactBlocked, isDoubleTapTooFar, MISTOUCH_GUARD_KEY } from './MistouchGuard';`

字段（放在 `@State mStallTicks` 附近）：

```ts
private mGuardParams: GestureGuardParams | null = null;
private mGestureBlocked: boolean = false;
private mGestureActive: boolean = false;
private mPrevUpX: number = -1;
private mPrevUpY: number = -1;
private mPrevUpMs: number = -1;
private mLastUpX: number = -1;
private mLastUpY: number = -1;
private mLastUpMs: number = -1;
```

新增方法（本任务只做手势，不动卡流）：

```ts
/** 读取并缓存档位参数（设置变更在一次触点序列开始时生效即可） */
private gestureGuardParams(): GestureGuardParams | null

/** 触点序列裁决：Down 定基线，序列内出现多指且手势未生效 → 锁存阻塞 */
private onGestureTouch(event: TouchEvent): void
```

`onGestureTouch` 的确定行为：

1. `TouchType.Down`：先固化档位 `mGuardParams = this.gestureGuardParams()`；若 `!this.isPhoneLandscape() || this.mGuardParams == null` 直接返回（不参与判定，`mGestureBlocked = false`）。
2. `TouchType.Down` 且序列内任一 Down 满足 `event.touches.length > 1` 而 `mGestureActive` 仍为 `false` → `mGestureBlocked = true`（**序列内锁存**：首帧多指、或第二指在手势生效前落下，都作废；`mGestureActive` 变真后不再改判，即已生效的拖动不被中止）。
3. `TouchType.Down` 且 `!mGestureBlocked`：用**窗口坐标**判边缘——`isEdgeBlocked(mGuardParams, event.touches[0].windowX, px2vp(display.getDefaultDisplaySync().width))`，或 `isContactBlocked(mGuardParams, event.touches[0].width ?? 0, event.touches[0].height ?? 0)` 为真 → `mGestureBlocked = true`。用 `windowX` + `px2vp(屏幕宽)` 而非组件相对坐标，避免 vp/px 混算；玩家容器横屏全屏时占满窗口。
4. `TouchType.Up`：`mPrevUpX/Y/Ms = mLastUpX/Y/Ms`，`mLastUpX/Y = event.changedTouches[0].windowX/windowY`，`mLastUpMs = Date.now()`；`mGestureActive = false`；**不消费事件**（不 `return true`、不 `stopPropagation`）。
5. `TouchType.Cancel`：`mGestureBlocked = false`、`mGestureActive = false`。

- [x] **步骤 2：接到手势宿主并守卫四个回调**

手势宿主 Stack（`.width('100%').height('100%')`，紧随其后是 `.gesture(...)`）增加 `.onTouch((event: TouchEvent) => { this.onGestureTouch(event); })`。

四个回调首行加守卫：

```ts
TapGesture({ count: 2 }).onAction(() => {
  if (this.mGestureBlocked) { return; }
  if (!this.mIsShowCtl && this.isDoubleTapMisfire()) { return; }
  this.togglePlayByTap();
})
TapGesture({ count: 1 }).onAction(() => {
  if (this.mGestureBlocked) { return; }
  ...
})
PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 16 })
  .onActionStart((event: GestureEvent) => { this.mGestureActive = true; if (this.mGestureBlocked) { return; } this.onPanStart(event); })
PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 16 })
  .onActionStart((event: GestureEvent) => { this.mGestureActive = true; if (this.mGestureBlocked) { return; } this.onVPanStart(event); })
```

`onPanUpdate` / `onVPanUpdate` / `onPanEnd` / `onVPanEnd` 首行同样加 `if (this.mGestureBlocked) { return; }`（`onActionStart` 被拦时内部起手状态不会建立，这些回调本就不会有有效起点，守卫只作双保险）。

新增双击落点判定：

```ts
/** 两次落点相距过远 → 视为两次独立接触（仅控制栏隐藏时启用，避免控件点击污染记录） */
private isDoubleTapMisfire(): boolean
```

行为：`mGuardParams == null` 或 `mLastUpMs < 0` 或 `mPrevUpMs < 0` → `false`；`mLastUpMs - mPrevUpMs > 500` → `false`；否则 `isDoubleTapTooFar(mGuardParams, mPrevUpX, mPrevUpY, mLastUpX, mLastUpY)`。

- [x] **步骤 3：静态检查 + 构建**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/Player.ets
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet
```

预期：无 ERROR；build SUCCESS。

- [x] **步骤 4：真机验证（误触矩阵）**

覆盖审查重点 1 与 5：

1. 横屏全屏播放，从屏幕左/右边缘 12vp 内起手横拖 → 进度不变、无亮度/音量变化。
2. 从边缘内侧起手横拖（>12vp）→ 正常拖进度；左半屏竖拖调亮度、右半屏竖拖调音量正常。
3. 边缘 12vp 内快速两次接触（`uitest uiInput doubleClick <边内坐标>`）→ 不暂停；画面中央连发 `doubleClick` 于同一落点 → 暂停/继续正常。
4. 控制栏贴边控件全可用：点左侧锁定钮（横屏 2832x1280 下约 `(119,640)`）、点右下全屏切换、拖进度条两端。
5. 设置档切「关」→ 上面第 1、3 条恢复为改动前行为（边缘起手会误触发）。
6. 竖屏预览、平板 → 单击显隐控制栏、双击播/停、滑动调亮度音量均与改动前一致。

预期：1/3 在标准档下不触发；2/4/6 全部正常；5 表现出旧行为。

- [x] **步骤 5：Commit**

```bash
git add common/src/main/ets/components/video/Player.ets
git commit -m "feat(player): 横屏播放手势加边缘死区与落点校验"
```

---

### 任务 4：代理侧真实时间口径与空闲止损

**文件：**
- 修改：`common/src/main/ets/player/LocalDashServer.ets`（`SegmentStreamContext` `:44-257`、静态统计 `:277-346`、`streamSegmentOnce` `:616-716`）

- [x] **步骤 1：新增最近字节时间戳**

静态字段 `private static lastByteMs: number = 0;`；`addSegmentBytes` 内更新 `LocalDashServer.lastByteMs = Date.now();`；`stopListening` 中归零。

```ts
public static getLastByteMs(): number {
  return LocalDashServer.lastByteMs;
}
```

- [x] **步骤 2：分段空闲止损**

`SegmentStreamContext` 新增：

```ts
public idleTimer: number = -1;
public startIdleWatch(onIdle: () => void): void;   // setTimeout 5000，触发后把 idleTimer 置 -1 再回调
public touchIdle(onIdle: () => void): void;        // 清旧定时器后重新武装
public clearIdleWatch(): void;                     // 清定时器并置 -1
```

`onUpstreamData` 内 `touchIdle(...)`；`onUpstreamEnd`、`completeStream`、`abortStream`、`discardForRetry`、`onClientClosed`、`destroyUpstream` 内 `clearIdleWatch()`。

`streamSegmentOnce` 在 `req.requestInStream(...)` 之前武装首次定时器，回调：

```ts
if (ctx.finished) { return; }
if (ctx.headCommitted) {
  BLog.w('LocalDashServer: segment idle abort, committed=true, bytes=' + ctx.totalBytes);
  ctx.abortStream();
} else {
  BLog.w('LocalDashServer: segment idle abort before head, destroy upstream');
  ctx.discardForRetry();
  if (ctx.client != null) { LocalDashServer.closeQuietly(ctx.client); }
}
```

未提交响应头的那一支客户端已被关闭，重启重试没有意义，因此给 `SegmentStreamContext` 加 `public clientClosed: boolean = false;`，在 `abortStream()` 与 `onClientClosed()` 中置真；`streamSegmentOnce` 的两条返回路径（`await` 正常返回、`catch` 异常）在返回值之前先判 `if (ctx.clientClosed) { return LocalDashServer.STREAM_DONE; }`。这样空闲止损后既不会在死连接上重试，也不会走 502 分支。

- [x] **步骤 3：放宽整次请求总时长**

`readTimeout: 30000` → `readTimeout: 120000`，保留 `connectTimeout: 10000`。

- [x] **步骤 4：静态检查 + 构建**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/player/LocalDashServer.ets
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet
```

预期：无 ERROR；build SUCCESS。

- [x] **步骤 5：真机回归（审查重点 4）**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" run --skip-build --module phone --device 54RUT25529005845
```

正常 WiFi 下连续播放同一视频 ≥ 30 分钟，期间拖动进度条 5 次（每次触发一批新分段请求）。
预期：播放不中断；`hdc -t 54RUT25529005845 shell "hilog -x" | grep -aE 'LocalDashServer|BiliPlayer stall'` 中无 `segment idle abort`、无 `BiliPlayer stall recover`（对应验收矩阵第 10 条）。

- [x] **步骤 6：Commit**

```bash
git add common/src/main/ets/player/LocalDashServer.ets
git commit -m "fix(player): DASH 代理空闲 5s 止损并放宽总超时"
```

---

### 任务 5：播放中卡流看门狗

**文件：**
- 修改：`common/src/main/ets/components/video/Player.ets`（字段区、`mNetAvailableCb` `:431-436`、`onBufferTick` `:2906-2919`、`bufferStatusText` `:2921-2933`、加载遮罩 `:1523-1546`、`retryFromError` `:2484-2519`）

- [x] **步骤 1：新增卡流状态字段**

```ts
@State mStallRecovering: boolean = false;
private mProgressMs: number = 0;
private mStallRecoveredOnce: boolean = false;
private mStallEpisodeActive: boolean = false;
private mStallRecoverAtMs: number = 0;
private mHealthySinceMs: number = 0;
private mLastTickPosMs: number = 0;
```

- [x] **步骤 2：改写 `onBufferTick` 为真实时间口径**

新增 `private stallIdleMs(): number`，返回「无进展」的毫秒数，口径固定为：

- `localPath !== ''`（本地文件）→ 返回 `0`（恒视为有进展，**不参与卡流判定与恢复**）。
- DASH（`mDashActive && localPath === ''`）→ `LocalDashServer.getLastByteMs() === 0` 时返回 `0`；否则 `Date.now() - LocalDashServer.getLastByteMs()`。
- 非 DASH（durl）→ 用 `player.getCurrentTime()` 与上次快照 `mLastTickPosMs` 比对：前进则把 `mProgressMs = Date.now()` 并返回 `0`，未前进则返回 `Date.now() - mProgressMs`（`mProgressMs === 0` 时先置为当前时间并返回 `0`）。

`onBufferTick` 每秒执行：

1. 保留现有分流：`mDestroyed || (!mBuffering && !loadingVisible)` → `stopBufferTicker()` 并返回。
2. `let idle = this.stallIdleMs();` 有进展（`idle === 0`）→ `mProgressMs = Date.now()`、`mStallRecovering = false`、`mStallTicks = 0`；`mHealthySinceMs === 0` 时置为 `Date.now()`。无进展 → `mHealthySinceMs = 0`、`mStallTicks = Math.ceil(idle / 1000)`（保留 `@State` 供缓冲卡「重试」按钮条件判据）。
3. 健康推进复位：有进展且 `mHealthySinceMs > 0` 且 `Date.now() - mHealthySinceMs >= 10000` → `mStallEpisodeActive = false`、`mStallRecoveredOnce = false`、`mStallRecovering = false`。
4. `idle >= 3000` → `mStallEpisodeActive = true`。
5. `idle >= 6000` 且 `mNetAvailable` 且 `!mStallRecoveredOnce` 且 `!mStallRecovering` → `this.recoverFromStall('idle')`。
6. `idle >= 6000` 且 `mStallRecoveredOnce` 且 `!mStallRecovering` 且 `!mErrorRetryVisible` → `this.hideLoadIng(); this.mErrorRetryVisible = true;`（配额已用尽：不再自动恢复第二次，直接给出重试入口）。
7. `mStallRecovering && Date.now() - mStallRecoverAtMs >= 8000` → `mStallRecovering = false; this.hideLoadIng(); this.mErrorRetryVisible = true;`

- [x] **步骤 3：新增 `recoverFromStall` 并给 `retryFromError` 加可选起点**

```ts
private recoverFromStall(reason: string): void
```

行为：`mDestroyed` → 返回；`!mNetAvailable` → 返回（不消耗配额）；`mStallRecoveredOnce` → 返回；取 `this.player.getCurrentTime()`（`NaN` 或 `<= 0` 时用 `mCurSec * 1000`）换算 `resumeSec`；置 `mStallRecoveredOnce = true`、`mStallRecovering = true`、`mStallRecoverAtMs = Date.now()`；`BLog.w('BiliPlayer stall recover reason=' + reason + ', resumeSec=' + resumeSec + ', idleMs=' + ... + ', bvid=' + this.bvid)`；调用 `this.retryFromError(resumeSec)`。

`retryFromError` 签名改为 `private retryFromError(resumeSec?: number): void`，内部 `this.startAt = (resumeSec !== undefined && resumeSec > 0) ? resumeSec : this.mCurSec;`；当 `resumeSec === undefined`（用户手动重试）时额外复位 episode：`mStallEpisodeActive = false; mStallRecoveredOnce = false; mStallRecovering = false; mProgressMs = Date.now(); mHealthySinceMs = 0;`。既有 4 处调用点无需改动。

`switchSourceResume(curMs)` 开头同样复位 episode（切清晰度/换源属于用户主动动作，给后续一次新的自动恢复机会）。

- [x] **步骤 4：文案与遮罩**

`bufferStatusText()` 改为：`!mNetAvailable` → `'网络已断开，等待重连'`；`mStallRecovering` → `'网络无响应，正在重连…'`；`mStallTicks >= 3` → `'网络无响应'`；否则维持 `'缓冲中 X%'` 与网速拼接。

加载遮罩（`:1532-1539`）的 `if (this.mLoadSlow)` 改为 `if (this.mLoadSlow || this.mStallRecovering)`。

- [x] **步骤 5：网络恢复联动**

`mNetAvailableCb`：记 `wasDown = !this.mNetAvailable`；置 `mNetAvailable = true`；若 `wasDown && this.mStallEpisodeActive` → `mStallRecoveredOnce = false`、`mProgressMs = Date.now()`、`this.recoverFromStall('net-available')`。

- [x] **步骤 6：静态检查 + 构建**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/components/video/Player.ets
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet
```

预期：无 ERROR；build SUCCESS。

- [x] **步骤 7：真机验证（审查重点 2、3）**

1. 播放中点暂停（避开控制栏自动隐藏干扰），开启飞行模式 10s：声音/画面停住后出现「网络已断开，等待重连」；关闭飞行模式 → 不消耗自动恢复配额，网络恢复后自动续播且进度不跳回。
2. 播放中直接开飞行模式 ≥ 8s 再关 → 网络恢复后 8s 内恢复播放，或亮出重试遮罩（二者其一即可，但不得停在「正在重连…」）。
3. 点遮罩「重试」→ 播放恢复；播放满 10s 后再次制造卡流 → 允许再自动恢复一次（episode 已复位）。
4. 弱网下连续卡流：观察日志 `BiliPlayer stall recover` 同一 episode 内最多出现 1 次。
5. 断网状态下起播 → 走既有 15s 起播看门狗 + 重试遮罩，不回归。

> 已知限制：真机难以稳定复现「WiFi 已连但完全无字节」，第 1、2 条若无法触发卡流文本，改按源码级确认（`stallIdleMs` 口径 + `recoverFromStall` 调用链）收口，并在提交信息中注明。

- [x] **步骤 8：Commit**

```bash
git add common/src/main/ets/components/video/Player.ets
git commit -m "fix(player): 播放中卡流自动恢复并修正重连文案"
```

---

### 任务 6：文档同步与整体收尾

**文件：**
- 修改：`CHANGE.md`（顶部新增版本小节）
- 修改：`README.md`（演进图版本行 +「← 当前版本」）
- 修改：`docs/superpowers/specs/2027-01-01-player-mistouch-and-stall-recovery-design.md`（状态改「已实施」并回写实施偏差）

- [x] **步骤 1：回写 spec**

把实施中与原设计不同的点补进 spec（如 `isPhoneLandscape()` 生效条件、`clientClosed` 标记、实际阈值），状态行改「已实施（v0.11.6）」。

- [x] **步骤 2：CHANGE.md / README.md**

`CHANGE.md` 顶部新增 `## v0.11.6`：横屏防误触（边缘死区/多指/双击落点，档位可调）、播放中卡流自恢复与文案修正、DASH 代理 5s 空闲止损。`README.md` 演进图新增版本行并移动「← 当前版本」标记。

- [x] **步骤 3：整体验证**

```bash
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts
"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet
```

预期：无新增 ArkTS 违规（以本次改动前的基线为准）；build SUCCESS。

- [x] **步骤 4：Commit**

```bash
git add CHANGE.md README.md docs/superpowers/specs/2027-01-01-player-mistouch-and-stall-recovery-design.md
git commit -m "docs: 记录 v0.11.6 防误触与卡流自恢复"
```
