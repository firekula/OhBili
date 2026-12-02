---
description: "Task list for system-volume-gesture feature implementation"
---

# Tasks: system-volume-gesture

**Input**: Design documents from `spec/system-volume-gesture/`
**Prerequisites**: plan.md (required), spec.md (required for user stories)

**Tests**: 无自动化测试框架；验证采用构建 + 真机部署 + 用户真实手势验证（系统音量对照），不生成测试任务。

**Organization**: 单用户故事（US1）特性，任务按 Setup → Foundational → US1 → Polish → Verification 分阶段，全部实现任务收敛于 Player.ets 单文件与 2 个新增图标资源。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、无未完成依赖）
- **[Story]**: 所属用户故事（本特性仅 US1）
- 描述中含精确文件路径

## Path Conventions

- 项目为多模块 HarmonyOS 工程：改动全部位于 `common/src/main/ets/components/video/Player.ets` 与 `common/src/main/resources/base/media/`
- 验证产物：`product/phone/build/default/outputs/default/phone-default-signed.hap`，部署目标为真机（序列号 54RUT25529005845）

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: 新增音量条所需的图标资源（资源库现无任何音量图标）

- [X] T001 [P] 新增喇叭正常音量图标（白色描边 svg，28vp 显示）至 common/src/main/resources/base/media/ic_volume_normal.svg
- [X] T002 [P] 新增喇叭静音图标（白色描边 + 斜杠 svg，28vp 显示）至 common/src/main/resources/base/media/ic_volume_mute.svg

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: US1 的前置基础设施——状态成员、隐藏 AVVolumePanel 挂载、streamVolumeChange 订阅（全部在 Player.ets，串行执行避免同文件冲突）

**⚠️ CRITICAL**: 本阶段完成前不得开始用户故事实现

- [X] T003 在 common/src/main/ets/components/video/Player.ets 新增 `import { audio, AVVolumePanel } from '@kit.AudioKit'` 与运行时状态成员：@State mSysVolume/mVolumeBarVisible/mVolumeFillRatio、private mVolGestureStart/mSysVolumeMax/mVolumeHideTimer（按 plan.md Data Model 定义）
- [X] T004 在 common/src/main/ets/components/video/Player.ets 的 build() 根部常驻挂载隐藏 AVVolumePanel：volumeLevel 绑定 mSysVolume、volumeParameter 设 position {x:-1, y:-1}、宽高 1vp 最小占位（非常驻条件渲染，依赖 T003）
- [X] T005 在 common/src/main/ets/components/video/Player.ets 的 aboutToAppear/aboutToDisappear 中订阅/取消 streamVolumeChange（STREAM_USAGE_MUSIC）：回调按事件真实音量刷新 mSysVolume/mVolumeFillRatio/图标档位；aboutToDisappear 同时清理 mVolumeHideTimer 计时器句柄（依赖 T003）

**Checkpoint**: 隐藏面板与同步监听就绪，手势改写可开始

---

## Phase 3: User Story 1 - 右半屏竖滑调节系统媒体音量 (Priority: P1) 🎯 MVP

**Goal**: 右半屏上下滑动实时调节系统媒体音量（非 AVPlayer 内部音量），仿系统音量条随动显示，松手 500ms 隐藏；起点恒为当前真实系统音量

**Independent Test**: 真机播放视频，右半屏上下滑 → 系统音量真实变化（系统音量条/设置页对照）、音量条填充与图标随动；物理键改音量后再滑 → 起点为新值；左半屏亮度手势零回归

### Implementation for User Story 1

- [X] T006 [US1] 改写 common/src/main/ets/components/video/Player.ets 的 onVPanStart 音量分支：实时调 getVolumeByStream(STREAM_USAGE_MUSIC) 读当前系统音量为起点存 mVolGestureStart、getMaxVolumeByStream 刷新 mSysVolumeMax、清除 mVolumeHideTimer、置 mVolumeBarVisible=true；移除 player.getVolume() 调用（依赖 T004）
- [X] T007 [US1] 改写 common/src/main/ets/components/video/Player.ets 的 onVPanUpdate 音量分支：按 target01 = mVolGestureStart/mSysVolumeMax − offsetY/350（clamp 0~1）计算，mSysVolume = Math.round(target01 × mSysVolumeMax)、mVolumeFillRatio 同步刷新；移除 player.setVolume() 调用与"音量 xx%"文字提示路径（依赖 T006）
- [X] T008 [US1] 改写 common/src/main/ets/components/video/Player.ets 的 onVPanEnd 音量分支：启动 500ms setTimeout 置 mVolumeBarVisible=false（句柄存 mVolumeHideTimer）；亮度分支保持现状（依赖 T006）
- [X] T009 [US1] 在 common/src/main/ets/components/video/Player.ets 新增 @Builder volumeGestureBar 仿系统音量条（右缘 16vp 垂直居中、约 48×200vp 圆角容器 theme.playerControlBg、顶部 28vp 喇叭图标按 mSysVolume 分档 0→ic_volume_mute / >0→ic_volume_normal、下方 6vp 自底向上填充轨道）并在播放器层挂载，mVolumeBarVisible 驱动显隐（依赖 T001、T002、T004）

