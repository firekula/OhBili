# 播放器增强实现计划：弹幕比例缩放 / 物理音量键音量条 / 播放结束端屏

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 弹幕字号按视频渲染尺寸等比缩放；物理音量键触发仿系统音量条；播放结束后显示“重播（左）+ 相关推荐横向卡片（横屏 1 行 / 竖屏 2 行）”。

**Architecture:** 全部改动集中在 `common` 的播放器层：`Player.ets` 内新增弹幕缩放系数与音量条自动显示；新增 `PlayerEndPanel.ets` 组件承载端屏卡片布局，`PlayerView` 负责数据装配与导航。Phone/Tablet 共用，无需改页面。

**Tech Stack:** ArkTS / ArkUI（API 12+）、`@ohos/danmakuflamemaster`、`@kit.AudioKit`（AVVolumePanel + AudioVolumeManager）、现有 `ApiManager` / `DataSourceManager`。

**Spec:** `docs/superpowers/specs/2026-12-23-player-endscreen-danmaku-volume-design.md`

## Global Constraints

- ArkTS 严格模式：禁 `any`/`as`/动态属性/未类型化对象字面量；`catch` 不带类型注解。
- `PlayerView` 同时服务 phone / tablet，改动对两端一致生效。
- 现有播放、切集、播放列表会话、全屏、亮度/音量手势行为不变。
- 不新增依赖，不修改 HAR；`playerControlBg='#66000000'` 保持不变，端屏遮罩单独用 `'#CC000000'`。
- 构建命令必须带模块：`devecocli build --modules phone tablet`；静态检查用 `devecocli check arkts <files>`。
- 不自动提交；用户确认后再提交。

## Review Focus

- 弹幕系数在窗口尺寸未初始化（`mWinW/mWinH=0`）或 `aspRatio<=0` 时必须回退 1，不能出现 0/NaN 字号或除零。
- 端屏数据源为空或只含占位项（`VideoInfoView`/`VideoTopBar`）时，面板只显示重播，不渲染空列表。
- 物理音量键在控制栏隐藏、全屏、锁定态下都应显示音量条（音量条挂在常驻控制视图上）。
- 横向 `List` + `lanes(2)` 的卡片垂直居中与高度溢出；播放器高度不足时应降为 1 行。
- 点击推荐卡片使用与相关列表相同的 `router.pushUrl('pages/Video')` 叠栈路径，返回行为不变。

---

### Task 1: 弹幕按视频渲染尺寸等比缩放

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`（PlayerView 结构：字段 l.209 `displayHeight`、l.206 `mIsFullScreen`、l.1874-1993 字号相关、l.2065-2072 `aspRatio` 回调、l.702-732 `onWindowSizeChange`）

**Interfaces:**
- Produces:
  - `private danmakuSizeFactor(): number`
  - `private danmakuRuntimeScale(): number`（= 设置字号/解析基准 × factor）
  - `private scheduleDanmakuScaleRefresh(): void`（80ms 合并调度）
  - `private applyDanmakuScaleNow(): void`
  - `@Prop @Watch('onDisplayHeightChanged') displayHeight: number`
  - `@StorageLink('playerFullScreen') @Watch('onFullscreenChanged') mIsFullScreen: boolean`

- [x] **Step 1: 增加缩放系数计算**

```ts
/** 当前视频渲染高度（vp）：非全屏取 displayHeight（钳制到页宽/比例），全屏取窗口 */
private currentVideoHeight(): number {
  if (this.aspRatio <= 0 || this.mWinW <= 0 || this.mWinH <= 0) {
    return 0;
  }
  if (this.mIsFullScreen) {
    return Math.min(this.mWinH, this.mWinW / this.aspRatio);
  }
  let natural: number = this.mWinW / this.aspRatio;
  if (this.displayHeight > 0) {
    return Math.min(this.displayHeight, natural);
  }
  return Math.min(natural, this.mWinH);
}

/** 同视频全屏时的渲染高度基准（方向跟随视频：横屏视频进横窗，竖屏视频进竖窗） */
private fullscreenVideoHeight(): number {
  if (this.aspRatio <= 0 || this.mWinW <= 0 || this.mWinH <= 0) {
    return 0;
  }
  let portraitVideo: boolean = this.aspRatio < 1;
  let fsW: number = portraitVideo ? Math.min(this.mWinW, this.mWinH) : Math.max(this.mWinW, this.mWinH);
  let fsH: number = portraitVideo ? Math.max(this.mWinW, this.mWinH) : Math.min(this.mWinW, this.mWinH);
  return Math.min(fsH, fsW / this.aspRatio);
}

