# 播放器与界面体验优化设计书（9 项）

- 日期：2026-11-29
- 状态：待审阅
- 范围：OhBili phone 模块（common 组件/网络层为主），tablet 模块不改动
- 参考项目：PiliPlus、BiliPai（见 `docs/参考项目分析-PiliPlus与BiliPai弹幕及完整功能对比.md`）

## 一、背景与目标

模拟器全量回归通过后，用户提出 9 项 UI/功能改进，覆盖播放控制、历史记录、用户主页、视频详情、首页推荐、分栏动画与弹幕设置。经头脑风暴确认两项关键决策：

1. **历史记录走云端同步**：登录时上报 B 站进度接口，与官方 App 历史互通；未登录退化为本地记录续播。
2. **私信做完整会话页**：新建聊天页（气泡、发送、历史消息），从用户主页私信按钮进入；MVP 不做 websocket 与图片消息。

## 二、现状摘要（代码侦察结论）

| # | 需求 | 现状 |
|---|------|------|
| ① | 全屏按钮移到进度行 | 全屏按钮在控制行右端（`Player.ets` 控制行 ≈L1827），进度行只有时间文本＋Slider |
| ② | 锁定图标状态对调 | 未锁定显示 `ic_player_lock`（Player.ets:719），锁定显示 `ic_player_unlock`（Player.ets:740），语义相反 |
| ③ | 云端历史＋任意入口续播 | 全项目零进度上报；云端历史页已有（ApiManager.ets:855 游标分页）；Video.ets 仅历史页跳入传续播秒数 |
| ④ | 用户主页增强 | UserSpace 仅资料头＋投稿网格；无粉丝/关注/动态页；全 App 无私信功能；关注接口已有（`modifyUserRelation`，ApiManager.ets:1316，x/relation/modify act 1/2）；投稿列表已有下拉刷新（UserSpace.ets:111-153）与手动重试按钮（UserSpace.ets:89-99） |
| ⑤ | 标题/简介/标签 | 标题仅 1 行（箭头展开也只到 3 行），标题本身不可点；简介+bvid 藏在箭头展开区；标签完全没有（VideoRelated.ets） |
| ⑥ | 推荐不感兴趣按钮 | 现为长按卡片弹菜单，仅本地移除（Recommend.ets `hideFromRecommend`/`hideUpFromRecommend`），未调 B 站接口 |
| ⑦ | 分栏蓝线动画 | Home.ets:48 `TabBuilder`、Video.ets:265 同款；每个 Tab 各自 border，切换瞬时跳变 |
| ⑧ | 控制栏 3s 自动隐藏＋细进度条 | 控制栏仅点击切换显隐（Player.ets:2009），无自动隐藏；**底部 2vp 只读细进度条已存在**（Player.ets:620-630，`!mIsShowCtl` 时渲染 Progress） |
| ⑨ | 弹幕设置三项改造 | 现为字号倍率（'1.2X'）＋不透明度滑条（Player.ets:1355/1364/2142+）；渲染基于 `@ohos/danmakuflamemaster` |

## 三、实现方案

所有新接口按现有分层扩展：`ApiManager`（业务封装）→ `TaskManager`（签名/cookie/HTTP）→ `Response` model。

### ① 全屏按钮移到进度行（Player.ets）

**方案对比**
- A（选定）：控制行删除全屏按钮，进度行最右加入，复用同一资源与点击逻辑。纯布局迁移。
- B：两处都显示。否决——冗余，官方 App 也仅一处。

**验收**：竖屏控制 UI 中全屏按钮位于进度条同一行最右侧；点击进入全屏行为不变；控制行不再有全屏按钮。

### ② 锁定按钮图标对调（Player.ets:719/740）

交换两处资源引用：未锁定显示开锁图标（`ic_player_unlock`），锁定显示闭合锁图标（`ic_player_lock`）。

**验收**：未锁定时按钮为开锁样式，点击锁定后变为闭合锁样式。

### ③ 云端历史同步＋任意入口续播

**方案对比**
- A（选定）：云端上报＋云端续播，未登录本地兜底。与官方 App 互通，是第三方客户端的通用做法（PiliPlus/BiliPai 同）。
- B：纯本地记录。否决——不与官方互通，用户已明确要云端。
- C：websocket 实时上报。否决——过度设计，心跳足够。

