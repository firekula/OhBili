# Implementation Plan: playback-fix

**Input**: Feature specification from `spec/playback-fix/spec.md`

## Summary

修复三个播放缺陷并补齐充电专属视频支持：(1) 切换视频串台——根因为 OpenHarmony TCPSocketServer 允许同进程双实例绑定同一端口，旧页隐藏未销毁的本地代理截胡新页 MPD 请求；采用**单例代理 + 会话路由**（进程唯一 LocalDashServer，MPD 路径携带会话 ID 按会话隔离响应）。(2) 起播慢/故障永久卡死——代理全量缓冲导致起播=整段下载，且 AvPlayer error 后实例死亡、弹幕不暂停、无重试 UI；采用 **CDN→客户端流式转发** + **错误恢复链路**（暂停弹幕、重试遮罩、全链路重跑）。(3) 充电视频无法加载且无任何标志——代码库完全缺失该特性；补齐**卡片角标 + 详情页标题角标 + 播放时 62002 业务码识别 + 充电专属提示页**。

## Technical Context

**Language/Version**: ArkTS (API 12+, HarmonyOS 5.x), TypeScript (model 层)
**Primary Dependencies**: @ohos.net.socket (TCPSocketServer), @ohos.net.http (requestInStream 流式取流), @ohos.multimedia.media (AVPlayer), 既有项目自有框架（ApiManager/TaskManager/WbiSigner/NavHelper/theme）
**State Management**: 保留项目既有 State Management V1（@State/@Link/@Provide/@Consume），增量改造不迁移 V2
**Storage**: 无新增持久化（会话为运行时内存态；判定字段为接口响应透传）
**Testing**: 无自动化测试框架；验证采用 devecocli build + 模拟器受控复现（hdc hilog/MPD 抓取对比）+ 真机 smoke（用户执行）
**Target Platform**: HarmonyOS 手机（模拟器 x64 + 真机 arm）
**Project Type**: 多模块 HarmonyOS 应用（common HAR + product/phone HAP）
**Performance Goals**: 起播耗时 ≤5s（SC-002，流式转发首字节即转发）；错误恢复 ≤10s（SC-003）
**Constraints**: 串台率 0（SC-001）；弹幕 ERROR 后 0 帧渲染（SC-004）；充电标志识别率 100%（SC-005）；未充电用户提示页展示 100%（SC-006）；不破坏返回续播、一次性 durl 回退、清晰度切换既有能力
**Scale/Scope**: 增量修复，触及 11 个既有文件 + 重构 1 个核心类，无新建页面

## Project Structure

### Documentation (this feature)

```text
spec/playback-fix/
├── spec.md              # 需求规格（已评审确认）
└── plan.md              # 本文件（/spec-plan 产物）
```

### Source Code (repository root)

```text
common/src/main/ets/
├── player/
│   ├── LocalDashServer.ets        # [重构] 单例化 + 会话路由 + 流式转发 + 分段重试
│   ├── DashMpdBuilder.ets         # [修改] MPD 路径携带 sid 查询参数
│   └── AvPlayer.ets               # [微调] 重试链路实例状态注释/兜底（error 后实例重建走既有 initPlay）
├── components/
│   ├── video/
│   │   ├── Player.ets             # [修改] 会话接入/ERROR 恢复/弹幕暂停/重试遮罩/充电提示页
│   │   ├── VideoRelated.ets       # [修改] VideoInfoView 标题行充电角标
│   │   └── VideoDialogs.ets       # [不动] loadQualities 沿用旧签名方法
│   ├── dynamic/
│   │   └── DynamicVideoCard.ets   # [修改] 动态卡角标 + isElecExclusive 透传
│   └── home/
│       └── RecommendItem.ets      # [修改] 通用卡角标（空间投稿入口）
├── network/
│   └── ApiManager.ets             # [修改] 新增 requestPlayUrlWbiDashDetail 透出业务码
└── model/response/
    ├── Response.ts                # [修改] BaseVideo 增加 isElecExclusive
    ├── DynamicFeedResponse.ts     # [修改] MajorArchive 增加 badge
    └── SpaceArcSearchResponse.ts  # [修改] SpaceArcItem 增加 is_charging_arc

product/phone/src/main/ets/pages/
├── Video.ets                      # [不动] vInfo 经 router params 透传 BaseVideo（含新字段）
└── UserSpace.ets                  # [修改] arcToBaseVideo 透传 is_charging_arc → isElecExclusive
```

