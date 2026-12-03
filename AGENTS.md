# AGENTS.md

## 参考项目

实现新功能前，优先参考以下开源项目的交互与实现方式（均为第三方 B 站客户端）：

- **BiliPai** — <https://github.com/jay3-yy/BiliPai>
  Android（Kotlin + Compose）第三方 B 站客户端。重点参考：听视频（队列/播放模式/后台播放）、视频详情页合集展示、播放记忆。
- **PiliPlus** — <https://github.com/fbotp/PiliPlus/>
  Flutter 第三方 B 站客户端。重点参考：播放列表（playlist）控制器、播放模式（顺序/循环/单曲循环/不自动连播）、收藏夹播放。

参考时注意：本项目是 HarmonyOS ArkTS 实现，只借鉴交互模式与 API 用法，不移植代码。
