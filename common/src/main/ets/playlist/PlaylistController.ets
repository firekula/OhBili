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

import { BusinessError } from '@kit.BasicServicesKit';
import { BLog } from '../utils/BLog';
import { FavMedia, FavPageData, isFavMediaInvalid } from '../model/response/FavResourceResponse';
import { UgcSeason, UgcSeasonSection, UgcSeasonEpisode } from '../model/response/ViewResponse';
import { PlaylistStore } from './PlaylistStore';
import { FavPager } from './FavPager';
import { PlayMode, FavSort, PlaylistEntry, AdvanceResult } from './PlaylistTypes';

/**
 * 全局播放列表控制器（单会话单例）：
 * common 模块普通 class，不带任何状态装饰器（红线）；
 * UI 反应经 AppStorage 键传导——'ohBiliPlayMode'(number)/'ohBiliPlaylistActive'(boolean)。
 * 会话来源：收藏夹（FavPager 懒加载分页）/合集（episodes 扁平化）；单视频不入会话。
 */
export class PlaylistController {
  private static readonly KEY_PLAY_MODE: string = 'ohBiliPlayMode';
  private static readonly KEY_PLAYLIST_ACTIVE: string = 'ohBiliPlaylistActive';
  /** 收藏夹会话与 FavDetail 列表共用的每页条数 */
  private static readonly FAV_PAGE_SIZE: number = 20;
  /** 预取阈值：index 之后剩余条目 ≤3 时预取下一页 */
  private static readonly PREFETCH_REMAINING: number = 3;
  private static instance: PlaylistController | null = null;

  /** 会话条目（收藏夹已加载页/合集扁平化） */
  private entries: PlaylistEntry[] = [];
  /** 当前播放下标 */
  private index: number = -1;
  /** 收藏夹会话分页器（合集会话为 null） */
  private pager: FavPager | null = null;
  /** 收藏夹会话 mediaId（非收藏夹会话为 -1，供 FavDetail 取消收藏联动判断） */
  private favMediaId: number = -1;
  /** 收藏夹会话收藏夹名（选集面板标题；非收藏夹会话为 ''，面板回退文案「收藏夹」） */
  private folderTitle: string = '';
  /** 预取并发锁 */
  private prefetching: boolean = false;
  /** 当前条目已被 removeEntry 移除：index 指向未播继任条目，前进须从 index 起扫 */
  private currentPending: boolean = false;

  private constructor() {
  }

  static getInstance(): PlaylistController {
    let inst: PlaylistController | null = PlaylistController.instance;
    if (inst == null) {
      inst = new PlaylistController();
      PlaylistController.instance = inst;
    }
    return inst;
  }

  /** 启动接线：读 PlaylistStore → AppStorage.setOrCreate('ohBiliPlayMode', mode) */
  async loadMode(): Promise<void> {
    let mode: PlayMode = await PlaylistStore.getPlayMode();
    AppStorage.setOrCreate(PlaylistController.KEY_PLAY_MODE, mode);
  }

  getMode(): PlayMode {
    let value: number | undefined = AppStorage.get<number>(PlaylistController.KEY_PLAY_MODE);
    return PlaylistController.modeFromValue(value ?? PlayMode.SEQUENCE);
  }

  /** AppStorage + PlaylistStore.putPlayMode */
  setMode(mode: PlayMode): void {
    AppStorage.setOrCreate(PlaylistController.KEY_PLAY_MODE, mode);
    PlaylistStore.putPlayMode(mode);
  }

  /** SEQUENCE→LOOP_LIST→LOOP_ONE→NO_AUTO→循环 */
  cycleMode(): PlayMode {
    let mode: PlayMode = this.getMode();
    let next: PlayMode = PlayMode.SEQUENCE;
    if (mode === PlayMode.SEQUENCE) {
      next = PlayMode.LOOP_LIST;
    } else if (mode === PlayMode.LOOP_LIST) {
      next = PlayMode.LOOP_ONE;
    } else if (mode === PlayMode.LOOP_ONE) {
      next = PlayMode.NO_AUTO;
    }
    this.setMode(next);
    return next;
  }

