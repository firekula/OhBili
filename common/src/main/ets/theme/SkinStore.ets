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
import { DEFAULT_SKIN_ID } from './SkinDefs';

/**
 * 皮肤选择持久化（Preferences 封装）：
 * 键 'skinId'，值为皮肤 id（SKINS 之一）；无记录/失败回落 DEFAULT_SKIN_ID。
 */
export class SkinStore {
  private static readonly STORE_NAME: string = 'ohBiliSkin';
  private static readonly KEY_SKIN_ID: string = 'skinId';
  /** Preferences 实例缓存（主线程访问，首次 getPreferences 后复用） */
  private static store: preferences.Preferences | null = null;

  /** 读取皮肤 id（无记录/失败返回默认皮肤 id） */
  static async getSkinId(): Promise<string> {
    try {
      let store: preferences.Preferences = await SkinStore.getStore();
      let raw: preferences.ValueType = await store.get(SkinStore.KEY_SKIN_ID, '');
      if (typeof raw !== 'string' || raw === '') {
        return DEFAULT_SKIN_ID;
      }
      return raw;
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('SkinStore getSkinId failed, code=' + err.code + ', msg=' + err.message);
      return DEFAULT_SKIN_ID;
    }
  }

  /** 写入皮肤 id */
  static async putSkinId(id: string): Promise<void> {
    try {
      let store: preferences.Preferences = await SkinStore.getStore();
      await store.put(SkinStore.KEY_SKIN_ID, id);
      await store.flush();
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('SkinStore putSkinId failed, id=' + id + ', code=' + err.code + ', msg=' + err.message);
    }
  }

  /** 获取（并缓存）Preferences 实例：上下文取 Ability 启动时挂载的 globalThis.appContext */
  private static async getStore(): Promise<preferences.Preferences> {
    if (SkinStore.store != null) {
      return SkinStore.store;
    }
    let context: common.UIAbilityContext = globalThis.appContext;
    SkinStore.store = await preferences.getPreferences(context,
      { name: SkinStore.STORE_NAME });
    return SkinStore.store;
  }
}