/** 弹幕缩放系数：当前/全屏视频高度比，只缩小不放大，下限 0.15 */
private danmakuSizeFactor(): number {
  let cur: number = this.currentVideoHeight();
  let fs: number = this.fullscreenVideoHeight();
  if (cur <= 0 || fs <= 0) {
    return 1;
  }
  let factor: number = cur / fs;
  if (factor > 1) {
    factor = 1;
  }
  if (factor < 0.15) {
    factor = 0.15;
  }
  return factor;
}
```

- [x] **Step 2: 运行期缩放接入现有字号链路**

新增 `danmakuRuntimeScale()`，并替换现有两处缩放计算：

```ts
/** 运行期缩放 = 用户设置字号/解析基准 × 播放器尺寸系数 */
private danmakuRuntimeScale(): number {
  return this.danmakuFontPxNum() / this.danmakuParsedFontPxBase() * this.danmakuSizeFactor();
}
```

- `syncDanmakuStuffer()` 中 `this.mDanmakuStuffer.textScale = this.danmakuRuntimeScale();`
- `onDanmakuSettingsChanged()` 中 `this.mDanmakuContext.setScaleTextSize(this.danmakuRuntimeScale());`

- [x] **Step 3: 触发与节流**

```ts
@Prop @Watch('onDisplayHeightChanged') displayHeight: number = 0;
@StorageLink('playerFullScreen') @Watch('onFullscreenChanged') mIsFullScreen: boolean = false;

/** displayHeight 变化（折叠/展开）时合并调度 */
onDisplayHeightChanged(): void {
  this.scheduleDanmakuScaleRefresh();
}

/** 全屏切换时合并调度 */
onFullscreenChanged(): void {
  this.scheduleDanmakuScaleRefresh();
}

private scheduleDanmakuScaleRefresh(): void {
  if (this.mDanmakuScaleTimer >= 0) {
    return;
  }
  this.mDanmakuScaleTimer = setTimeout(() => {
    this.mDanmakuScaleTimer = -1;
    this.applyDanmakuScaleNow();
  }, 80);
}

private applyDanmakuScaleNow(): void {
  if (this.mDanmakuContext == null) {
    return;
  }
  let scale: number = this.danmakuRuntimeScale();
  this.mDanmakuStuffer.textScale = scale;
  this.mDanmakuContext.setScaleTextSize(scale);
  if (this.mDanmakuModel != null) {
    this.mDanmakuModel.forceRender();
  }
}
```

- 在 `onWindowSizeChange()` 末尾与 `setOnSizeChangeCallback` 的 `OnSizeChange` 回调里（`aspRatio` 赋值后）追加 `this.scheduleDanmakuScaleRefresh();`
- 新增私有字段 `private mDanmakuScaleTimer: number = -1;`，在 `aboutToDisappear()` 中清理该定时器。

- [x] **Step 4: 静态检查**

Run: `devecocli check arkts common/src/main/ets/components/video/Player.ets`
Expected: 无新增 ERROR（仓库存在 224 条基线错误，只需确认本文件无新增）。

- [x] **Step 5: 构建**

Run: `devecocli build --modules phone tablet`
Expected: BUILD SUCCESSFUL。

---

### Task 2: 物理音量键显示音量条

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`（`mVolStreamCb` l.2519-2529，`onVPanEnd` l.3013-3025 可复用隐藏逻辑）

**Interfaces:**
- Produces: `private showVolumeBarFromChange(): void`（显示音量条并重置 500ms 隐藏计时）

- [x] **Step 1: 回调内显示音量条**

在 `mVolStreamCb` 更新 `mSysVolume`/`mVolumeFillRatio` 之后调用 `this.showVolumeBarFromChange();`，并新增：

```ts
/** 系统媒体音量变化（物理音量键/其他入口）：显示仿系统音量条，500ms 后自动隐藏 */
private showVolumeBarFromChange(): void {
  this.mVolumeBarVisible = true;
  if (this.mVolumeHideTimer >= 0) {
    clearTimeout(this.mVolumeHideTimer);
  }
  this.mVolumeHideTimer = setTimeout(() => {
    this.mVolumeHideTimer = -1;
    this.mVolumeBarVisible = false;
  }, 500);
}
```

- [x] **Step 2: 静态检查**

Run: `devecocli check arkts common/src/main/ets/components/video/Player.ets`
Expected: 无新增 ERROR。

- [x] **Step 3: 构建**

Run: `devecocli build --modules phone tablet`
Expected: BUILD SUCCESSFUL。

---

### Task 3: 端屏组件 PlayerEndPanel

