# 视频页旋转策略 Implementation Plan

**Status: DONE** — 2026-12-31 实施并真机验收通过（分支 feat/video-rotation-lock）。

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 手机视频页修复三个方向问题：排除反向竖屏、全屏锁定同时冻结方向、竖屏视频不响应传感器横屏进全屏。

**Architecture:** `WindowManager` 新增手机端方向策略函数（竖屏视频→PORTRAIT / 锁定→LOCKED / 手动全屏→LANDSCAPE_RESTRICTED / 其余→UNSPECIFIED）与显式竖屏一次性标记；`Player` 维护 `mFsByManual` 来源标志并在尺寸变化/宽高比/锁定解锁点重算策略；页面入口改用 `UNSPECIFIED`。

**Tech Stack:** HarmonyOS ArkTS（API 26）、`@ohos.window` `setPreferredOrientation`、`windowSizeChange`。

**Spec:** `docs/superpowers/specs/2026-12-31-video-rotation-lock-design.md`

## Global Constraints

- 策略仅 phone 生效：`WindowManager.applyVideoRotationPolicy` 首行判断 `deviceInfo.deviceType !== 'phone'` 直接返回。
- 平板页与番剧页零调用变化：不改 `product/tablet/.../Video.ets`、`product/phone/.../Bangumi.ets`。
- 不新增 display 监听/定时器/轮询；方向来源只允许 `windowSizeChange`。
- 不改全屏布局、控制栏、端屏、侧面板逻辑；`setFullScreen` 反转语义保持现状（false=隐藏系统栏）。
- 反向横屏保留；不持久化方向偏好；不做解锁后的"自动回竖"逻辑（用户物理转回竖屏才退全屏）。
- 每任务结束跑 `check arkts`（仅既有基线诊断）+ `build --modules phone tablet`（exitCode=0）。

## Review Focus

- 显式退出标记 `explicitPortraitPending` 的跨页泄漏与消费时序：退出全屏后手机仍横持时不得被传感器立刻转回全屏；新开视频页不得继承旧标记。
- `aspRatio` 晚到/切歌（横屏全屏中切竖屏视频、竖屏全屏中切横屏视频）时策略不抖动、不错误退出全屏。
- 传感器全屏与手动全屏的 `mFsByManual` 判定：手动全屏后手机竖持不得掉回竖屏；传感器全屏转回竖屏必须能退出。
- 锁定后解锁的恢复路径：横持保持全屏、竖持退全屏；锁定期间 back 键仍被屏蔽（现状）。
- 平板 / 番剧 / 番剧返回路径不受策略函数影响（gate + 无新调用）。

---

### Task 1: WindowManager 方向策略函数

**Files:**
- Modify: `common/src/main/ets/utils/WindowManager.ts`

**Interfaces:**
- Produces:
  - `static enableSensorRotation(): void`：`AUTO_ROTATION_UNSPECIFIED`（尊重控制中心旋转开关，系统判定方向）
  - `static applyVideoRotationPolicy(portraitVideo: boolean, fullscreen: boolean, byManual: boolean, locked: boolean): void`：仅 phone；优先级 `portraitVideo → PORTRAIT` > `locked → LOCKED` > `fullscreen && byManual → AUTO_ROTATION_LANDSCAPE_RESTRICTED` > 其余 → `AUTO_ROTATION_UNSPECIFIED`
  - `static consumeExplicitPortrait(): boolean`：返回并清零 `explicitPortraitPending`
  - `rotateWindowPortrait()` 行为不变，但置位 `explicitPortraitPending = true`
  - `static enableAutoRotation()` 保留到 Task 3 替换唯一调用点后再删除（避免中间态编译失败）

- [x] **Step 1: 实现策略函数与标记**

在 `WindowManager` 中新增：

```ts
import deviceInfo from '@ohos.deviceInfo';

/** 显式请求回竖屏的一次性标记：Player 在竖屏尺寸落定时消费，
 * 区分"退出按钮/返回键旋回竖屏"与"用户物理转回竖屏" */
private static explicitPortraitPending: boolean = false;

static enableSensorRotation(): void {
    WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_UNSPECIFIED);
}

static applyVideoRotationPolicy(portraitVideo: boolean, fullscreen: boolean,
                                byManual: boolean, locked: boolean): void {
    if (deviceInfo.deviceType !== 'phone') {
        return;
    }
    if (portraitVideo) {
        WindowManager.changeWindowDirection(window.Orientation.PORTRAIT);
        return;
    }
    if (locked) {
        WindowManager.changeWindowDirection(window.Orientation.LOCKED);
        return;
    }
    if (fullscreen && byManual) {
        WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED);
        return;
    }
    WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_UNSPECIFIED);
}

static consumeExplicitPortrait(): boolean {
    let pending: boolean = WindowManager.explicitPortraitPending;
    WindowManager.explicitPortraitPending = false;
    return pending;
}
```

