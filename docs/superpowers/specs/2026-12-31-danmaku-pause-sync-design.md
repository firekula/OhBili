# 弹幕暂停/锁屏时间轴对齐 设计

日期：2026-12-31
状态：已实现并真机验证通过（2026-12-31，nova 14 Ultra）

## 意图与原因

用户反馈：暂停视频时弹幕不停，弹幕与画面错位；偶发重复弹幕，触发条件不明。

真机日志（DFMDBG 采样：视频时间 vs 弹幕绝对时间 `dmTime + (pn-1)*DANMAKU_TIME`）确认四个独立成因：

1. **弹幕计时基于墙钟**：DanmakuFlameMaster 的 `SystemClock.uptimeMillis()` 实为 `new Date().getTime()`，与播放器时钟无关。
2. **锁屏/休眠冻结进程**：屏幕熄灭后即使持有 audioPlayback 长时任务，进程仍被系统冻结（59s 锁屏视频只前进 2.9s）；唤醒后 JS 解冻，弹幕计时器按墙钟一次性追补 ≈ 休眠时长，弹幕永久超前（实测 20s 锁屏超前 16s、59s 锁屏超前 55s）。超前的弹幕在视频真正到达该时间点时再次出现，形成"重复"观感。
3. **暂停恢复累计滞后**：库 `DanmakuView.resume()` 内部有 100/200/300/400ms 延迟重试链（`mResumeRunnable`），每次暂停/恢复额外滞后约 1s，可累积（实测一次往返 delta 由 -0.85s 变为 -1.75s）。
4. **缓冲与重播**：Buffering START 未冻结弹幕，停滞期间视频时间冻结而弹幕继续；重播时 PLAY 回调读到 avplayer 陈旧位置（实测 23000ms），按它对齐会让弹幕跳到未来。

## 方案（应用侧，不改 HAR）

在 `common/src/main/ets/components/video/Player.ets` 增加时间轴对齐原语并接入各生命周期：

- `alignDanmakuToVideo(reason)`：仅当处于 `IPlayStatus.PLAY`、弹幕已 prepared、无换源挂起点（`mDanmakuResumeAtMs < 0`）时，读取 `player.getCurrentTime()`，按 `videoMs - (danmakuPn-1)*DANMAKU_TIME` 计算段内偏移并 `mDanmakuModel.start(offset)` 一次定位；若视频已跨段，先更新 `danmakuPn`（@Watch 触发分段拉取），由 `prepared()` 回调再对齐。
- `alignDanmakuSoon(reason)`：延迟 250ms 再对齐，等待 avplayer 刷新真实播放位置，避免 PLAY 回调瞬间的陈旧值。
- 接入点：
  - PLAY：无挂起点且已 prepared → `alignDanmakuSoon('play')`；未 prepared → 保留库 `resume()` 重试（内部延迟链），由 `prepared()` 兜底对齐。
  - `prepared()` 完成：`alignDanmakuToVideo('prepared')`（覆盖首播、分段切换、换源后重新解析）。
  - Buffering START → `mDanmakuModel.pause()`；Buffering END 且 PLAY → `alignDanmakuToVideo('bufferend')`。
  - `onPageStateUpdated` 的 `onPageShow`：`mState == PLAY` 时 `alignDanmakuToVideo('pageshow')`（锁屏/后台冻结回前台）。
  - 漂移守护：`onTimeUpdate` 中每 3s 采样，若 `|dmAbs - videoMs| > 3000` 且 PLAY/非缓冲/非暂停/无挂起点，`alignDanmakuToVideo('drift')`（兜底系统冻结、倍速等）。
- 换源续播路径保持原语义：`mDanmakuResumeAtMs >= 0` 时优先按挂起点 `start(offset)`，对齐原语让路。

## 验收

真机（nova 14 Ultra，57s 测试视频，delta = 弹幕绝对时间 - 视频时间）：

- 正常播放：修复前 -800~-880ms，修复后 +30~+180ms 稳定。
- 暂停 12~13s 恢复：delta -70ms → +46ms（修复前每轮累计约 -1s）。
- 锁屏 20s：解锁后首个采样 +16238ms，漂移守护在一个采样周期内校正到 -207ms（修复前 59s 锁屏残留 +55s）。
- 重播：`align reason=play, offset=128`，无陈旧位置跳变。
- `devecocli build --modules phone tablet` 通过；真机 Smoke PASS；截图确认播放与弹幕正常。

## 边界与风险

- 对齐以视频当前段内时间为准，跨 6 分钟分段依赖 `danmakuPn` @Watch 重拉与 `prepared()` 对齐。
- 倍速播放（≠1.0）下弹幕仍按实时速度滚动，守护会在漂移超过 3s 时重锚，可能出现低频校正；如需完全一致需库级变速支持。
- 对齐采用 `start()`（seek+播放）而非 `resume()`，会清空屏上弹幕重绘；仅在漂移/恢复等事件发生，属可接受的一过性刷新。
