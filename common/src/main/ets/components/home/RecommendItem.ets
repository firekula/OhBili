/**
 * Copyright (c) 2023 Wathinst <wxz@xkzhineng.com>
 * OhBili is licensed under Mulan PSL v2.
 * You can use this software according to the terms and conditions of the Mulan PSL v2.
 * You may obtain a copy of Mulan PSL v2 at:
 * http://license.coscl.org.cn/MulanPSL2
 * THIS SOFTWARE IS PROVIDED ON AN "AS IS" BASIS, WITHOUT WARRANTIES OF ANY KIND,
 * EITHER EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO NON-INFRINGEMENT,
 * MERCHANTABILITY OR FIT FOR A PARTICULAR PURPOSE.
 * See the Mulan PSL v2 for more details.
 */

import router from '@ohos.router'
import { ImageKnifeComponent, ImageKnifeOption, ScaleType,
  ImageKnifeDrawFactory } from '@ohos/imageknife'
import { BaseVideo } from './../../model/response/Response'
import { BLog } from './../../utils/BLog'
import { StringUtil } from './../../utils/StringUtil'
import { ApiManager } from './../../network/ApiManager'
import { DataSourceManager } from './../../model/DataSourceManager'
import { NavHelper } from './../../utils/NavHelper'
import { WatchLaterItem, WatchLaterOwner, WatchLaterResult } from './../../model/response/WatchLaterResponse'
import { theme } from '../../theme/ThemeManager'
import { SpatialMaterial } from '../../spatial/SpatialMaterial'

/** 稍后再看列表刷新 TTL：仅用于卡片首现预取；菜单打开时强制刷新（在途请求去重） */
const WATCH_LATER_REFRESH_TTL_MS: number = 20000;
/** 本地加入/移除覆盖的有效期：期间菜单与列表以本地结果为准，避免刷新快照晚到回滚 */
const WATCH_LATER_OVERRIDE_TTL_MS: number = 15000;
let watchLaterLastFetchMs: number = 0;
let watchLaterLoading: boolean = false;

/** 最近一次本地加入/移除的覆盖记录（bvid -> 结果），刷新成功后回放 */
interface WatchLaterLocalOverride {
  inList: boolean;
  at: number;
  item?: WatchLaterItem;
}

let watchLaterOverrides: Map<string, WatchLaterLocalOverride> = new Map();

/** 在数据源中按 bvid 查找下标，未找到返回 -1 */
function findWatchLaterIndex(bvid: string): number {
  if (bvid === '') {
    return -1;
  }
  let items: WatchLaterItem[] = DataSourceManager.getWatchLaterSource().getAllData();
  for (let i = 0; i < items.length; i++) {
    if (items[i].bvid === bvid) {
      return i;
    }
  }
  return -1;
}

/** 读取未过期的本地覆盖；过期条目顺手清理，无覆盖返回 undefined */
function getWatchLaterOverride(bvid: string): boolean | undefined {
  let entry: WatchLaterLocalOverride | undefined = watchLaterOverrides.get(bvid);
  if (entry == undefined) {
    return undefined;
  }
  if (Date.now() - entry.at > WATCH_LATER_OVERRIDE_TTL_MS) {
    watchLaterOverrides.delete(bvid);
    return undefined;
  }
  return entry.inList;
}

/** 记录本地加入/移除结果，供菜单判断与刷新快照回放 */
function markWatchLaterOverride(bvid: string, inList: boolean, item?: WatchLaterItem): void {
  if (bvid === '') {
    return;
  }
  let entry: WatchLaterLocalOverride = { inList: inList, at: Date.now() };
  if (item != undefined) {
    entry.item = item;
  }
  watchLaterOverrides.set(bvid, entry);
}

/** 将未过期覆盖回放到数据源：加入快照丢失时补回，移除后快照残留时删除 */
function applyWatchLaterOverrides(): void {
  let now: number = Date.now();
  let expired: string[] = [];
  watchLaterOverrides.forEach((entry: WatchLaterLocalOverride, bvid: string) => {
    if (now - entry.at > WATCH_LATER_OVERRIDE_TTL_MS) {
      expired.push(bvid);
      return;
    }
    let index: number = findWatchLaterIndex(bvid);
    if (entry.inList) {
      if (index < 0 && entry.item != undefined) {
        DataSourceManager.getWatchLaterSource().pushData(entry.item);
      }
    } else if (index >= 0) {
      DataSourceManager.getWatchLaterSource().deleteData(index);
    }
  });
  for (let i = 0; i < expired.length; i++) {
    watchLaterOverrides.delete(expired[i]);
  }
}

/**
 * 已登录时拉取稍后再看列表：force=false 走 TTL（卡片首现批量预取用），
 * force=true 忽略 TTL（菜单打开时调用，保证文案尽量新鲜）；在途请求始终去重。
 */