`rotateWindowPortrait()` 在调用 `changeWindowDirection(PORTRAIT)` 前置位标记。本步不删除 `enableAutoRotation()`（Task 3 处理）。

- [x] **Step 2: 静态检查 + 构建**

Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" check arkts common/src/main/ets/utils/WindowManager.ts`
Expected: 无新增 ERROR（`enableAutoRotation` 未删时先留着，Task 3 删除，避免中间态编译失败）。
Run: `"C:/Users/Firekula/.cache/deveco/bin/devecocli.cmd" build --modules phone tablet`
Expected: `Build completed successfully (exitCode=0)`。

- [x] **Step 3: 提交**

```bash
git add common/src/main/ets/utils/WindowManager.ts
git commit -m "feat(player): 新增手机视频方向策略与显式竖屏标记"
```

### Task 2: Player 状态来源与策略应用

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`

**Interfaces:**
- Consumes: Task 1 的 `applyVideoRotationPolicy` / `consumeExplicitPortrait`。
- Produces: 无对外接口；`mFsByManual` 为组件内部状态。

- [x] **Step 1: 新增来源标志与应用函数**

```ts
/** 横屏全屏来源：true=手动按钮（LANDSCAPE_RESTRICTED）；false=传感器（UNSPECIFIED） */
private mFsByManual: boolean = false;