**Files:**
- Create: `common/src/main/ets/components/video/PlayerEndPanel.ets`

**Interfaces:**
- Produces: `@Component export struct PlayerEndPanel`
  - `@Prop related: BaseVideo[]`
  - `@Prop aspRatio: number`
  - `onReplay: () => void`
  - `onSelect: (video: BaseVideo) => void`

- [x] **Step 1: 新建组件**

文件内容要点（ArkTS 严格模式）：

```ts
import { BaseVideo } from '../../model/response/Response';
import { StringUtil } from '../../utils/StringUtil';
import { theme } from '../../theme/ThemeManager';

const END_PANEL_ROWS_MIN_HEIGHT: number = 320;

@Component
export struct PlayerEndPanel {
  @Prop related: BaseVideo[] = [];
  @Prop aspRatio: number = 16 / 9;
  onReplay: () => void = (): void => {
  };
  onSelect: (video: BaseVideo) => void = (video: BaseVideo): void => {
  };
  @State private panelW: number = 0;
  @State private panelH: number = 0;

  private rows(): number {
    return this.aspRatio < 1 && this.panelH >= END_PANEL_ROWS_MIN_HEIGHT ? 2 : 1;
  }

  private replayColW(): number {
    return Math.min(Math.max(this.panelH * 0.16, 56), 96);
  }

  private cardW(): number {
    if (this.rows() === 2) {
      return Math.min(Math.max(this.panelW * 0.5, 150), 260);
    }
    return Math.min(Math.max(Math.min(this.panelH * 0.7, this.panelW * 0.45), 120), 300);
  }

  private titleSize(): number {
    return this.rows() === 2 ? 12 : 13;
  }

  build() {
    Row() {
      Column({ space: 6 }) {
        Image($r('app.media.icon_replay')).width(...).height(...)
        Text('再次播放').fontSize(this.rows() === 2 ? 12 : 11).fontColor('#FFFFFF')
      }
      .width(this.replayColW())
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.onReplay();
      })

      List({ space: 10 }) {
        ForEach(this.related, (item: BaseVideo) => {
          ListItem() {
            Column({ space: 4 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Image(item.pic ? item.pic : $r('app.media.bg_default_show'))
                  .width(this.cardW())
                  .aspectRatio(16 / 9)
                  .borderRadius(5)
                  .objectFit(ImageFit.Cover)
                Text(typeof (item.duration) == 'number'
                  ? StringUtil.parseSecondToVideoDuration(item.duration as number)
                  : item.duration as string)
                  .fontSize(10).fontColor('#FFFFFF')
                  .backgroundColor(theme.playerControlBg)
                  .borderRadius(2).padding({ left: 3, right: 3 })
                  .margin(5)
              }
              Text(item.title ?? '')
                .width(this.cardW())
                .fontSize(this.titleSize())
                .fontColor('#E8E8EA')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width(this.cardW())
            .onClick(() => {
              this.onSelect(item);
            })
          }
        }, (item: BaseVideo) => item.bvid ?? '')
      }
      .listDirection(Axis.Horizontal)
      .lanes(this.rows())
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .layoutWeight(1)
      .height('100%')
      .padding({ top: 10, bottom: 10, right: 10 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#CC000000')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_old: Area, area: Area) => {
      if (typeof area.width === 'number') {
        this.panelW = area.width;
      }
      if (typeof area.height === 'number') {
        this.panelH = area.height;
      }
    })
  }
}
```

约束：
- `duration as number`/`as string` 违反 ArkTS 规范，实现时改用显式类型分支：`let d: string = typeof item.duration === 'number' ? StringUtil.parseSecondToVideoDuration(Number(item.duration)) : `${item.duration}`;`（在 `@Builder` 中不可声明变量时，抽成私有方法 `private durationText(item: BaseVideo): string`）。
- 图标尺寸：`Math.min(Math.max(this.panelH * 0.16, 30), 48)`。
- `ForEach` 键用 `item.bvid ?? ''`。

- [x] **Step 2: 静态检查**

Run: `devecocli check arkts common/src/main/ets/components/video/PlayerEndPanel.ets`
Expected: 0 ERROR。

- [x] **Step 3: 构建**

Run: `devecocli build --modules phone tablet`
Expected: BUILD SUCCESSFUL。

---

### Task 4: PlayerView 接入端屏数据与导航

**Files:**
- Modify: `common/src/main/ets/components/video/Player.ets`（PlayerView：imports、l.200 `replayVisible`、l.967-984 重播遮罩、l.2026-2029 `showRePlay`、l.1484-1516 切集处理）

