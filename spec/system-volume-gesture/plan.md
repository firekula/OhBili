# Implementation Plan: system-volume-gesture

**Input**: Feature specification from `spec/system-volume-gesture/spec.md`

## Summary

将 PlayerView 右半屏竖向滑动手势从"调节 AVPlayer 内部音量（player.getVolume/setVolume，每次起点异常重置 100%）"改为"调节系统媒体音量"：手势开始时经 `AudioVolumeGroupManager.getVolumeByStream(STREAM_USAGE_MUSIC)` 实时读取当前系统音量作为起点，滑动过程按"满屏一滑 0→最大"映射更新绑定到隐藏 `AVVolumePanel` 组件的 `volumeLevel` 状态间接设置系统音量（`position:{x:-1,y:-1}` 藏系统面板 UI），并以播放器右侧仿系统音量条（竖条+喇叭图标，自底向上填充）替代原"音量 xx%"文字提示；左半屏亮度手势与文字提示保持不变。

## Technical Context

**Language/Version**: ArkTS (项目 compatibleSdkVersion/targetSdkVersion 26.0.0，AVVolumePanel 首批 API 12 起可用 ✓)
**Primary Dependencies**: @kit.AudioKit（AVVolumePanel 组件、audio.AudioVolumeGroupManager 音量读取）、既有项目框架（theme/Player.ets 手势体系）
**State Management**: 保留项目既有 State Management V1（新增 @State 均为 V1 装饰器）
**Storage**: 无持久化（音量状态为运行时内存态）
**Testing**: 无自动化测试框架；验证采用 devecocli build + 真机部署 + 真实手势验证（系统音量条/设置页对照）
**Target Platform**: HarmonyOS 手机（真机为主；模拟器无真实音量展示，仅验 UI 不崩）
**Project Type**: 多模块 HarmonyOS 应用（common HAR + product/phone HAP），改动全部落在 common 层
**Performance Goals**: 手势过程音量设置即时生效（AVVolumePanel 状态驱动，无网络/异步等待）；音量条填充与手势帧同步
**Constraints**: 普通应用无直接设置系统音量的公开 API（AudioManager.setVolume 已废弃且替代接口仅系统应用）——必须走 AVVolumePanel；SC-001 手势覆盖率 100%、SC-002 起点准确率 100%、SC-004 亮度手势零回归
**Scale/Scope**: 增量小特性：1 个文件改动（Player.ets）+ 2 个新增图标资源，无新建类/页面

## Project Structure

### Documentation (this feature)

```text
spec/system-volume-gesture/
├── spec.md              # 需求规格（已评审确认）
└── plan.md              # 本文件（/spec-plan 产物）
```

### Source Code (repository root)

```text
common/src/main/ets/components/video/
└── Player.ets                       # [修改] 全部改动集中于此：import @kit.AudioKit、
                                     #   隐藏 AVVolumePanel 挂载、手势三分支改写（start/update/end）、
                                     #   仿系统音量条 @Builder、移除手势路径 player.getVolume/setVolume

common/src/main/resources/base/media/
├── ic_volume_normal.svg             # [新增] 喇叭正常音量图标（白色，音量>0）
└── ic_volume_mute.svg               # [新增] 喇叭静音图标（白色，音量=0）

spec/feature.json                    # [已切换] 指向 spec/system-volume-gesture
```

**Structure Decision**: 遵循项目既有架构，改动收敛于手势与 UI 所在的 Player.ets 单文件（逻辑总量小，不值得拆控制器类）；图标资源按项目既有 svg/png 混用惯例新增两个 svg。IPlayer/AvPlayer 的 getVolume/setVolume 接口保留不动（仅手势路径停止调用，避免无谓扩散改动到 IjkPlayer/AvPlayer/tablet 侧）。

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| 新增 2 个图标资源文件 | 仿系统音量条需要喇叭图标，资源库无任何音量图标 | 文字 emoji（🔊/🔈）被否决：与项目既有 svg 图标体系不一致、渲染样式不可控 |
| Player.ets 单文件承载面板+手势+音量条 UI | 三者强耦合于同一手势生命周期与组件树（AVVolumePanel 必须常驻渲染、音量条状态由手势驱动） | 拆独立 SystemVolumeController 类被否决：AVVolumePanel 是 @Component 必须在 build 树内、状态绑定需 @State 在 struct 内，拆类只会增加胶水代码 |

## Research & Decisions

