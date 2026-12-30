# 视频页旋转策略（反向竖屏排除 / 锁定方向 / 竖屏视频门禁）设计

日期：2026-12-31
状态：待确认

## 背景与问题

用户反馈三点（手机端视频页）：

1. 关闭系统旋转锁定（自动旋转开启）后，把手机上下颠倒，画面也跟到反向竖屏（倒置界面）——反向竖屏不该出现（反向横屏可保留）。
2. 传感器横向触发全屏后，点「锁定」只锁了触摸控制栏，手机转回竖屏时窗口仍跟着转、退出全屏；期望锁定后方向也被冻结。
3. 竖屏视频（宽高比 < 1）在传感器感应到横屏时也会进全屏；期望不做任何操作（保持竖屏）。

## 现状

- 视频页进入：`WindowManager.enableAutoRotation()` = `AUTO_ROTATION_RESTRICTED`（竖/横/反向竖/反向横四方向，受控制中心旋转开关控制）。
- 全屏驱动：`Player.onWindowSizeChange` 只看窗口宽高（`w>h` 进全屏、`w<h` 且全屏则退出），不看视频比例。
- 锁定：`mIsLocked`（`playerLocked`）仅吞触摸与控制栏，不改变窗口方向策略。
- 手动全屏：`enterFullScreen` 旋转 `LANDSCAPE`（竖窗→横窗）或 `PORTRAIT`（竖屏视频平板横窗→竖窗）；退出全屏旋转 `PORTRAIT`。旋转完成后偏好方向停留为固定值（PORTRAIT/LANDSCAPE），传感器不再驱动——即当前退出全屏后传感器入口实际失效，直到重新进页面。
- 平板页（`product/tablet/.../Video.ets`）不调用自动旋转，依赖系统；番剧页 `lockPortrait` 起步、手动全屏。均不在本次范围。

## 目标 / 非目标

目标（仅 phone）：

1. 反向竖屏不出现；反向横屏保留。
2. 全屏「锁定」同时冻结方向：锁定期间传感器旋转不改变窗口、不退出全屏；解锁后恢复跟随。
3. 竖屏视频：传感器横屏不触发全屏、不发生窗口旋转；手动全屏按钮仍是竖屏 B 站样式。

非目标：

- 平板与番剧页方向策略不变。
- 不改全屏布局/控制栏/端屏/侧面板逻辑。
- 不新增 display 监听或轮询（方向来源继续用 `windowSizeChange`）。
- 不持久化方向偏好（跨页面不记忆）。

## 方案（已选 A）

`WindowManager` 新增策略函数，`Player` 在关键状态点调用；页面进入改用新策略。

### 方向策略表（仅 phone 生效）

| 状态 | 策略 |
|---|---|
| 竖屏视频（`aspRatio < 1`，任意全屏/锁定状态） | `PORTRAIT` |
| 锁定中 | `LOCKED`（窗口方向冻结在当前屏幕方向） |
| 手动按钮进入的横屏全屏 | `AUTO_ROTATION_LANDSCAPE_RESTRICTED`（随传感器在横/反向横间切换，受控制中心旋转开关控制；不会掉回竖屏） |
| 其它（预览、传感器触发的全屏） | `AUTO_ROTATION_UNSPECIFIED`（系统判定方向，手机通常为竖/横/反向横三向——排除反向竖屏；受控制中心旋转开关控制） |

### 状态来源区分（关键）

`onWindowSizeChange` 两种进入横屏来源必须分开：

- **手动**：`enterFullScreen` 设置了 `mPendingFsEnter` 且旋转完成 → `mFsByManual = true` → 横屏全屏策略 `LANDSCAPE_RESTRICTED`。
- **传感器**：无 pending 的横窗变化（用户在预览态转了手机）→ `mFsByManual = false` → 保持 `UNSPECIFIED`，转回竖屏即退出全屏（现状交互保留）。

