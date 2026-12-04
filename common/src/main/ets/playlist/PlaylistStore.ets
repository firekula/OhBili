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

import preferences from '@ohos.data.preferences';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { BLog } from '../utils/BLog';
import { PlayMode } from './PlaylistTypes';

/**
 * 播放模式持久化（Preferences 封装，照 HistoryLocalStore 模式）：
 * PlaylistController 经本类读写 PlayMode，UI 不直接访问。
 */
export class PlaylistStore {
  private static readonly STORE_NAME: string = 'ohBiliPlaylist';
  private static readonly KEY_PLAY_MODE: string = 'playMode';
  /** Preferences 实例缓存（主线程访问，首次 getPreferences 后复用） */
  private static store: preferences.Preferences | null = null;

  /** 读取持久化播放模式（无记录/解析失败返回 PlayMode.SEQUENCE） */
  static async getPlayMode(): Promise<PlayMode> {
    try {
      let store: preferences.Preferences = await PlaylistStore.getStore();
      let raw: preferences.ValueType = await store.get(PlaylistStore.KEY_PLAY_MODE, -1);
      if (typeof raw !== 'number') {
        return PlayMode.SEQUENCE;
      }
      return PlaylistStore.modeFromValue(raw);
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('PlaylistStore getPlayMode failed, code=' + err.code + ', msg=' + err.message);
      return PlayMode.SEQUENCE;
    }
  }

  /** 持久化播放模式 */
  static async putPlayMode(mode: PlayMode): Promise<void> {
    try {
      let store: preferences.Preferences = await PlaylistStore.getStore();
      await store.put(PlaylistStore.KEY_PLAY_MODE, mode);
      await store.flush();
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('PlaylistStore putPlayMode failed, code=' + err.code + ', msg=' + err.message);
    }
  }

  /** 数值（可能越界/污染）转 PlayMode，未知值回退 SEQUENCE（不经 as 断言） */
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

  /** 获取（并缓存）Preferences 实例：上下文取 Ability 启动时挂载的 globalThis.appContext */
  private static async getStore(): Promise<preferences.Preferences> {
    if (PlaylistStore.store != null) {
      return PlaylistStore.store;
    }
    let context: common.UIAbilityContext = globalThis.appContext;
    PlaylistStore.store = await preferences.getPreferences(context,
      { name: PlaylistStore.STORE_NAME });
    return PlaylistStore.store;
  }
}