function ensureWatchLaterLoaded(force: boolean = false): void {
  let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
  if (!loggedIn) {
    return;
  }
  if (watchLaterLoading) {
    return;
  }
  if (!force && Date.now() - watchLaterLastFetchMs < WATCH_LATER_REFRESH_TTL_MS) {
    return;
  }
  watchLaterLoading = true;
  ApiManager.getInstance().requestWatchLater().then((result: WatchLaterResult) => {
    watchLaterLoading = false;
    if (result.success) {
      watchLaterLastFetchMs = Date.now();
      applyWatchLaterOverrides();
    }
  }).catch(() => {
    watchLaterLoading = false;
  });
}

@Component
export struct RecommendItemView {
  private item: BaseVideo
  private ratio: number = 4/3
  /** 展示长按「不感兴趣」菜单（推荐流场景开启；空间投稿等场景不传保持无菜单） */
  private showDislikeMenu: boolean = false
  /** 长按菜单：不感兴趣（隐藏该视频） */
  private onDislike: (item: BaseVideo) => void = () => {}
  /** 长按菜单：不看该 UP 的视频（隐藏该 UP 全部视频） */
  private onDislikeUp: (item: BaseVideo) => void = () => {}

  aboutToAppear(): void {
    ensureWatchLaterLoaded();
  }

  build() {
    if (this.showDislikeMenu) {
      Column() {
        this.CardContent()
      }
      .onClick(() => {
        this.goVideo()
      })
      .bindContextMenu(this.DislikeMenuBuilder(), ResponseType.LongPress, {
        systemMaterial: SpatialMaterial.menu(),
        onAppear: () => {
          // 菜单打开期间先用缓存即时出文案，同时后台强制刷新，下次打开即为最新状态
          ensureWatchLaterLoaded(true);
        }
      })
      .borderRadius(4)
      .backgroundColor(theme.surface)
      .shadow({radius: 3, color: theme.mask})
    } else {
      Column() {
        this.CardContent()
      }
      .onClick(() => {
        this.goVideo()
      })
      .borderRadius(4)
      .backgroundColor(theme.surface)
      .shadow({radius: 3, color: theme.mask})
    }
  }

  @Builder
  CardContent() {
    Stack() {
      /*ImageKnifeComponent({ imageKnifeOption: this.getImageKnifeOption()})
        .width('100%')
        .height('100%')*/
      Image(this.item.pic ? this.item.pic : $r('app.media.bg_default_show'))
        .width('100%')
        .height('100%')
        .borderRadius({ topLeft: 4, topRight: 4 })
      if (this.item.isElecExclusive === true) {
        // 充电专属角标：封面左上角（动态 badge / 空间投稿 is_charging_arc 归一化后透传）
        Text('充电专属')
          .fontSize(10)
          .fontColor('#FFFFFF')
          .backgroundColor(theme.brandPrimary)
          .borderRadius(2)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .position({ x: 4, y: 4 })
      }
      Row() {
        Image($r('app.media.ic_play_count_white'))
          .width(16)
          .height(16)
        Text(StringUtil.generateCN(this.item.stat.view))
          .fontSize(11)
          .fontColor('#FFFFFF')
          .margin({ left: 4, right: 8 })
        Image($r('app.media.ic_danmakus_white'))
          .width(16)
          .height(16)
        Text(this.item.stat.danmaku + "")
          .fontSize(11)
          .fontColor('#FFFFFF')
          .margin({ left: 4, right: 8 })
        Blank()
        Text(StringUtil.stringForTime(<number>this.item.duration * 1000))
          .fontSize(11)
          .fontColor('#FFFFFF')
      }.width('100%').padding(4).linearGradient({
        colors: [["#00000000", 0.0], [theme.playerControlBg, 1.0]]
      })
    }.width('100%')
    .aspectRatio(this.ratio)
    .alignContent(Alignment.BottomStart)

    Text(this.item.title)
      .fontSize(14)
      .fontColor(theme.textPrimary)
      .fontWeight(FontWeight.Regular)
      .height(48)
      .width('100%')
      .textAlign(TextAlign.Start)
      .maxLines(2)
      .align(Alignment.Top)
      .padding({ left: 12, right: 12, top: 12 })
    Row() {
      Image($r('app.media.music_icon_playlist_upper'))
        .width(16)
        .height(16)
        .margin({ left: 12, right: 8 })
      Text(this.item.owner.name)
        .maxLines(1)
        .fontSize(12)
        .fontColor(theme.textFaint)
        .height(30)
        .layoutWeight(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.showDislikeMenu) {
        // 不感兴趣入口：与 UP 主名称同色、无底色，贴名称行右缘（点击弹同款长按菜单）
        Image($r('app.media.ic_more_vert_white'))
          .width(24)
          .height(24)
          .padding(4)
          .fillColor(theme.textFaint)
          .margin({ left: 4, right: 12 })
          .onClick(() => {
            // 消费点击，避免冒泡到卡片 onClick 触发跳转；菜单由 bindMenu 弹出。
            // 先发起强制刷新，菜单打开时按缓存即时出文案，刷新结果供下次打开使用
            ensureWatchLaterLoaded(true);
          })
          .bindMenu(this.DislikeMenuBuilder(), {
            systemMaterial: SpatialMaterial.menu(),
            onAppear: () => {
              ensureWatchLaterLoaded(true);
            }
          })
      }
    }
    .width('100%')
  }