  hasSession(): boolean {
    return this.index >= 0 && this.index < this.entries.length;
  }

  /** entries[index]?.bvid ?? '' */
  currentBvid(): string {
    if (!this.hasSession()) {
      return '';
    }
    return this.entries[this.index].bvid;
  }

  /** 当前收藏夹会话 mediaId（非收藏夹会话为 -1） */
  sessionFavMediaId(): number {
    return this.favMediaId;
  }

  /** 当前会话收藏夹名（非收藏夹会话为 ''，面板回退文案「收藏夹」） */
  sessionFolderTitle(): string {
    return this.folderTitle;
  }

  /** 选集面板用：当前已加载条目快照（浅拷贝数组，内部追加/移除不影响调用方持有引用） */
  getEntriesSnapshot(): PlaylistEntry[] {
    return this.entries.slice();
  }

  /** 选集面板用：当前播放条目下标 */
  getCurrentIndex(): number {
    return this.index;
  }

  /** 选集面板用：会话总条数（收藏夹会话取分页器总数，合集会话为扁平化条数） */
  getTotalCount(): number {
    let pager: FavPager | null = this.pager;
    return pager != null ? pager.totalCount() : this.entries.length;
  }

  /** 选集面板用：是否还有更多页可加载（合集会话恒 false） */
  hasMoreForPanel(): boolean {
    let pager: FavPager | null = this.pager;
    return pager != null && pager.morePages();
  }

  /** 选集面板用：追加加载下一页，完成后回调 onAppended（复用预取锁，失败静默仍回调） */
  appendNextPageForPanel(onAppended: () => void): void {
    let pager: FavPager | null = this.pager;
    if (pager == null || this.prefetching || !pager.morePages()) {
      return;
    }
    this.prefetching = true;
    this.prefetchNextPage(pager).then(() => {
      onAppended();
    });
  }

  /** 选集面板点选用：按 bvid 定位已加载条目置当前下标（不重排条目），未命中返回 false */
  jumpToBvid(bvid: string): boolean {
    if (bvid === '') {
      return false;
    }
    for (let i: number = 0; i < this.entries.length; i++) {
      if (this.entries[i].bvid === bvid) {
        this.index = i;
        this.currentPending = false;
        return true;
      }
    }
    return false;
  }

  /** 收藏夹会话：entries 由调用方（FavDetail）传入已加载页转换的 PlaylistEntry[] */
  startFavSession(folderTitle: string, mediaId: number, sort: FavSort, entries: PlaylistEntry[],
    startIndex: number, loadedPn: number, hasMore: boolean, totalCount: number): boolean {
    if (entries == null || entries.length === 0) {
      return false;
    }
    if (startIndex < 0 || startIndex >= entries.length) {
      return false;
    }
    this.folderTitle = folderTitle;
    this.favMediaId = mediaId;
    this.entries = entries;
    this.index = startIndex;
    this.currentPending = false;
    this.pager = new FavPager(mediaId, sort, PlaylistController.FAV_PAGE_SIZE);
    this.pager.seed(loadedPn, hasMore, totalCount);
    AppStorage.setOrCreate(PlaylistController.KEY_PLAYLIST_ACTIVE, true);
    BLog.i('PlaylistController startFavSession mediaId=' + mediaId + ', sort=' + sort
      + ', size=' + entries.length + ', startIndex=' + startIndex);
    // 会话起点临近页尾时先行预取，避免首次前进时无条目可进
    this.prefetchIfNeeded();
    return true;
  }

