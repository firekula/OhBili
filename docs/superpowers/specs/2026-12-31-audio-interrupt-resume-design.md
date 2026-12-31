# 音频焦点打断解除后自动续播（v0.11.5）

## 问题

播放进行中，被闹钟、来电等音频焦点打断时视频会暂停；占用解除后停在暂停态，不会自动继续播放。

## 根因

- 系统对 `INTERRUPT_HINT_PAUSE` 采用强制打断（`INTERRUPT_FORCE`），AVPlayer 由系统直接暂停，应用无需也不可干预。
- 占用解除时系统发送 `INTERRUPT_HINT_RESUME`，按官方规格该提示为共享打断（`INTERRUPT_SHARE`）：**系统只发事件，必须由应用自行调用 `play()` 续播**。
- OhBili 的 `AvPlayer` 封装只监听了 `bufferingUpdate/seekDone/error/stateChange`，从未注册 `audioInterrupt`，因此 RESUME 事件无人处理，播放永久停在暂停态。

参考：`媒体开发实践/基于AVPlayer播放长视频实践` 焦点管理章节、`音频焦点介绍` 处理音频焦点变化章节。

## 实现方案

在 `common/src/main/ets/player/AvPlayer.ets` 的 `setAVPlayerCallback()` 内注册 `audioInterrupt`：

- `INTERRUPT_FORCE` + `INTERRUPT_HINT_PAUSE`：置 `audioInterrupted = true`，等待 RESUME；`HINT_STOP` 为永久失去焦点，清除标记（后续不会再有 RESUME）。
- `INTERRUPT_SHARE` + `INTERRUPT_HINT_RESUME`：仅当 `audioInterrupted` 为真、`autoPlay` 为真且实例处于 `paused` 时调用 `play()` 续播。
- 显式操作清除标记：`play()`、`pause()`、`stop()`、`release()`、`setDataSource()`、`switchSource()`、`setAutoPlay(false)`、实例重建。保证打断期间用户手动暂停、切源、离开页面后不会被 RESUME 拉回播放（隐藏页不「幽灵」出声）。
- 保留实例身份守卫 `this.avPlayer !== player`，重建后旧实例的迟到中断事件一律丢弃。
- 新增一行中断事件日志（`force/hint`），便于线上定位焦点问题。

续播后 `stateChange('playing')` 走既有链路：更新 UI/播控中心、恢复弹幕对齐（`resumeDanmakuAfterSourceSwitch`）、后台时重新申请 audioPlayback 长时任务，无需额外改动。

## 验证（模拟器 MatePad Pro 13，tablet）

因模拟器无时钟/来电，用临时探针（验证后已删除）在本应用内拉起 `STREAM_USAGE_ALARM` + `INDEPENDENT_MODE` 音频流 20s，制造真实系统焦点中断：

- 正向：`force=0 hint=2`（FORCE/PAUSE）→ `state paused` → 20s 后 `force=1 hint=1`（SHARE/RESUME）→ 打印 `resume playback` → `state playing`，进度 79s 持续前进。
- 反向：打断期间返回退出视频页 → 播放器 `released`，RESUME 不再起播（无幽灵出声）。
- 常规回归：最终包正常起播、`state playing` 进度前进；`devecocli build --modules phone tablet` 通过，`check arkts` 无新增错误。

## 遗留

- 打断期间通过播控中心「暂停」按钮显式暂停的场景未在设备上复测（模拟器缺少 avsession 管理工具）；逻辑上 `session.on('pause') → player.pause()` 会清除打断标记。
- 真机来电/闹钟建议在 nova 14 Ultra 上补一次走查。
