# OH哔哩

### 项目简介
【OH哔哩】是一款基于OpenHarmony系统ArkUI框架开发的哔哩哔哩动画第三方客户端。

当前已支持：推荐/热门/搜索（含本地搜索历史与首页快捷操作角标）、扫码与短信登录、视频播放（DASH/弹幕/评论/全屏/背景延伸式沉浸/播完端屏与相关推荐/连续折叠）、播放列表（收藏夹/合集连播、四档播放模式、收藏夹选集面板）、番剧（时间线/追番/播放）、消息中心（回复/@/点赞/系统通知）、私信会话、历史记录与任意入口续播、收藏、稍后再看与离线缓存、用户主页（粉丝/关注列表/操作行/动态分栏），并提供手机端与平板端双形态。

### 工程目录
```shell
├── README.md
├── CHANGE.md
├── AppScope
├── common                    公共库
│   └── src/main/ets
│       ├── components        视图组件
│       ├── model             数据模型
│       ├── network           网络请求
│       ├── player            播放器封装
│       └── utils             工具集
├── product
│   ├── phone                 手机端
│   └── tablet                平板端
└── spec                      设计文档
```

- `AppScope` 应用配置
- `common` 公共库（组件/模型/网络/播放器/工具）
- `product` 产品模块（phone 手机端 / tablet 平板端）
- `spec` 设计文档

### 项目演进
```shell
├── v0.1.0 实现基本视频播放功能
│   └── v0.1.x bug修复及性能优化
├── v0.2.0 实现用户登录及相关功能
│   └── v0.2.x bug修复及性能优化
├── v0.3.0 实现番剧及追番等相关功能
│   └── v0.3.x bug修复及性能优化
├── v0.4.0 实现主题皮肤系统
├── v0.5.0 DASH 串台修复/充电专属/系统音量手势
├── v0.6.0 实现播放列表与收藏夹/合集连播
├── v0.6.1 返回适配/分栏指示条跟手/三点图标居中 UX 修复
├── v0.6.2 搜索历史/首页快捷操作/端屏与连续折叠/导航与标签栏/浅色对比度等 18 项改进
├── v0.7.0 全应用背景延伸式沉浸：状态栏透明 + 顶栏/页面底色延伸，去除顶部色带
├── v0.7.1 动态页顶部/底部底色统一与卡片间距修复
├── v0.7.2 全屏音量条、评论 IP 属地与重复评论修复
├── v0.8.0 空间化适配（沉浸光感/智感握姿/悬浮底栏）+ 评论/私信图片与表情渲染
├── v0.9.0 起播自愈与缓冲反馈 + CC/AI 字幕 + 动态详情与互动 + 图标/分享统一
├── v0.10.0 图片预览 + 播控中心完善 + 弱网刷新 + 缓冲状态卡 + 自动档位 + 横屏侧面板
├── v0.11.9 评论区下拉刷新回顶校验修复（先上滑再折返下拉不再误触发）   ← 当前版本 v0.11.9
├── v0.11.8 推荐卡片三点菜单稍后再看开关 + bv2av 大 aid 截断修复
├── v0.11.7 视频页操作行「稍后再看/缓存」图标改为实心 PNG，七个图标同色同重量
├── v0.11.6 横屏全屏防误触 + 播放中卡流自恢复与联网自动重试
├── v0.11.5 音频焦点打断（来电/闹钟）解除后自动续播修复
├── v0.11.4 弹幕暂停/锁屏时间轴对齐修复
├── v0.11.3 端屏控制栏死控件修复
├── v0.11.2 收藏夹入口互动计数回填 + 断网重播收敛重试
├── v0.11.1 视频页旋转策略修复（反向竖屏/锁定冻结方向/竖屏视频门禁）
├── v0.11.0 评论与动态富文本（展开/收起 + 站内视频/空间链接 + @用户 + 动态节点）
├── v0.x.0 继续完善相关功能
└── v1.0.0 发布正式版本
```

### 版本发布
在[版本发布](https://gitee.com/ohos_port/ohbili/releases)获取应用下载链接；

### 更新日志
在[更新日志](./CHANGE.md)查看详细更新信息；

### 约束
- 开发环境
    - **DevEco Studio 26**，SDK API Version 26
- 语言版本
    - ArkTS（eTS）
- 支持版本
    - SDK API 26（compatibleSdkVersion / targetSdkVersion 见 build-profile.json5）；
    - 视频播放默认使用系统 AvPlayer（硬解）；ijkplayer 保留为可选实现，但其原生渲染层在 HarmonyOS 7.0 部分 GPU 上无法创建 EGL 窗口表面，不建议启用；

### 问题反馈
> 注意：提交issue尽量要把问题描述清楚
1. 进入应用`我的`-`反馈`，开启Debug日志；
2. 重启应用，重复异常操作流程；
3. 进入应用`我的`-`反馈`，导出Debug日志；
4. 打开项目gitee网页，提交相关issue；



### 版权声明
【OH哔哩】是一款基于OpenHarmony系统ArkUI框架开发的哔哩哔哩动画第三方客户端，资源版权归属于原作者，请不要用于商业用途，否则一切后果自负。

### 特别鸣谢
- [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect) 哔哩哔哩-API收集整理
- [ohos_ijkplayer](https://gitee.com/openharmony-sig/ohos_ijkplayer) 基于FFmpeg的视频播放器
- [PullToRefresh](https://gitee.com/openharmony-sig/PullToRefresh) 下拉刷新、上拉加载组件
- [axios](https://gitee.com/openharmony-sig/axios) 基于promise 的网络请求库
- [retrofit](https://gitee.com/openharmony-tpc/retrofit) 一款用于 OpenHarmony平台的HTTP客户端.
- [protobuf](https://gitee.com/openharmony-tpc/protobuf) proto格式解析库
- [DanmakuFlameMaster](https://gitee.com/hihopeorg/DanmakuFlameMaster) 弹幕框架库
- [xlog](https://gitee.com/ohos_port/xlog) 日志框架库
- [ImageKnife](https://gitee.com/openharmony-tpc/ImageKnife) 图像加载缓存库

### 捐助
捐赠并不是必须的，不捐赠并不影响该App的正常使用。作为非盈利的开源项目，一杯咖啡就是对我们最好的支持。

<p>
<img src="https://foruda.gitee.com/images/1690168402888028053/a57f74b0_4854455.jpeg" width="25%" >
<img src="https://foruda.gitee.com/images/1690168446655616407/1e620b2d_4854455.jpeg" width="25%" style="margin-left: 30px;">
</p>
