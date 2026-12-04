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

/** 播放模式（四档，全局持久化，UI 反应经 AppStorage 键 'ohBiliPlayMode' 传导） */
export enum PlayMode {
  /** 列表顺序播放：播完列表末尾停止 */
  SEQUENCE = 0,
  /** 列表循环播放：末尾回到开头 */
  LOOP_LIST = 1,
  /** 单曲循环播放：播放器 setLoop 实现，advanceAuto 返回 null */
  LOOP_ONE = 2,
  /** 不自动连播：播完显示重播按钮（现状行为） */
  NO_AUTO = 3,
}

/** 收藏夹排序（FavDetail 列表显示与播放会话共用） */
export enum FavSort {
  /** 最新收藏 */
  NEWEST_FAV = 0,
  /** 最早收藏 */
  OLDEST_FAV = 1,
  /** 最多播放 */
  MOST_VIEW = 2,
  /** 最新投稿 */
  NEWEST_PUB = 3,
}

/** 播放模式标签（模式按钮 toast 用） */
export function playModeLabel(mode: PlayMode): string {
  switch (mode) {
    case PlayMode.SEQUENCE:
      return '列表顺序播放';
    case PlayMode.LOOP_LIST:
      return '列表循环播放';
    case PlayMode.LOOP_ONE:
      return '单曲循环播放';
    case PlayMode.NO_AUTO:
      return '不自动连播';
    default:
      return '列表顺序播放';
  }
}

/** 排序标签（FavDetail 排序入口显示） */
export function favSortLabel(sort: FavSort): string {
  switch (sort) {
    case FavSort.NEWEST_FAV:
      return '最新收藏';
    case FavSort.OLDEST_FAV:
      return '最早收藏';
    case FavSort.MOST_VIEW:
      return '最多播放';
    case FavSort.NEWEST_PUB:
      return '最新投稿';
    default:
      return '最新收藏';
  }
}

/** 收藏夹接口 order 参数映射：最新/最早收藏=mtime、最多播放=view、最新投稿=pubtime */
export function favSortOrderValue(sort: FavSort): string {
  switch (sort) {
    case FavSort.MOST_VIEW:
      return 'view';
    case FavSort.NEWEST_PUB:
      return 'pubtime';
    case FavSort.NEWEST_FAV:
    case FavSort.OLDEST_FAV:
      return 'mtime';
    default:
      return 'mtime';
  }
}

/** 播放列表统一条目（收藏夹/合集共用） */
export class PlaylistEntry {
  public bvid: string = '';
  public title: string = '';
  public cover: string = '';
  public aid: number = 0;
  /** 合集条目自带 cid；收藏条目为 0（起播时经 view 接口解析） */
  public cid: number = 0;
  /** 秒 */
  public durationSec: number = 0;
  /** 收藏条目的失效标记（isFavMediaInvalid 结果） */
  public invalid: boolean = false;
}

/** 前进结果：skippedInvalid 为本轮跳过的失效条目数（供调用方 toast） */
export class AdvanceResult {
  public entry: PlaylistEntry | null = null;
  public skippedInvalid: number = 0;
}
