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
import { BLog } from './BLog';

/** 本地历史条目（HistoryLocalStore JSON 存储模型） */
export class LocalHistoryEntry {
  /** 视频 cid */
  cid: number = 0;
  /** 观看进度（秒） */
  progress: number = 0;
  /** 记录时间戳（UNIX 秒） */
  ts: number = 0;
}

/** JSON.parse 一次性 cast 的原始形状，字段校验后拷入 LocalHistoryEntry */
class LocalHistoryRaw {
  cid: number = 0;
  progress: number = 0;
  ts: number = 0;
}

/**
 * 本地观看历史存储（Preferences 封装）：
 * 云端上报不可用（未登录/端点失败）时的本地兜底数据源。
 * 键=bvid，值=LocalHistoryEntry 序列化 JSON 字符串。
 */
export class HistoryLocalStore {
  private static readonly STORE_NAME: string = 'ohBiliLocalHistory';
  /** Preferences 实例缓存（主线程访问，首次 getPreferences 后复用） */
  private static store: preferences.Preferences | null = null;

  /** 写入/覆盖本地历史条目 */
  static async put(bvid: string, entry: LocalHistoryEntry): Promise<void> {
    try {
      let store: preferences.Preferences = await HistoryLocalStore.getStore();
      await store.put(bvid, JSON.stringify(entry));
      await store.flush();
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('HistoryLocalStore put failed, bvid=' + bvid
        + ', code=' + err.code + ', msg=' + err.message);
    }
  }

  /** 读取本地历史条目（无记录/解析失败返回 null） */
  static async get(bvid: string): Promise<LocalHistoryEntry | null> {
    try {
      let store: preferences.Preferences = await HistoryLocalStore.getStore();
      let raw: preferences.ValueType = await store.get(bvid, '');
      if (typeof raw !== 'string' || raw === '') {
        return null;
      }
      let parsed: LocalHistoryRaw = JSON.parse(raw) as LocalHistoryRaw;
      if (parsed == null) {
        return null;
      }
      let entry: LocalHistoryEntry = new LocalHistoryEntry();
      entry.cid = typeof parsed.cid === 'number' ? parsed.cid : 0;
      entry.progress = typeof parsed.progress === 'number' ? parsed.progress : 0;
      entry.ts = typeof parsed.ts === 'number' ? parsed.ts : 0;
      return entry;
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('HistoryLocalStore get failed, bvid=' + bvid
        + ', code=' + err.code + ', msg=' + err.message);
      return null;
    }
  }

  /** 获取（并缓存）Preferences 实例：上下文取 Ability 启动时挂载的 globalThis.appContext */
  private static async getStore(): Promise<preferences.Preferences> {
    if (HistoryLocalStore.store != null) {
      return HistoryLocalStore.store;
    }
    let context: common.UIAbilityContext = globalThis.appContext;
    HistoryLocalStore.store = await preferences.getPreferences(context,
      { name: HistoryLocalStore.STORE_NAME });
    return HistoryLocalStore.store;
  }
}