**⚠️ 端点风险（首位待验证项）**：OhBili 登录链路为纯 web cookie（LoginHelper.ets:26-35，仅 SESSDATA/bili_jct/DedeUserID，**无 access_key**），且已有同族端点对 web 会话封闭的先例（`x/v2/history` 历史 cursor 返回 -108，见 ApiManager.ets:878-879 的处理）。上报端点按以下顺序探测，任一可用即锁定：
1. `POST /x/v2/history/report`（body：aid、cid、progress（秒）、realtime、csrf）；
2. `POST /x/click-interface/web/heartbeat`（web 官方播放器的历史写入通道，同参数族）；
3. 全部不可用（-108/-352/-412）→ 本期整体降级为本地记录续播，上报链路保留代码与 TODO。

**上报**
- 节流：播放中每 15s 心跳一次；暂停、页面退出、切清晰度、切分 P 时立即上报一次。
- 抑制：进度 <5s 不报（避免误进即污染历史）；距结尾 <30s 视为看完，上报 progress=完整时长。

**续播**
- 视频详情加载时调 `GET /x/player/wbi/v2`（wbi 签名，需登录），读 `last_play_time`/`last_play_cid`；>5s 且未看完则起播后自动 seek＋toast「已从上次位置继续播放」。
- 未登录：本地 Preferences 记录 `bvid → {cid, progress}`，进入时同规则续播（写入时机与云端心跳一致）。
- 历史页跳入仍走现有通道（Video.ets 传入秒数优先于云端值）。

**验收**：登录态播放视频 >15s 后退出，官方 App 历史列表出现该记录且进度一致；从首页推荐进入同一视频自动从上次位置续播；未登录时本机续播生效。

### ④ 用户主页增强（UserSpace.ets）

**粉丝/关注列表**
- 新页 `FollowList.ets`（phone）：`GET /x/relation/followers?vmid=&pn=&ps=` 与 `GET /x/relation/followings?...`，pn 分页，上拉加载。
- 条目：头像＋昵称＋签名＋关注按钮；点击条目进对应用户 UserSpace；经 `NavHelper` 新增路由 `goFollowList(mid, type)`。

**关注/私信/拉黑按钮**
- 资料头下新增操作行。关注/已关注：复用 `modifyUserRelation`（act 1/2）与 VideoRelated.ets `onFollowClick` 同款交互（未登录引导登录、22002 容错）。
- 拉黑/取消拉黑：同接口 act=6/7（re_src=11），二次确认 AlertDialog，成功 toast。
- 私信：`NavHelper.goChat(mid, name)` 进入新会话页（见下）。

**私信会话页 `Chat.ets`（新）**
- 拉历史：`GET /x/web-im/v1/wbi/v2/messages`（wbi 签名；talker_id=对方 mid，session_type=1，size 分页），下拉加载更早。
- 发送：`POST /x/web-im/v1/wbi/v2/msg/send`（sender_uid=本机 mid，receiver_id，receiver_type=1，msg_type=1，msg[content]，csrf），发送后刷新列表。
- MVP：文本消息；进入拉最近一页；10s 轮询增量；下拉刷新；气泡布局（己方右、对方左）。不做 websocket/图片/表情/未读数。

**投稿加载失败自动重试**
- 移除手动重试按钮（UserSpace.ets:89-99）；失败后自动重试最多 3 次（间隔 0.5s/1s/2s 递增），期间显示 `LoadingProgress`；3 次仍失败显示空态（图标＋「加载失败，下拉重试」）。
- 下拉刷新已是现状（UserSpace.ets:111-153），不重复开发，仅保证失败空态下刷新可用。

**动态分栏**
- UserSpace 顶部加「投稿 | 动态」分栏，使用第⑦项动画组件。
- 动态：新接口 `GET /x/polymer/web-dynamic/v1/feed/space?host_mid=&offset=`（wbi），响应与现有 `requestDynamicFeed`（ApiManager.ets:636）同构，复用 `DynamicItemView` 渲染，offset 游标分页。

**验收**：粉丝/关注列表可浏览、可进他人主页；关注/取关/拉黑/取消拉黑生效（官方 App 侧状态一致）；私信可发送且对方回复可见；投稿接口失败时自动重试并支持下拉刷新；动态分栏可浏览目标用户动态。

### ⑤ 视频标题/简介/标签（VideoRelated.ets VideoInfoView）

**方案对比**
- A（选定）：标题行整体可点、展开后不限制行数；简介移出箭头区直接显示；标签新接口平铺。
- B：维持箭头展开并扩充内容。否决——用户明确要求直接显示与可点展开。

**细节**
- 标题：整个标题行可点击切换展开；折叠态 1 行截断，展开态不限行数显示完整标题；保留箭头指示。
- 简介：不再依赖 isShowMore；长简介 maxLines(4) 截断＋「展开/收起」文字按钮。
- 标签：新接口 `GET /x/tag/archive/tags?bvid=`，胶囊样式 Flex wrap 平铺于简介下方；点击标签进搜索页（复用现有搜索路由）。
- bvid 展示保留在展开区。