  /** 合集会话：sections 扁平化为 entries，startBvid 定位 index */
  startSeasonSession(season: UgcSeason, startBvid: string): boolean {
    if (season == null) {
      return false;
    }
    let flattened: PlaylistEntry[] = [];
    let sections: UgcSeasonSection[] = season.sections ?? [];
    for (let i: number = 0; i < sections.length; i++) {
      let episodes: UgcSeasonEpisode[] = sections[i].episodes ?? [];
      for (let j: number = 0; j < episodes.length; j++) {
        flattened.push(PlaylistController.entryFromEpisode(episodes[j]));
      }
    }
    if (flattened.length === 0) {
      return false;
    }
    let start: number = -1;
    if (startBvid !== '') {
      for (let k: number = 0; k < flattened.length; k++) {
        if (flattened[k].bvid === startBvid) {
          start = k;
          break;
        }
      }
    }
    if (start < 0) {
      return false;
    }
    this.favMediaId = -1;
    this.folderTitle = '';
    this.entries = flattened;
    this.index = start;
    this.pager = null;
    this.currentPending = false;
    AppStorage.setOrCreate(PlaylistController.KEY_PLAYLIST_ACTIVE, true);
    BLog.i('PlaylistController startSeasonSession size=' + flattened.length
      + ', index=' + start);
    return true;
  }

  /** AppStorage 'ohBiliPlaylistActive' 置 false，清 entries/pager */
  endSession(): void {
    this.entries = [];
    this.index = -1;
    this.pager = null;
    this.favMediaId = -1;
    this.folderTitle = '';
    this.currentPending = false;
    AppStorage.setOrCreate(PlaylistController.KEY_PLAYLIST_ACTIVE, false);
  }

  /** DONE 驱动的自动前进：SEQUENCE 越界返回 null；LOOP_LIST 回绕；NO_AUTO/LOOP_ONE 返回 null */
  advanceAuto(): AdvanceResult {
    let result: AdvanceResult = new AdvanceResult();
    if (!this.hasSession()) {
      return result;
    }
    let mode: PlayMode = this.getMode();
    if (mode === PlayMode.LOOP_ONE || mode === PlayMode.NO_AUTO) {
      return result;
    }
    this.prefetchIfNeeded();
    let loop: boolean = mode === PlayMode.LOOP_LIST;
    // 当前条目已移除时 index 指向未播继任条目，前进从 index 起扫（落在继任条目上）
    let startFrom: number = this.currentPending ? this.index - 1 : this.index;
    let target: number = this.scanNext(startFrom, 1, loop, result);
    if (target < 0) {
      return result;
    }
    this.index = target;
    this.currentPending = false;
    result.entry = this.entries[target];
    return result;
  }

  /** 手动前进/后退（控制栏按钮）：LOOP_LIST 回绕，其余方向越界返回 null；±1 */
  advanceManual(delta: number): AdvanceResult {
    let result: AdvanceResult = new AdvanceResult();
    if (!this.hasSession() || delta === 0) {
      return result;
    }
    this.prefetchIfNeeded();
    let loop: boolean = this.getMode() === PlayMode.LOOP_LIST;
    // 向前且当前条目已移除时从未播继任条目起扫；向后不受影响（上一曲语义）
    let startFrom: number = this.index;
    if (delta > 0 && this.currentPending) {
      startFrom = this.index - 1;
    }
    let target: number = this.scanNext(startFrom, delta, loop, result);
    if (target < 0) {
      return result;
    }
    this.index = target;
    this.currentPending = false;
    result.entry = this.entries[target];
    return result;
  }

  /** 收藏夹取消收藏同步：按 bvid 移除条目并修正 index */
  removeEntry(bvid: string): void {
    if (bvid === '') {
      return;
    }
    let found: number = -1;
    for (let i: number = 0; i < this.entries.length; i++) {
      if (this.entries[i].bvid === bvid) {
        found = i;
        break;
      }
    }
    if (found < 0) {
      return;
    }
    this.entries.splice(found, 1);
    if (this.entries.length === 0) {
      this.endSession();
      return;
    }
    if (found < this.index) {
      this.index--;
    } else if (found === this.index) {
      // 移除的是当前条目：index 顺延指向继任条目，标记其未播，
      // 使下次前进从 index 起扫（落在继任条目上，不跳过它）
      this.currentPending = true;
    }
  }

