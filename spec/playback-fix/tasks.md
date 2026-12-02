# Tasks: playback-fix

**Input**: Design documents from `spec/playback-fix/`
**Prerequisites**: plan.md (required), spec.md (required for user stories)

**Tests**: 无自动化测试框架；验证采用构建+部署+UI 验证（见 Verification 阶段）。

**Organization**: 任务按用户故事分组（US1 切换不串台 P1 / US2 起播快 P1 / US3 故障可恢复 P1 / US4 充电标志 P2 / US5 充电播放提示 P2）。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、无未完成依赖）
- **[Story]**: 所属用户故事（US1~US5，映射 spec.md）
- 描述含精确文件路径

## Path Conventions

- 多模块 HarmonyOS 工程：公共代码在 `common/src/main/ets/`（HAR），页面在 `product/phone/src/main/ets/pages/`（HAP）
- 本文任务路径均相对仓库根 `F:\Work\OHProj\OhBili\`
- spec 产物位于 `spec/playback-fix/`

---

## Phase 1: Setup

**Purpose**: 确认干净起点，避免把既有工作区问题误归因于本次改动

- [X] T001 基线构建确认：运行 devecocli build，确认当前工作区编译通过（失败先排查与本次无关的既有问题）

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: 全部用户故事依赖的数据模型、业务码透出与代理核心重构

**⚠️ CRITICAL**: 本阶段完成前不得开始用户故事

- [X] T002 [P] BaseVideo 增加充电专属字段 isElecExclusive?: boolean，common/src/main/ets/model/response/Response.ts
- [X] T003 [P] 新增 ArchiveBadge 接口（text?/bg_color?），MajorArchive 增加 badge?: ArchiveBadge，common/src/main/ets/model/response/DynamicFeedResponse.ts
- [X] T004 [P] SpaceArcItem 增加 is_charging_arc?: number，common/src/main/ets/model/response/SpaceArcSearchResponse.ts
- [X] T005 新增 PlayUrlRequestResult 接口（success/bizCode/bizMessage/data），实现 requestPlayUrlWbiDashDetail 透出 B 站业务码与消息；原 requestPlayUrlWbiDash 委托新方法保持签名兼容（VideoDialogs 等既有调用零改动），common/src/main/ets/network/ApiManager.ets
- [X] T006 LocalDashServer 重构为进程单例+会话路由：static getInstance()；内部 DashProxySession（sid/mpdContent/allowedHosts）会话表；startSession(sid)/updateSessionMpd(sid,mpd)/updateSessionHosts(sid,urls)/stopSession(sid)；MPD 请求按路径查询参数 sid 路由到对应会话内容、未知 sid 返回 404；分段白名单校验取全部活跃会话主机并集；活跃会话归零时关闭监听、下次 startSession 按需重启；废弃逐实例 start() 全量语义，common/src/main/ets/player/LocalDashServer.ets

**Checkpoint**: 基础就绪——模型字段、业务码透出、单例代理会话路由可用

---

## Phase 3: User Story 1 - 切换视频不串台 (Priority: P1) 🎯 MVP

**Goal**: 多个 PlayerView 实例共存（页面栈 push 场景）时，各实例的 MPD 请求路由到各自会话，新页播放新视频内容

**Independent Test**: 模拟器受控复现——播放视频 A → 点关联视频进 B 页 → hdc fport 抓取 B 页代理 MPD → 内容 aid 应为 B（不等于 A）

- [X] T007 [US1] DashMpdBuilder 支持 MPD 路径携带 sid 查询参数（options.mpdPath 由调用方传入 "/dash.mpd?sid={sid}"，分段 BaseURL 逻辑不变），common/src/main/ets/player/DashMpdBuilder.ets
- [X] T008 [US1] PlayerView 会话接入：tryDashPlay 生成进程内唯一 sid（bvid+序号）→ LocalDashServer.getInstance().startSession(sid) → updateSessionHosts；持有 mDashSid 替代逐实例 mDashServer；mPlayUrl 使用带 sid 的 MPD 路径；releasePlayer 调 stopSession，common/src/main/ets/components/video/Player.ets
- [X] T009 [US1] PlayerView 会话复用与回退处理：清晰度切换/codec 重建链路复用同一会话（updateSessionMpd/updateSessionHosts 刷新，不重建监听）；fallbackFromDashOnError 转 durl 后会话保持至 releasePlayer 统一释放，common/src/main/ets/components/video/Player.ets

**Checkpoint**: US1 独立可测——串台路径（A→B）MPD 内容正确归属

---

## Phase 4: User Story 2 - 起播快 (Priority: P1) 🎯 MVP

**Goal**: 代理分段转发由"整段下载完再发"改为"收到即转发"，起播等待从整段时长降至首字节耗时（≤5s）

**Independent Test**: hilog 观察流式转发首字节日志与 prepare→playing 间隔；弱网下起播不再等整段

- [X] T010 [US2] LocalDashServer 分段流式转发：分段请求改 http.requestInStream + on('headersReceive')/on('dataReceive')/on('dataEnd') 事件流；收到上游响应头即向客户端写响应头（上游带 Content-Length/Content-Range 时直传免 chunked，缺失时 Transfer-Encoding: chunked）；每个数据块到达即经串行写队列写入客户端 socket 保序；连接关闭时销毁上游请求与队列，common/src/main/ets/player/LocalDashServer.ets
- [X] T011 [US2] LocalDashServer 分段失败重试：首个字节写入客户端前上游失败（连接失败/非 2xx）自动重试最多 2 次（重建上游请求）；已有字节写出后失败则关闭客户端连接交由 HiPlayer 自身重试；上游请求超时与既有 readTimeout/connectTimeout 语义一致，common/src/main/ets/player/LocalDashServer.ets

**Checkpoint**: US1+US2 均独立可测——起播耗时达标且不串台

---

## Phase 5: User Story 3 - 故障可恢复 (Priority: P1) 🎯 MVP

**Goal**: AvPlayer ERROR 后弹幕立即停止、出现重试入口，点击重试可完整恢复播放（≤10s）

**Independent Test**: 断开代理上游触发 ERROR → 弹幕停止 + 重试遮罩出现 → 恢复网络点击重试 → 重新起播

- [X] T012 [US3] PlayerView ERROR 分支恢复动作：updateState(ERROR) 处理中暂停弹幕（mDanmakuModel.pause()，保证 SC-004 弹幕 0 帧）并置 mErrorRetryVisible 状态，common/src/main/ets/components/video/Player.ets
- [X] T013 [US3] PlayerView 重试遮罩 UI：复用 icon_replay 遮罩样式（Column 全覆盖 + hitTestBehavior 透传模式 + theme.playerControlBg 背景），文案"播放出错，点击重试"，点击触发 retryFromError，common/src/main/ets/components/video/Player.ets
- [X] T014 [US3] PlayerView retryFromError 全链路重试：清 mDashFallbackUsed/mErrorRetryVisible → player.initPlay 重建 AvPlayer 实例（error 链路底层实例已 release，重建为唯一恢复路径）→ getPlayUrl 全链路重跑（DASH 重试、会话 MPD 刷新、playurl 新时效地址）；确认 AvPlayer.ets 重建路径可用，必要时补充兜底，common/src/main/ets/components/video/Player.ets 与 common/src/main/ets/player/AvPlayer.ets

**Checkpoint**: P1 全部完成（MVP）——串台/起播/恢复三大缺陷修复可独立回归

---

## Phase 6: User Story 4 - 充电标志 (Priority: P2)

**Goal**: 充电专属视频在动态卡片、空间投稿卡片、详情页标题三处显示"充电专属"角标（识别率 100%）

**Independent Test**: 真机浏览含充电内容的 UP 动态/空间投稿，对应卡片与详情页出现角标

- [X] T015 [P] [US4] 动态视频卡充电角标：封面左上角渲染 badge.text 角标（背景优先 badge.bg_color，缺失走 theme 语义色），buildBaseVideo 将 badge 归一化透传 video.isElecExclusive，common/src/main/ets/components/dynamic/DynamicVideoCard.ets
- [X] T016 [P] [US4] 空间投稿充电标志透传：arcToBaseVideo 中 is_charging_arc==1 → video.isElecExclusive=true，product/phone/src/main/ets/pages/UserSpace.ets
- [X] T017 [P] [US4] 通用推荐卡充电角标：封面左上角 item.isElecExclusive 角标（供空间投稿入口消费），common/src/main/ets/components/home/RecommendItem.ets
- [X] T018 [US4] 详情页标题充电角标：VideoInfoView 标题行前渲染 vInfo.isElecExclusive 角标，common/src/main/ets/components/video/VideoRelated.ets

**Checkpoint**: US4 独立可测——三处 UI 挂点全部就位

---

## Phase 7: User Story 5 - 充电播放提示 (Priority: P2)

**Goal**: 未充电用户播放充电视频时展示充电专属提示页（不黑屏不无限 loading），登录态分支文案正确

**Independent Test**: 真机打开充电视频 → 提示页出现；模拟器未登录路径 → 登录引导文案与去登录按钮

- [X] T019 [US5] PlayerView 充电判定：tryDashPlay 经 requestPlayUrlWbiDashDetail 获取业务码，62002 或消息含"充电"→ 置 mElecExclusiveVisible 且不进 durl 回退；fetchDurlPlay 失败分支同样挂判定（匿名线路亦返回 62002），common/src/main/ets/components/video/Player.ets
- [X] T020 [US5] PlayerView 充电提示页遮罩：闪电图标 + "充电专属视频"标题 + 登录态分支文案（未登录："登录并开通UP主充电后可观看"+去登录按钮走 NavHelper.goLogin()；已登录："该视频为UP主充电专属，开通充电后可观看"），遮罩覆盖播放器区域且不与重试遮罩并存，common/src/main/ets/components/video/Player.ets

**Checkpoint**: 全部用户故事完成

---

## Phase 8: Polish & Cross-Cutting Concerns

**Purpose**: 可观测性与既有行为回归保障

- [X] T021 [P] 日志补全：会话创建/释放/路由命中（sid 命中与 404）/流式转发统计（首字节耗时、总字节数）/分段重试事件/充电判定命中，全部 BLog INFO 级（BLog.d 被日志级别抑制不可用），common/src/main/ets/player/LocalDashServer.ets 与 common/src/main/ets/components/video/Player.ets
- [X] T022 回归自查代码走查：返回续播、清晰度切换、一次性 durl 回退、未登录 720P 限制、VideoDialogs 清晰度弹窗加载——确认本次改动未破坏既有行为

---

## Phase 9: Verification

<!-- verification_scope: build+ui -->

**Purpose**: 构建、部署并 UI 验证已实现的修复

- [X] T023 运行 devecocli build，修复编译错误直至构建通过（iterate fix → build until success）
- [X] T024 部署应用到模拟器（invoke devecocli run --skip-build）
- [X] T025 对部署后的应用执行 UI 验证（invoke verify_ui），覆盖用户故事核心路径

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: 无依赖，立即开始
- **Foundational (Phase 2)**: 依赖 T001；阻塞全部用户故事
- **US1 (Phase 3)**: 依赖 T006（单例代理）——T007/T008/T009 顺序执行（同文件链路）
- **US2 (Phase 4)**: 依赖 T006/T007/T008（会话路由与 PlayerView 接入稳定后再改转发内核）
- **US3 (Phase 5)**: 依赖 T008/T009（PlayerView 会话接入完成后叠加错误恢复）
- **US4 (Phase 6)**: 仅依赖 T002/T003/T004（模型字段），可与 US1~US3 并行
- **US5 (Phase 7)**: 依赖 T005（业务码透出）与 T012~T014（遮罩与 PlayerView 稳定）
- **Polish (Phase 8)**: 依赖全部用户故事完成
- **Verification (Phase 9)**: 最后执行

### User Story Dependencies

- **US1 (P1)**: T007 → T008 → T009（严格顺序，同文件链路）
- **US2 (P1)**: T010 → T011（先转发后重试，同文件）
- **US3 (P1)**: T012 → T013 → T014（先状态后 UI 后链路）
- **US4 (P2)**: T015/T016/T017 可并行（不同文件）→ T018
- **US5 (P2)**: T019 → T020（先判定后 UI）

### Parallel Opportunities

- T002/T003/T004：三个 response model 文件互不相关，可并行
- T015/T016/T017：US4 三个不同文件，可并行
- T021（日志）与 T022（走查）可并行

---

## 📊 Dependency Graph

```mermaid
graph TD
    T001 --> T002
    T001 --> T003
    T001 --> T004
    T001 --> T005
    T001 --> T006
    T006 --> T007
    T007 --> T008
    T008 --> T009
    T009 --> T010
    T010 --> T011
    T009 --> T012
    T012 --> T013
    T013 --> T014
    T002 --> T015
    T002 --> T016
    T002 --> T017
    T015 --> T018
    T005 --> T019
    T014 --> T019
    T019 --> T020
    T011 --> T021
    T020 --> T021
    T021 --> T022
    T022 --> T023
    T023 --> T024
    T024 --> T025