- **D1 系统音量设置路径——隐藏 AVVolumePanel**：`AVVolumePanel({volumeLevel: @Prop number, volumeParameter: {position: {x:-1, y:-1}}})` 常驻挂载于 PlayerView build 根部（非条件渲染，保证组件已渲染后手势设置即时生效，规避官方 FAQ "未渲染时设置无效"问题）；修改绑定的 @State 状态即设置系统音量；`position` 屏外坐标隐藏系统音量提示 UI（官方文档明示该用法，且要求隐藏时必须提供自定义面板——本特性的音量条即自定义面板）。被否决：AudioManager.setVolume（API 9 起废弃，替代接口仅系统应用）、AudioVolumeGroupManager.setVolume（同系统应用限制）。
- **D2 起点实时读取**：每次手势 onVPanStart 调 `audio.getAudioManager().getVolumeManager().getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC)`（同步返回，SDK 26 可用）读取当前系统音量为起点，同时 `getMaxVolumeByStream` 刷新最大值缓存——无论物理音量键/系统设置/上手势改过，起点恒为真实当前值（SC-002）。不缓存上次手势结果（自愈，无累计漂移）。
- **D3 映射关系**：沿用现有 `GESTURE_VPAN_RANGE`（350vp 满屏一滑）与现有方向语义（上滑增大：`target01 = start/max - offsetY/350`，clamp 0~1）；目标音量 = `Math.round(target01 * max)`（系统音量为整数刻度）；volumeLevel 本身支持越界钳制（文档明示超出 min/max 视为边界值），双保险。
- **D4 streamVolumeChange 监听（采纳 B站客户端方案）**：`audioVolumeManager.on('streamVolumeChange', STREAM_USAGE_MUSIC, cb)` 订阅系统音量变化：回调中以事件真实音量（streamVolumeEvent.volume）刷新 mSysVolume/mVolumeFillRatio/图标档位——音量条显示永远锚定真实系统音量（AVVolumePanel 设置被系统钳制/延迟时 UI 不漂移），物理音量键改动时若音量条可见亦同步刷新（对齐 B站"监听同步保持视觉反馈正确"）；aboutToAppear 订阅、aboutToDisappear 取消订阅。手势起点仍每次实时读取（D2 不变，监听是显示层同步而非起点数据源）。
- **D5 音量条 UI（仿系统样式）**：播放器区域右边缘内侧约 16vp、垂直居中的圆角竖条容器（约 48×200vp，theme.playerControlBg 背景）；顶部喇叭图标 28vp 白色（音量 0 → ic_volume_mute，否则 ic_volume_normal）；下方自底向上的填充轨道（Stack Bottom 对齐，轨道宽 6vp 半透明白，填充条高度 = 音量比例 × 轨道高，纯白）。手势过程中实时更新（@State 驱动），手势结束 500ms 后隐藏（setTimeout，新手势开始时清除）。
- **D6 亮度分支零改动**：onVPanStart/Update/End 中亮度分支保持 mGestureHint 文字提示路径原样；仅音量分支切换到新状态与音量条。原"音量 xx%"文字路径随音量分支一并移除。
- **D7 手势路径移除 player 音量调用**：onVPanStart 的 `this.player.getVolume()` 与 onVPanUpdate 的 `this.player.setVolume(target)` 删除（FR-008）；IPlayer 接口与 AvPlayer/IjkPlayer 实现保留不动（避免扩散改动；接口方法留存不碍编译）。
- **D8 生命周期安全**：隐藏计时器句柄在 aboutToDisappear 清除；多个 PlayerView 实例（页面栈）各自持有独立面板与状态，前台实例接收手势，无跨实例干扰。

## Data Model

```text
PlayerView 新增运行时状态（全部内存态，无持久化）
  @State mSysVolume: number          # 绑定 AVVolumePanel.volumeLevel 的系统音量值（0~max 整数）
  @State mVolumeBarVisible: boolean  # 仿系统音量条显隐
  @State mVolumeFillRatio: number    # 音量条填充比例 0.0~1.0（mSysVolume/max）
  private mVolGestureStart: number   # 本次手势起始系统音量（绝对刻度）
  private mSysVolumeMax: number      # 系统最大音量（每次手势开始刷新，不硬编码 15）
  private mVolumeHideTimer: number   # 音量条隐藏 setTimeout 句柄（-1 无）

系统音量实体（@kit.AudioKit 提供，非本特性建模）
  当前值 getVolumeByStream / 最大值 getMaxVolumeByStream / 流类型 STREAM_USAGE_MUSIC
```

## Contracts & Interfaces

```text
Player.ets（唯一改动文件）
  import { audio, AVVolumePanel } from '@kit.AudioKit'
                                     # 新增 import；audio 用于音量读取

  build() 根部常驻挂载
  AVVolumePanel({
    volumeLevel: this.mSysVolume,    # @Prop 绑定：状态变化 → 设置系统音量
    volumeParameter: { position: { x: -1, y: -1 } }  # 屏外坐标隐藏系统面板 UI
  }).width(1).height(1)              # 最小占位，不参与可见布局

  onVPanStart(event)                 # 音量分支：实时读取 getVolumeByStream 为起点、
                                     #   刷新 getMaxVolumeByStream、清除隐藏计时器、
                                     #   置 mVolumeBarVisible=true
                                     # 亮度分支：保持现状（WindowManager.getWindowBrightness）

  onVPanUpdate(event)                # 音量分支：target01 = start/max - offsetY/350（clamp 0~1）
                                     #   → mSysVolume = round(target01*max)
                                     #   → mVolumeFillRatio = mSysVolume/max
                                     #   （移除 player.setVolume 与"音量 xx%"文字）
                                     # 亮度分支：保持现状（setWindowBrightness + 文字提示）

  onVPanEnd(event)                   # 音量分支：500ms setTimeout 隐藏音量条
                                     # 亮度分支：保持现状（隐藏文字提示）

  @Builder volumeGestureBar()        # 仿系统音量条：右缘 16vp 垂直居中圆角容器 +
                                     #   喇叭图标（0→mute / >0→normal）+ 自底向上填充条

资源契约
  $r('app.media.ic_volume_normal')   # 新增 svg，必须存在于 common resources/base/media
  $r('app.media.ic_volume_mute')     # 新增 svg，同上

不动契约
  IPlayer/AvPlayer/IjkPlayer 的 getVolume/setVolume 接口签名保留
  左半屏亮度手势行为、GESTURE_VPAN_RANGE 常量、横滑 seek 手势、双击/单击手势：零改动
```