private applyRotationPolicy(): void {
    WindowManager.applyVideoRotationPolicy(this.aspRatio < 1, this.mIsFullScreen,
        this.mFsByManual, this.mIsLocked);
}
```

- [x] **Step 2: 挂钩宽度比例回调（含切歌）**

`setOnSizeChangeCallback` 的 `OnSizeChange` 内 `thisClass.aspRatio = ...`、`onVideoRatioChange` 之后调用 `thisClass.applyRotationPolicy();`。

- [x] **Step 3: onWindowSizeChange 分支**

- `wPx > hPx` 分支：`mPendingFsEnter` 为 true 时置 `mFsByManual = true`（手动全屏旋转完成）；否则若 `!mIsFullScreen` 置 `mFsByManual = false`（传感器进入）；现有状态赋值后调用 `this.applyRotationPolicy()`。
- `wPx <= hPx` 分支：原有 `mPendingFsEnter` / `mIsFullScreen` 处理保留；随后：

```ts
if (WindowManager.consumeExplicitPortrait()) {
    // 退出按钮/返回键显式旋回竖屏：固定竖屏，传感器暂停（与现状一致）
    WindowManager.changeWindowDirection(window.Orientation.PORTRAIT);
} else {
    this.applyRotationPolicy();
}
```

- [x] **Step 4: enter/exit 与锁定按钮**

- `enterFullScreen()` 开头置 `this.mFsByManual = true;`（旋转完成后由尺寸回调读 pending 确认）。
- `exitFullScreen()` 开头置 `this.mFsByManual = false;`（随后 `rotateWindowPortrait` 置位显式标记）。
- 锁定 `onClick`：`mIsLocked = true; mIsShowCtl = false; this.applyRotationPolicy();`
- 解锁 `onClick`：`mIsLocked = false; mIsShowCtl = true; this.applyRotationPolicy();`
- `aboutToAppear()`：`this.mFsByManual = false; WindowManager.consumeExplicitPortrait();`（清遗留标记，防跨页继承）。

- [x] **Step 5: 静态检查 + 构建**

Run: `devecocli check arkts common/src/main/ets/components/video/Player.ets`
Run: `devecocli build --modules phone tablet`
Expected: 构建成功。

- [x] **Step 6: 提交**

```bash
git add common/src/main/ets/components/video/Player.ets
git commit -m "feat(player): 方向策略接入全屏/锁定/切歌状态"
```

### Task 3: 页面入口、删除旧接口与真机验收

**Files:**
- Modify: `product/phone/src/main/ets/pages/Video.ets:109`
- Modify: `common/src/main/ets/utils/WindowManager.ts`（删除 `enableAutoRotation`）
- Modify: `CHANGE.md` / `README.md`（版本记录）
- Modify: 本计划与设计文档（验收记录）

**Interfaces:**
- Consumes: Task 1 `enableSensorRotation`。
- Produces: 无。

- [x] **Step 1: 替换页面调用并删除旧接口**

`Video.ets` 中 `WindowManager.enableAutoRotation();` → `WindowManager.enableSensorRotation();`；确认全仓无其它引用后删除 `WindowManager.enableAutoRotation()`。

- [x] **Step 2: 静态检查 + 构建**

Run: `devecocli check arkts` 于两个改动文件；`devecocli build --modules phone tablet`。Expected: 成功。

- [x] **Step 3: 真机验收（用户配合旋转手机）**

部署到 nova 14 Ultra（`devecocli run --skip-build --device 54RUT25529005845 --module phone`），逐项执行设计文档验收矩阵：

1. 横屏视频预览（自动旋转开启）：横持 → 全屏；转回竖持 → 退出；上下颠倒竖持 → 不出现倒置竖屏界面。
2. 传感器横屏全屏 → 点锁定 → 竖持 → 保持全屏；解锁 → 竖持退出全屏。
3. 手动按钮全屏 → 竖持 → 保持横屏；反向横持 → 可跟随翻转。
4. 竖屏视频：横持 → 不进全屏不旋转；手动全屏 → 竖屏放大；锁定/解锁正常。
5. 退出全屏（按钮 + 返回键）→ 竖屏预览且不被立刻转回横屏；再横持不自动全屏。
6. 番剧页进入/手动全屏/返回不回归。

每项用 `snapshot_display` 截图留档到 `C:/Users/Firekula/AppData/Local/Temp/deveco/`；失败项记录并修复后复测。

- [x] **Step 4: 文档与提交**

`CHANGE.md` 顶部新增：

```markdown
### v0.11.1
1. 视频页方向修复：排除反向竖屏（反向横屏保留）；全屏「锁定」同时冻结窗口方向，解锁后恢复跟随；竖屏视频不再响应传感器横屏进入全屏
```

README 路线图追加 `├── v0.11.1 视频页旋转策略修复（反向竖屏/方向锁定/竖屏视频门禁）   ← 当前版本 v0.11.1`，上一行去掉"当前版本"标记。勾选本计划并追加实测记录。

```bash
git add product/phone/src/main/ets/pages/Video.ets common/src/main/ets/utils/WindowManager.ts CHANGE.md README.md docs/superpowers/specs/2026-12-31-video-rotation-lock-design.md docs/superpowers/plans/2026-12-31-video-rotation-lock.md
git commit -m "docs: 记录视频页旋转策略修复"
git checkout main && git merge --ff-only feat/video-rotation-lock
git push origin main
```

## 实施记录（2026-12-31）

- 提交：`40fabd2`（WindowManager 策略+标记）、`de6635f`（Player 接入）、`b97ea71`（策略限定手机视频页，修复番剧/平板被传感器旋转的回归风险 + 页面入口 enableSensorRotation + 删除 enableAutoRotation）、docs 提交。
- 真机 nova 14 Ultra 验收（自动旋转开启，用户配合旋转）：
  1. 传感器横持进全屏（状态栏隐藏）通过；转回竖持退出全屏通过。
  2. 横屏全屏中上下颠倒竖持 3s 无倒置界面（反向竖屏排除）通过。
  3. 传感器全屏 → 锁定 → 竖持保持横屏（方向冻结）通过；解锁（仍竖持）→ 退出全屏通过。
  4. 手动按钮全屏 → 竖持保持横屏通过；反向横持画面跟随翻转（反向横屏保留）通过。
  5. 竖屏视频（4k 竖屏风景）预览页横持无旋转/无全屏通过；竖屏视频手动按钮全屏为竖屏放大样式通过。
  6. 返回键退出全屏 → 窗口旋回竖屏，横持不再被拽回全屏（显式竖屏标记生效）通过。
  7. 守卫后回归：横竖往复进出全屏正常通过。
- 偏差与遗留：
  - 手机已横持时打开视频页：不自动进全屏（无 windowSizeChange 事件），为改造前既有行为，未纳入本次范围。
  - 横持状态打开竖屏视频：会先进横屏全屏再被策略拉回竖屏全屏（约 1 帧级过程），最终状态正确。
  - 番剧回归：真机入口全部「会员」无法起播，改为源码级确认（rotationPolicyEnabled 默认 false，Player 在番剧页不做任何方向调用）；构建 phone+tablet 通过。
  - 切歌专项（横屏全屏切竖屏视频）：未单独构造样本，逻辑由 aspRatio 回调统一驱动（与竖屏视频门禁同路径）。

### 评审修复（2026-12-31）

- `bab1809`：方向策略仅当前可见页生效（mActive 守卫 onWindowSizeChange/OnSizeChange 的策略调用与显式退出标记消费；onPageShow 恢复本页策略），修复栈内隐藏 PlayerView 抢 consume 标记导致全屏→相关视频→返回 场景被拽回横屏。
- `b97ea71` 之前已含：rotationPolicyEnabled 仅 phone Video 传 true，番剧/平板零方向调用。
- 评审采纳：竖屏分支只有显式退出才打断竖屏全屏（`aspRatio>=1 || explicitExit`），平板保持原行为（`|| !rotationPolicyEnabled`）；`rotationPolicyEnabled` 改为 @Prop。
- 复审后真机回归：横持进全屏、竖持退全屏往返正常。