**Interfaces:**
- Consumes: Task 3 的 `PlayerEndPanel`（`related` / `aspRatio` / `onReplay` / `onSelect`）。
- Produces:
  - `@State private mReplayRelated: BaseVideo[] = []`
  - `private loadReplayRelated(): void`
  - `private filterReplayRelated(all: BaseVideo[]): BaseVideo[]`

- [x] **Step 1: 导入与状态**

- 新增 import：`import { PlayerEndPanel } from './PlayerEndPanel';`、`import { DataSourceManager } from '../../model/DataSourceManager';`、`import { BaseVideo } from '../../model/response/Response';`
- 新增字段：`@State private mReplayRelated: BaseVideo[] = [];`

- [x] **Step 2: 数据装配**

```ts
private filterReplayRelated(all: BaseVideo[]): BaseVideo[] {
  let out: BaseVideo[] = [];
  for (let i = 0; i < all.length; i++) {
    let bvid: string = all[i].bvid ?? '';
    let title: string = all[i].title ?? '';
    if (bvid.startsWith('BV') && title !== '') {
      out.push(all[i]);
    }
  }
  return out;
}

/** 播完端屏：读取页面已加载的相关推荐；为空补拉一次 */
private loadReplayRelated(): void {
  let cached: BaseVideo[] = this.filterReplayRelated(DataSourceManager.getRelatedSource(this.bvid).getAllData());
  this.mReplayRelated = cached;
  if (cached.length > 0) {
    return;
  }
  ApiManager.getInstance().requestRelated(this.bvid).then(() => {
    if (this.mDestroyed || !this.replayVisible) {
      return;
    }
    this.mReplayRelated = this.filterReplayRelated(DataSourceManager.getRelatedSource(this.bvid).getAllData());
  }).catch((err: Error) => {
    BLog.e('BiliPlayer load replay related failed: ' + err.message);
  });
}
```

- `showRePlay()` 内追加 `this.loadReplayRelated();`
- `onSwitchVideoChanged()`（l.1484 区域，`this.bvid = req.bvid;` 附近）追加 `this.mReplayRelated = [];`

- [x] **Step 3: 替换重播遮罩**

将 l.967-984 的居中图标遮罩替换为：

```ts
if (this.replayVisible) {
  PlayerEndPanel({
    related: this.mReplayRelated,
    aspRatio: this.aspRatio,
    onReplay: (): void => {
      this.showLoadIng();
      this.player.play();
    },
    onSelect: (video: BaseVideo): void => {
      router.pushUrl({ url: 'pages/Video', params: { vInfo: video } });
    }
  })
}
```

- [x] **Step 4: 静态检查**

Run: `devecocli check arkts common/src/main/ets/components/video/Player.ets common/src/main/ets/components/video/PlayerEndPanel.ets`
Expected: 无新增 ERROR。

- [x] **Step 5: 构建**

Run: `devecocli build --modules phone tablet`
Expected: BUILD SUCCESSFUL。

---

### Task 5: 真机验证

**Files:** 无

- [x] **Step 1: 安装运行**

Run: `devecocli run --skip-build --module phone --device 54RUT25529005845`
Expected: 应用启动成功。

- [x] **Step 2: 弹幕比例**

- 打开 16:9 视频：全屏弹幕字号记为基准；退出全屏后弹幕明显缩小（约 56%）；折叠播放器时继续缩小。
- 打开 9:16 视频：非全屏展开态与全屏字号一致；上滑折叠到 16:9 最小高度后弹幕缩小（约 32%）。
Expected: 各状态弹幕高度占视频渲染高度比例一致，无跳动/异常。

- [x] **Step 3: 物理音量键**

- 播放中按压音量加/减键（控制栏隐藏、全屏、锁定态各试一次）。
Expected: 播放器右缘出现仿系统音量条并随音量变化，500ms 后自动消失。

- [x] **Step 4: 播完端屏**

- 16:9 横屏视频播完（非全屏与全屏各一次）：左侧“再次播放”，右侧 1 行推荐卡片，可左右滑动。
- 9:16 竖屏视频播完（非全屏）：2 行推荐卡片，可左右滑动；若播放器高度不足自动 1 行。
- 点击卡片：进入对应视频页（叠栈，返回回到上一视频页）。
- 点击“再次播放”：从 0 重新播放，端屏消失。
- 相关数据加载失败场景（断网进入已缓存页面）：端屏只显示重播，不空白。
Expected: 行为与网页预览一致。

- [x] **Step 5: 最终构建**

Run: `devecocli build --modules phone tablet`
Expected: BUILD SUCCESSFUL。