**显式退出**（退出按钮/系统返回）会把窗口旋回竖屏；若此时手机仍横持，`UNSPECIFIED` 会立刻再转回横屏造成"退不出去"。因此 `WindowManager.rotateWindowPortrait()` 记录一次性标记 `explicitPortraitPending`：`Player.onWindowSizeChange` 竖屏分支先消费该标记——有标记（显式退出）→ 应用 `PORTRAIT`（传感器暂停，与现状一致）；无标记（用户物理转回竖屏）→ 应用 `UNSPECIFIED`（继续跟随）。

### 调用点（Player.ets）

- `OnSizeChange`（aspRatio 更新，含切歌/换集）→ `applyRotationPolicy()`。
- `onWindowSizeChange` 全部分支在状态落定后 → `applyRotationPolicy()`。
- `enterFullScreen`：横屏视频手动路径置 `mPendingFsEnter`，旋转完成后由尺寸回调认定手动来源。
- `exitFullScreen`：保持现有先 `rotateWindowPortrait()` 的行为（标记由 WindowManager 记录）。
- 锁定/解锁按钮 `onClick`：置/清 `mIsLocked` 后立即 `applyRotationPolicy()`。
- `aboutToAppear` 清 `mFsByManual` / 消费遗留标记（防跨页泄漏）。

### 页面

`product/phone/.../Video.ets:109` 的 `WindowManager.enableAutoRotation()` 改为新方法 `WindowManager.enableSensorRotation()`（`AUTO_ROTATION_UNSPECIFIED`）；`enableAutoRotation` 无其它调用点后删除（保留 `lockPortrait`/`rotateWindowPortrait` 供番剧页与离页兜底）。

### 平板与番剧

- `WindowManager` 策略函数首行 `deviceInfo.deviceType !== 'phone'` 直接返回；平板页面不调用新方法，行为零变化。
- 番剧页不调用 `enableSensorRotation`，原有 `lockPortrait` + 手动全屏逻辑保留；`explicitPortraitPending` 标记若被番剧返回路径置位，由下一个播放器尺寸回调消费或 `aboutToAppear` 清理，不影响布局。

## 风险与验证

- `AUTO_ROTATION_UNSPECIFIED` 的方向集合由系统判定：目标真机 nova 14 Ultra 预期排除反向竖屏；若实测仍出现反向竖屏，回退方案 = 在预览态加 `display.getDefaultDisplaySync().rotation === 2` 检测并强制 `PORTRAIT` 纠偏（design 不预先实现，实测不过再加）。
- 锁定后解锁若手机仍竖持 → 全屏立即退出（预期行为，与「锁定只冻结到解锁」一致）。
- 竖屏视频从横屏全屏上层进入（相关视频）→ 窗口转竖并保持竖屏全屏样式；属预期。

### 真机验收矩阵（nova 14 Ultra）

1. 横屏视频预览，手机关自动旋转锁定（开启自动旋转），横持 → 全屏；转回竖持 → 退出；全程倒置竖持 → 不出现倒置竖屏界面。
2. 传感器横屏全屏 → 点锁定 → 手机竖持 → 画面保持横屏全屏、不退出；解锁 → 竖持时退出全屏。
3. 手动按钮全屏 → 手机竖持 → 保持横屏（LANDSCAPE_RESTRICTED 生效）；反向横持 → 可跟随翻转。
4. 竖屏视频：横持手机 → 不进全屏、不旋转；手动全屏 → 竖屏 B 站样式放大；锁定/解锁正常。
5. 退出全屏（按钮与返回键）→ 竖屏预览且不会被立刻转回横屏；再横持 → 不自动全屏（PORTRAIT 锁定，与现状一致）。
6. 平板 build 回归（运行行为不在本次范围）。
7. 番剧页：进入竖屏、手动全屏、返回路径不回归。

## 待确认项

- 无（三点需求与方向集合已由用户确认：只排反向竖屏、反向横屏保留；锁定冻结方向；竖屏视频横屏无操作）。