**验收**：标题点击展开完整多行标题；简介与标签默认可见；长简介可展开/收起；标签点击进入搜索。

### ⑥ 首页推荐「不感兴趣」按钮（RecommendItemView / Recommend.ets）

**方案对比**
- A（选定）：卡片右上角常驻「⋮」小按钮，点击弹菜单（视频不感兴趣 / UP 主不感兴趣）；登录时调云端 dislike 接口，无论是否登录都立即本地移除。
- B：仅保留长按。否决——可发现性差，用户明确要按钮。

**细节**
- 云端接口：网页版 dislike 端点（`/x/web-feed/dislike`，wbi 签名，reason_id 1=视频不感兴趣、2=UP 主不感兴趣）优先；app 端备选（需 access_key，若登录链路无则跳过）。实现阶段实测可用性；均不可用则本期仅本地移除并在代码留 TODO。
- 本地移除复用 `hideFromRecommend`/`hideUpFromRecommend`；长按入口保留；操作后 toast 提示。

**验收**：卡片角部按钮弹出两项菜单；选择后卡片从列表移除并 toast；长按行为不回退。

### ⑦ 分栏蓝线滑动动画（新公共组件 SlideTabBar）

**方案对比**
- A（选定）：新公共组件 `SlideTabBar.ets`（common/components/base）：**独立标题行**（Row＋绝对定位下划线，选中变化时 `animateTo` 平移，250ms friction 曲线）＋ 内容区沿用 `Tabs` 且 `barHeight` 隐藏原生栏；标题行与 Tabs 的 index 双向联动，滑动切页时指示器同步动画。
- B：塞进 Tabs 的 tabBar @Builder 属性。否决——tabBar 按栏切渲染，下划线无法跨栏平移。
- C：给每个 Tab 的 border 加 transition。否决——border 无法平移，只能淡入淡出。
- D：引入第三方 tabs 库。否决——额外依赖，样式定制受限。

**接入点**：Home.ets（推荐/热门/追番）、Video.ets（简介/评论）、UserSpace 新分栏（投稿/动态）。组件须在 `common/Index.ets` 导出后由页面经 `@ohos/common` 引用（现有组件导出先例：Index.ets:79-105）。底部导航（Index.ets 图标 tab）无蓝线，不改。

**验收**：三个接入点切换分栏时蓝线平滑滑动到新标题下方；点击与左右滑动内容均触发动画。

### ⑧ 控制栏 3s 自动隐藏（Player.ets）

**现状**：底部 2vp 只读细进度条**已存在**（Player.ets:620-630，`!mIsShowCtl` 时渲染 Progress，进度与控制栏 Slider 同源 progressValue），但高度 2vp 偏粗、颜色为硬编码 `Color.Red`（Player.ets:625），与控制栏 Slider 选中色 `#fb7299`（Player.ets:1938）不一致；本项＝新增自动隐藏定时器＋细进度条改 1vp 高、颜色修正。

**方案对比**
- A（选定）：新增 `mCtlAutoHideTimer`（3s，与页面隐藏判定用的 `mHideCheckTimer` 独立命名），任何交互重置；超时置 `mIsShowCtl=false`，既有细进度条自动出现。同时细进度条高度 2vp→1vp，颜色改为 `#fb7299`，与控制栏 Slider `selectedColor` 使用同一颜色定义（抽公共颜色资源，避免两处硬编码漂移）。
- B：新做一套隐藏态进度条。否决——与既有实现重复。

**细节**
- `mIsShowCtl` 为 BiliPlayer `@State`（Player.ets:95）＋ PlayerControlView `@Link`（Player.ets:1733），交互重置点分布在两个组件（控制按钮/Slider 在子组件，手势在父组件 Player.ets:2002-2031）：经 `@Watch` 或回调向 BiliPlayer 收敛一个 `resetCtlHideTimer()` 入口统一重置。
- 不自动隐藏的场景：暂停态、菜单弹层打开、锁定态、弹幕输入条聚焦。
- 显示控制栏时细进度条按现有条件渲染自动隐藏（`!mIsShowCtl`），无双进度问题。

**验收**：播放中 3s 无操作控制栏自动隐藏，底部 1vp 进度条出现、颜色为 `#fb7299`（与控制栏进度条一致）且进度同步；点击屏幕控制栏回归；上述排除场景不隐藏。

### ⑨ 弹幕设置三项改造（Player.ets 弹幕设置弹层 ≈L2270+）