  /**
   * 从 fromIndex 起（不含）沿 delta 方向扫描下一个有效条目；loop 为 true 时越界回绕。
   * 扫描步数上限 entries.length（防整夹失效死循环），跳过数累计进 out.skippedInvalid。
   * 返回目标下标，未命中返回 -1。
   */
  private scanNext(fromIndex: number, delta: number, loop: boolean, out: AdvanceResult): number {
    let count: number = this.entries.length;
    if (count === 0) {
      return -1;
    }
    let scanned: number = 0;
    let cursor: number = fromIndex;
    while (scanned < count) {
      cursor = cursor + delta;
      if (cursor >= count) {
        if (!loop) {
          return -1;
        }
        cursor = cursor - count;
      } else if (cursor < 0) {
        if (!loop) {
          return -1;
        }
        cursor = cursor + count;
      }
      scanned++;
      if (!this.entries[cursor].invalid) {
        return cursor;
      }
      out.skippedInvalid++;
    }
    return -1;
  }

  /** 收藏夹会话 index 之后剩余条目 ≤3 且 pager.morePages() 时异步预取下一页追加 entries */
  private prefetchIfNeeded(): void {
    let pager: FavPager | null = this.pager;
    if (pager == null || this.prefetching || !pager.morePages()) {
      return;
    }
    if (this.entries.length - this.index - 1 > PlaylistController.PREFETCH_REMAINING) {
      return;
    }
    this.prefetching = true;
    this.prefetchNextPage(pager);
  }

  /** 预取并发锁内执行；失败静默（下次 advance 重试）；会话已切换/结束则丢弃过期页 */
  private async prefetchNextPage(pagerRef: FavPager): Promise<void> {
    try {
      let page: FavPageData | null = await pagerRef.nextPage();
      if (page == null) {
        return;
      }
      if (this.pager !== pagerRef) {
        return;
      }
      for (let i: number = 0; i < page.medias.length; i++) {
        this.entries.push(PlaylistController.entryFromFavMedia(page.medias[i]));
      }
      BLog.d('PlaylistController prefetch appended=' + page.medias.length
        + ', total=' + this.entries.length);
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('PlaylistController prefetch failed, code=' + err.code + ', msg=' + err.message);
    } finally {
      this.prefetching = false;
    }
  }

  /** UgcSeasonEpisode → PlaylistEntry（合集条目自带 cid） */
  private static entryFromEpisode(ep: UgcSeasonEpisode): PlaylistEntry {
    let entry: PlaylistEntry = new PlaylistEntry();
    entry.bvid = ep.bvid ?? '';
    entry.title = ep.title ?? '';
    entry.cover = ep.arc?.pic ?? ep.cover ?? '';
    entry.aid = ep.aid ?? 0;
    entry.cid = ep.cid ?? 0;
    entry.durationSec = ep.arc?.duration ?? ep.duration ?? 0;
    entry.invalid = false;
    return entry;
  }

  /** FavMedia → PlaylistEntry（预取页转换，收藏条目 cid=0 经 view 接口解析） */
  private static entryFromFavMedia(item: FavMedia): PlaylistEntry {
    let entry: PlaylistEntry = new PlaylistEntry();
    entry.bvid = item.bvid ?? '';
    entry.title = item.title ?? '';
    entry.cover = item.cover ?? '';
    entry.aid = item.id ?? 0;
    entry.cid = 0;
    entry.durationSec = item.duration ?? 0;
    entry.invalid = isFavMediaInvalid(item);
    return entry;
  }

  /** 数值转 PlayMode，未知值回退 SEQUENCE（不经 as 断言） */
  private static modeFromValue(value: number): PlayMode {
    if (value === PlayMode.LOOP_LIST) {
      return PlayMode.LOOP_LIST;
    }
    if (value === PlayMode.LOOP_ONE) {
      return PlayMode.LOOP_ONE;
    }
    if (value === PlayMode.NO_AUTO) {
      return PlayMode.NO_AUTO;
    }
    return PlayMode.SEQUENCE;
  }
}