```

---

## ⚡ Parallel Execution Guide

| Phase | Tasks | Required Files | Execution Notes |
|-------|-------|----------------|-----------------|
| Foundational | T002, T003, T004 | Response.ts / DynamicFeedResponse.ts / SpaceArcSearchResponse.ts | 三模型文件独立，可并行 |
| US4 | T015, T016, T017 | DynamicVideoCard.ets / UserSpace.ets / RecommendItem.ets | 不同文件，可并行；T018 串行收尾 |
| Polish | T021, T022 | LocalDashServer.ets / Player.ets | 日志补全与走查可并行 |

---

## Parallel Example: User Story 4

```bash
# Launch model-independent badge tasks together:
Task: "动态视频卡充电角标 DynamicVideoCard.ets"
Task: "空间投稿充电标志透传 UserSpace.ets"
Task: "通用推荐卡充电角标 RecommendItem.ets"

# Then finish with the detail-page badge:
Task: "详情页标题充电角标 VideoRelated.ets"
```

---

## Implementation Strategy

### MVP First (P1: US1+US2+US3)

1. T001 基线构建 → 2. T002~T006 基础 → 3. US1 串台修复 → **STOP 验证 MPD 归属** → 4. US2 流式转发 → 5. US3 错误恢复 → **MVP 交付**

### Incremental Delivery

1. 基础（模型/业务码/单例代理）→ 2. US1 不串台 → 3. US2 起播快 → 4. US3 可恢复（MVP）→ 5. US4 充电标志 → 6. US5 充电提示 → 7. Polish → 8. Verification

---

## Notes

- [P] 任务=不同文件且无未完成依赖
- US4 可与 P1 故事并行推进（仅依赖模型字段）
- 串台修复的受控验证（MPD 抓取对比）在 Verification/回归阶段执行；US4/US5 真机验收依赖用户配合
- 业务码 62002 为公开已知语义，真机验收时验证；判定同时兜底"消息含充电"
- BLog 仅 INFO 及以上可见，新日志全部用 BLog.i/BLog.w/BLog.e