**方案对比**
- A（选定）：设置弹层改为三段控件——绝对字号滑条、渲染方式二段选择（描边|投影）、显示区域三段选择（1/4屏|1/2屏|3/4屏）；不透明度保留。
- B：维持倍率字号。否决——用户明确要绝对字号。

**细节**
- 字号：滑条范围 15–40vp，显示具体数值。现有 `danmuFontSize` 为 PersistProp 字符串（'1.0X'，Splash.ets:80），设置页为离散数组控件（Setting.ets:25/32/94）：迁移时旧倍率值按基准字号换算为绝对值（旧 '1.0X'→25vp），设置页与播放器菜单同步改为滑条。
- 渲染方式：描边＝现有描边渲染；投影＝`setDanmakuStyle(DANMAKU_STYLE_SHADOW, radius)`——库原生支持阴影（`OhosDisplayer.ets:521-525` CONFIG_HAS_SHADOW=true、setShadowRadius；textShadowColor 已由解析链填充：ProtoSource.ets:31、DanmakuParser.ets:48），无需降级。
- 显示区域：DanmakuView 布局高度按播放器高度等比收缩（1/4、1/2、3/4；DanmakuView 为独立 Flex 层，Player.ets:632-636，不影响其他层），滚动/顶部/底部弹幕均限制在区域内；默认 1/2 屏。收缩后库内弹幕测量定位需运行时回归。
- 持久化沿用现有共享键机制（AppStorage PersistProp＋Preferences，与设置页/播放器菜单共享）。

**验收**：字号滑条显示并生效为绝对字号；描边/投影切换后弹幕描边效果随之变化；区域切换后弹幕仅出现在对应比例区域内；杀进程重启设置保留。

## 四、工程落点（新页面与公共件接入步骤）

1. **页面注册**：新页面 `FollowList.ets`、`Chat.ets` 落 `product/phone/src/main/ets/pages/`，并加入 `product/phone/src/main/resources/base/profile/main_pages.json`（现有 20 页清单）。
2. **路由与设备门禁**：项目用 `router.pushUrl`（无 router_map.json/Navigation 路由表）；`NavHelper` 新增 `goFollowList(mid, type)`、`goChat(mid, name)`，须复制现有设备门禁（`deviceInfo.deviceType !== 'phone'` 时静默无操作，NavHelper.ets:28-31 模式；tablet 的 main_pages.json 不含这些页面）。
3. **公共组件导出**：`SlideTabBar` 在 `common/Index.ets` 导出，页面经 `@ohos/common` 引用。
4. **网络层**：TaskManager 实为 `common/src/main/ets/network/TaskManager.ts`（.ts）；新接口按 Api.ts @GET/@POST（POST+csrf 先例 Api.ts:913）→ TaskManager `taskPool.Task`＋"use concurrent"（TaskManager.ts:61）→ Response model 分层扩展；wbi 签名复用 `WbiSigner.signParams`（WbiSigner.ets:80），cookie 构建 `LoginHelper` 现有双函数。
5. **新字符串/资源**：新增文案走 `resources/base/element/string.json`（如需 dark/zh_CN 同步补充）。

## 五、非目标

- 私信 websocket、图片/表情消息、私信会话列表入口（仅从用户主页进入）
- 平板（tablet）模块适配——新页面仅落 phone，tablet 维持现有静默门禁行为
- 底部导航样式改造、直播间相关功能
- 历史记录页 UI 改版（仅新增上报与续播链路）

## 六、风险与待验证项（按优先级）

1. **③ history/report 端点对 web cookie 会话的可用性**（首位）：详见第③节端点探测顺序与降级预案；验收标准依赖此接口，须在实现初期真机实测锁定端点。
2. **web-im messages/send 的 wbi 签名与设备指纹**：可能需要 buvid3 等指纹 cookie；实现时对照 PiliPlus 请求参数逐项核对。
3. **/x/web-feed/dislike 可用性**：实测后决定接云端还是仅本地移除。
4. **/x/player/wbi/v2 游客行为**：未登录无 last_play_time，走本地兜底，不报错。
5. **弹幕区域等比收缩**后库内弹幕测量定位需运行时回归（阴影能力已确认原生支持，无降级风险）。
6. **上报频率与风控**：15s 心跳为保守值，若遇风控（-412 等）在设置中提供关闭上报开关。

## 七、验收与回归

- `devecocli check arkts` ＋ `devecocli build --modules phone tablet` 通过。
- 模拟器（Mate 90 Pro）按上述各 item 验收标准手工回归，全部通过、零崩溃后交付用户真机（nova 14 Ultra）自测。