**Structure Decision**: 遵循项目既有架构（common HAR + product/phone HAP 分层，组件/网络/模型目录约定），不引入新目录与新文件；充电判定字段沿既有 response model → BaseVideo → 卡片/详情页 的数据流，代理会话收敛于既有 LocalDashServer 类内（不加管理器文件，static getInstance 即单例入口）。

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| LocalDashServer 承担单例+会话+流式三职责 | 会话路由与 TCP 转发强耦合（同一 server 实例内按 sid 分发），拆独立管理器需跨文件共享 socket 生命周期，反而引入两处状态同步 | 独立 DashProxyManager 被否决：单文件内聚更利于保证"进程唯一监听"这一不变量 |
| BaseVideo 增加展示性字段 isElecExclusive | 卡片角标、详情页角标、播放提示三处消费同一判定，需单一载体贯穿 router params | 各处独立判定（badge.text / is_charging_arc / 62002 各自为政）被否决：数据源不同（动态/空间/playurl），无统一字段则 UI 重复实现且透传断裂 |

## Research & Decisions

- **D1 串台修复选型——单例代理 + 会话路由**：进程唯一 `LocalDashServer`（static getInstance），彻底消除端口竞争。被否决方案：(a) 全局端口登记表——OpenHarmony 双重绑定不报 EADDRINUSE，只能靠共享状态规避竞争，脆弱；(b) onPageHide 停代理——破坏返回续播场景。
- **D2 会话路由规则**：MPD 请求路径携带会话标识（`/dash.mpd?sid={sid}`），server 按 sid 路由到对应会话的 MPD 内容，未知 sid 返回 404；分段请求（`/seg?url=`）不携带 sid——MPD 内嵌的分段 URL 天然按会话内容隔离，白名单校验取**全部活跃会话的目标主机并集**（分段指向 CDN，无会话归属歧义）。
- **D3 会话生命周期**：会话由 PlayerView 创建/释放（tryDashPlay 创建并注册 sid，releasePlayer 释放）；server 实例按活跃会话计数，归零后关闭监听（下次会话按需重启），避免长驻 socket 泄漏。
- **D4 流式转发**：分段请求改用 `http.requestInStream` + `on('headersReceive')`/`on('dataReceive')`/`on('dataEnd')` 事件流：收到响应头即向客户端写响应头（CDN 带 Content-Length 时直传免 chunked），每个数据块到达即写客户端 socket（串行写队列保序），首字节即转发——起播不再等待整段下载完成。被否决：维持 ARRAY_BUFFER 全量缓冲（起播=整段下载，SC-002 无法达成）。
- **D5 分段失败重试**：首个字节写入客户端前上游失败，自动重试最多 2 次（重建上游请求）；已有字节写出后失败则关闭客户端连接（让 HiPlayer 自身重试机制接手），避免半段内容拼接错乱。
- **D6 错误恢复链路**：AvPlayer ERROR 事件 → 立即暂停弹幕（mDanmakuModel.pause()，SC-004）→ 展示重试遮罩（复用 icon_replay 遮罩样式，文案"播放出错，点击重试"）→ 点击重试：重置回退标记后走 `getPlayUrl` 全链路重跑（DASH 重新尝试、代理会话 MPD 刷新、playurl 重新签名获取新时效地址）+ `initPlay` 重建 AvPlayer 实例（error 链路中底层实例已 release，重建是唯一恢复路径；现有 initPlay 创建新实例的语义直接复用，无需新增 reset API）。
- **D7 充电判定三源合一**：(a) 动态流 `major.archive.badge.text`（"充电专属"）；(b) 空间投稿 `vlist.is_charging_arc`；(c) 播放链路 playurl 业务码 62002 或 message 含"充电"。前两者进 BaseVideo.isElecExclusive 驱动卡片/详情页角标（进入前识别，SC-005）；后者驱动播放提示页（播放时识别，SC-006）。已充电用户 playurl 正常返回，正常播放——判定只在失败分支生效，不影响已充电用户体验。
- **D8 充电提示页形态**：播放器区域内遮罩（非整页跳转）：闪电图标 + "充电专属视频"标题 + 按登录态区分文案（未登录："登录并开通UP主充电后可观看" + 去登录按钮走 NavHelper.goLogin()；已登录："该视频为UP主充电专属，开通充电后可观看"）。不进入 durl 回退链（回退必然同样失败，徒增等待）。
- **D9 业务码透出方式**：新增 `requestPlayUrlWbiDashDetail` 返回结构化结果（成功/业务码/消息/数据），旧 `requestPlayUrlWbiDash` 保留原签名内部委托新方法——VideoDialogs 等既有调用零改动。
- **D10 范围外**：IjkPlayer 线路不动；一次性 durl 回退策略保留（回退后若再 error 由 D6 重试遮罩兜底）；主题/资源不新增文件（复用 icon_replay 与 theme 语义色）。