**Checkpoint**: 右滑调系统音量 + 音量条 UI 完整可用，亮度手势无回归

---

## Phase 4: Polish & Cross-Cutting Concerns

**Purpose**: 收尾自查，确保无残留与 ArkTS 约束符合

- [X] T010 自查 common/src/main/ets/components/video/Player.ets：确认手势路径无 player.getVolume/setVolume 残留调用、无"音量"文字提示残留；确认新增代码符合 ArkTS 约束（V1 @State 装饰器、对象字面量显式类型、无 any）；确认亮度/横滑/双击/单击手势路径零改动

---

## Phase 5: Verification

<!-- verification_scope: build-only -->

**Purpose**: 构建与部署验证（核心手势验收由用户在真机完成，系统音量变化无法被 UI 自动化断言）

- [X] T011 构建工程并修复编译错误（`devecocli build --modules phone`，迭代修复直至成功）
- [X] T012 部署签名包至真机（序列号 54RUT25529005845，`hdc -t 54RUT25529005845 install -r product/phone/build/default/outputs/default/phone-default-signed.hap`，保留登录态）

> **验收记录**：真机验收通过（2026-12-03，nova 14 Ultra）——右滑系统音量真实变化、起点实时准确、音量条随动与图标分档、500ms 隐藏、亮度/横滑/双击零回归，全部由用户确认通过。12/12 任务完成。

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: 无依赖，T001/T002 可并行
- **Foundational (Phase 2)**: 依赖 Setup 完成（T004/T009 需图标存在）；T003 → T004 → T005 串行（同文件）
- **User Story 1 (Phase 3)**: 依赖 Foundational 完成；T006 → T007/T008 串行、T009 与 T007/T008 无强依赖但同文件建议串行
- **Polish (Phase 4)**: 依赖 US1 全部完成
- **Verification (Phase 5)**: 依赖 Polish 完成

### 📊 Dependency Graph

```mermaid
graph TD
    T001[T001 ic_volume_normal.svg] --> T009
    T002[T002 ic_volume_mute.svg] --> T009
    T003[T003 import+状态成员] --> T004
    T003 --> T005
    T004[T004 隐藏AVVolumePanel挂载] --> T006
    T004 --> T009
    T005[T005 streamVolumeChange订阅]
    T006[T006 onVPanStart改写] --> T007
    T006 --> T008
    T007[T007 onVPanUpdate改写] --> T010
    T008[T008 onVPanEnd改写] --> T010
    T009[T009 音量条@Builder] --> T010
    T010[T010 Polish自查] --> T011
    T011[T011 构建] --> T012[T012 真机部署]
```

### ⚡ Parallel Execution Guide

| Phase | Tasks | Required Files | Execution Notes |
|-------|-------|---------------|-----------------|
| Setup | T001, T002 | 两个独立 svg 文件 | 可并行；svg 需白色可见于深色背景 |
| Foundational | T003 → T004 → T005 | Player.ets | 同文件必须串行，按 ID 顺序 |
| US1 | T006 → (T007, T008) → T009 | Player.ets | 同文件建议整体串行 T006→T007→T008→T009 |
| Polish | T010 | Player.ets | 依赖 US1 全部完成 |
| Verification | T011 → T012 | 构建产物 + 真机 | 构建成功后部署 |

---

## Implementation Strategy

### MVP First (单故事即 MVP)

1. 完成 Phase 1 Setup（图标）
2. 完成 Phase 2 Foundational（状态+面板+监听）
3. 完成 Phase 3 US1（手势三分支+音量条）
4. 完成 Phase 4 Polish 自查
5. Phase 5 构建部署，用户真机验收

---

## Notes

- 全部实现改动收敛于 Player.ets 单文件 + 2 个 svg，无新建类/页面
- IPlayer/AvPlayer/IjkPlayer 的 getVolume/setVolume 接口签名保留不动（仅手势路径停止调用）
- GESTURE_VPAN_RANGE=350、亮度分支、横滑 seek、双击/单击手势：零改动
- 隐藏 AVVolumePanel 必须常驻挂载（非条件渲染），规避"未渲染时设置无效"
- 音量条图标分档：mSysVolume==0 → mute，否则 normal
- **总任务数**: 12（Setup 2 / Foundational 3 / US1 4 / Polish 1 / Verification 2）
- **US1 任务数**: 4（T006~T009）
- **并行机会**: T001‖T002（Setup）；其余同文件串行
- **独立验收标准**: 右滑系统音量真实变化、起点=当前真实音量、音量条随动、亮度零回归
- **MVP 范围**: 全部任务（单故事特性）
- **验证范围**: build-only（构建+真机部署；手势核心验收由用户真机完成）

---

## Parallel Example

```bash
# Setup 阶段两个图标资源并行创建（不同文件，无依赖）：
Task: "T001 新增 ic_volume_normal.svg 至 common/src/main/resources/base/media/"
Task: "T002 新增 ic_volume_mute.svg 至 common/src/main/resources/base/media/"

# 其余阶段（Foundational/US1/Polish）改动均集中于 Player.ets 单文件，整体串行执行：
# T003 → T004 → T005 → T006 → T007 → T008 → T009 → T010 → T011 → T012
```