  @Builder
  DislikeMenuBuilder() {
    Menu() {
      MenuItem({ content: this.isInWatchLater() ? '从稍后再看移除' : '稍后再看' })
        .onClick(() => {
          this.toggleWatchLater();
        })
      MenuItem({ content: '不感兴趣' })
        .onClick(() => {
          if (this.onDislike != null) {
            this.onDislike(this.item)
          }
        })
      MenuItem({ content: '不看该 UP 的视频' })
        .onClick(() => {
          if (this.onDislikeUp != null) {
            this.onDislikeUp(this.item)
          }
        })
    }
  }

  /**
   * 当前视频是否已在稍后再看：本地覆盖优先（刚加入/移除的结果），其次共享数据源快照；
   * 菜单每次打开重建，文案随之刷新
   */
  private isInWatchLater(): boolean {
    let bvid: string = this.item.bvid ?? '';
    if (bvid === '') {
      return false;
    }
    let override: boolean | undefined = getWatchLaterOverride(bvid);
    if (override != undefined) {
      return override;
    }
    return findWatchLaterIndex(bvid) >= 0;
  }

  /**
   * 解析卡片条目的 aid：推荐接口无 aid 字段，缺失时由 bvid 离线推导（与云端 dislike 上报同法）
   */
  private resolveCardAid(): number {
    let aid: number = this.item.aid ?? 0;
    if (aid > 0) {
      return aid;
    }
    return StringUtil.bv2av(this.item.bvid ?? '');
  }

  /**
   * 稍后再看点击：未登录引导登录；已登录按当前列表状态加入/移除切换（与播放页操作行一致）
   */
  private toggleWatchLater(): void {
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      NavHelper.goLogin();
      return;
    }
    let aid: number = this.resolveCardAid();
    if (aid <= 0) {
      this.showToast('视频信息获取失败，请重试');
      return;
    }
    if (this.isInWatchLater()) {
      ApiManager.getInstance().removeWatchLater(aid).then((ok: boolean) => {
        if (ok) {
          this.removeWatchLaterLocal();
          this.showToast('已从稍后再看移除');
        } else {
          this.showToast('移除失败，请重试');
        }
      }).catch(() => {
        this.showToast('移除失败，请重试');
      });
      return;
    }
    ApiManager.getInstance().addWatchLater(aid).then((ok: boolean) => {
      if (ok) {
        this.appendWatchLaterLocal(aid);
        this.showToast('已加入稍后再看');
      } else {
        this.showToast('加入稍后再看失败，请重试');
      }
    }).catch(() => {
      this.showToast('加入稍后再看失败，请重试');
    });
  }

  /**
   * 加入成功后同步本地数据源（按 bvid 去重），再次打开菜单即显示「从稍后再看移除」；
   * 稍后再看页返回时会静默刷新，本地占位条目只用于过渡。
   */
  private appendWatchLaterLocal(aid: number): void {
    let bvid: string = this.item.bvid ?? '';
    if (bvid === '') {
      return;
    }
    if (findWatchLaterIndex(bvid) >= 0) {
      markWatchLaterOverride(bvid, true);
      return;
    }
    let owner: WatchLaterOwner = {};
    if (this.item.owner != null) {
      owner.mid = this.item.owner.mid;
      owner.name = this.item.owner.name;
      owner.face = this.item.owner.face;
    }
    let watchLaterItem: WatchLaterItem = {
      aid: aid,
      bvid: this.item.bvid,
      cid: this.item.cid,
      pic: this.item.pic,
      title: this.item.title,
      pubdate: this.item.pubdate,
      owner: owner,
      add_dt: Math.floor(Date.now() / 1000)
    };
    DataSourceManager.getWatchLaterSource().pushData(watchLaterItem);
    markWatchLaterOverride(bvid, true, watchLaterItem);
  }

  /**
   * 移除成功后同步本地数据源；列表未加载或无该条目时直接返回，避免越界删除
   */
  private removeWatchLaterLocal(): void {
    let bvid: string = this.item.bvid ?? '';
    if (bvid === '') {
      return;
    }
    let index: number = findWatchLaterIndex(bvid);
    if (index >= 0) {
      DataSourceManager.getWatchLaterSource().deleteData(index);
    }
    markWatchLaterOverride(bvid, false);
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
    }
  }

  private goVideo(): void {
    router.pushUrl({ url: 'pages/Video', params: { vInfo: this.item } });
  }

  private getImageKnifeOption(): ImageKnifeOption {
    BLog.i("item.pic: " + this.item.pic);
    let imageKnifeOption: ImageKnifeOption =
      {
        loadSrc: this.item.pic ? this.item.pic : $r('app.media.bg_default_show'),
        mainScaleType: ScaleType.CENTER_CROP,
        placeholderSrc: $r('app.media.bg_default_show'),
        placeholderScaleType: ScaleType.CENTER_CROP,
        errorholderSrc: $r('app.media.img_load_fail_place_holder'),
        errorholderSrcScaleType: ScaleType.CENTER_CROP,
        drawLifeCycle:ImageKnifeDrawFactory.createRoundLifeCycle(0, theme.surface, 8)
      };
    return imageKnifeOption;
  }
}