## Data Model

```text
BaseVideo (Response.ts, 修改)
  + isElecExclusive?: boolean        # 充电专属标志（动态 badge / 空间 is_charging_arc 归一化结果）

MajorArchive (DynamicFeedResponse.ts, 修改)
  + badge?: ArchiveBadge             # 动态卡角标原始数据
ArchiveBadge (DynamicFeedResponse.ts, 新增 interface)
  text?: string                      # 角标文案（"充电专属"）
  bg_color?: string                  # 角标背景色（可空，缺省走 theme）

SpaceArcItem (SpaceArcSearchResponse.ts, 修改)
  + is_charging_arc?: number         # 空间投稿充电专属标志（1=是）

DashProxySession (LocalDashServer.ets 内部 interface, 新增)
  sid: string                        # 会话标识（PlayerView 生成，进程内唯一）
  mpdContent: string                 # 该会话的 MPD 文档内容
  allowedHosts: string[]             # 该会话允许转发的目标主机（playurl 响应域名）

PlayUrlRequestResult (ApiManager.ets, 新增 interface)
  success: boolean                   # 请求成功且业务码为 0
  bizCode: number                    # B 站业务码（失败时为响应体 code，网络异常为 -1）
  bizMessage: string                 # 业务消息（失败原因文案，充电判定依据之一）
  data: PlayUrlResponse | null       # 成功时的响应数据
```

## Contracts & Interfaces

```text
LocalDashServer (重构后)
  static getInstance(): LocalDashServer              # 进程唯一实例
  startSession(sid: string): number                  # 注册会话并确保监听（按需启动），返回实际端口
  updateSessionMpd(sid: string, mpd: string): void   # 更新会话 MPD 内容（清晰度切换重建时复用会话）
  updateSessionHosts(sid: string, urls: string[]): void  # 更新会话白名单主机
  stopSession(sid: string): void                    # 释放会话；活跃会话归零时关闭监听
  # 既有 start() 全量缓冲语义废弃；MPD 请求按 sid 路由，分段请求流式转发 + 首字节前重试

DashMpdBuilder (修改)
  build(dash, options)                                # options.mpdPath 由调用方传入携带 sid 的路径
                                                     # （"/dash.mpd?sid={sid}"），分段 BaseURL 逻辑不变

ApiManager (修改)
  requestPlayUrlWbiDashDetail(bvid, cid, qn): Promise<PlayUrlRequestResult>
                                                     # 透出业务码与消息；旧 requestPlayUrlWbiDash 委托此方法保持兼容
  requestPlayUrl(bvid, cid, qn?)                     # 签名不变（durl 回退线路维持现状）

PlayerView (Player.ets, 修改)
  mDashSid: string                                   # 当前代理会话标识（替代逐实例 mDashServer 持有）
  @State mErrorRetryVisible: boolean                 # 错误重试遮罩显隐
  @State mElecExclusiveVisible: boolean              # 充电专属提示遮罩显隐
  retryFromError(): void                             # 重试入口：清回退标记 → initPlay 重建实例 → getPlayUrl 全链路
  # ERROR 分支：暂停弹幕 + 置 mErrorRetryVisible；充电判定命中：置 mElecExclusiveVisible 且不进 durl 回退

UI 挂点
  DynamicVideoCard   # 封面左上角充电角标（badge.text）；buildBaseVideo 透传 isElecExclusive
  RecommendItemView  # 封面左上角充电角标（item.isElecExclusive，空间投稿入口）
  VideoInfoView      # 详情页标题行前充电角标（vInfo.isElecExclusive）
  UserSpace.arcToBaseVideo  # is_charging_arc==1 → video.isElecExclusive=true
  PlayerView 充电遮罩  # 登录态分支文案 + 去登录按钮（NavHelper.goLogin）
```
