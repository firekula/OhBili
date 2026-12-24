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
import common from '@ohos.app.ability.common';
import { BusinessError } from '@ohos.base';
import { BLog } from './BLog';

/** 搜索历史最大保留条数（超出后淘汰最旧记录） */
const MAX_HISTORY_COUNT: number = 20;
const KEY_SEARCH_HISTORY: string = 'keywords';

/**
 * 本地搜索历史存储（Preferences 封装）：
 * 键=keywords，值=关键词数组序列化 JSON 字符串（最新在前）。
 */
export class SearchHistoryStore {
  private static readonly STORE_NAME: string = 'ohBiliSearchHistory';
  /** Preferences 实例缓存（主线程访问，首次 getPreferences 后复用） */
  private static store: preferences.Preferences | null = null;

  /** 读取搜索历史（无记录/解析失败返回空数组） */
  static async list(): Promise<string[]> {
    try {
      let store: preferences.Preferences = await SearchHistoryStore.getStore();
      let raw: preferences.ValueType = await store.get(KEY_SEARCH_HISTORY, '');
      if (typeof raw !== 'string' || raw === '') {
        return [];
      }
      let parsed: string[] = JSON.parse(raw) as string[];
      if (parsed == null || !Array.isArray(parsed)) {
        return [];
      }
      let result: string[] = [];
      parsed.forEach((item: string) => {
        if (typeof item === 'string' && item !== '') {
          result.push(item);
        }
      });
      return result;
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('SearchHistoryStore list failed, code=' + err.code + ', msg=' + err.message);
      return [];
    }
  }

  /** 记录一条搜索关键词：去重后置顶，超出上限淘汰最旧记录 */
  static async add(keyword: string): Promise<void> {
    let text: string = (keyword ?? '').trim();
    if (text === '') {
      return;
    }
    try {
      let current: string[] = await SearchHistoryStore.list();
      let next: string[] = [text];
      current.forEach((item: string) => {
        if (item !== text && next.length < MAX_HISTORY_COUNT) {
          next.push(item);
        }
      });
      let store: preferences.Preferences = await SearchHistoryStore.getStore();
      await store.put(KEY_SEARCH_HISTORY, JSON.stringify(next));
      await store.flush();
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('SearchHistoryStore add failed, code=' + err.code + ', msg=' + err.message);
    }
  }

  /** 清空搜索历史 */
  static async clear(): Promise<void> {
    try {
      let store: preferences.Preferences = await SearchHistoryStore.getStore();
      await store.delete(KEY_SEARCH_HISTORY);
      await store.flush();
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('SearchHistoryStore clear failed, code=' + err.code + ', msg=' + err.message);
    }
  }

  /** 获取（并缓存）Preferences 实例：上下文取 Ability 启动时挂载的 globalThis.appContext */
  private static async getStore(): Promise<preferences.Preferences> {
    if (SearchHistoryStore.store != null) {
      return SearchHistoryStore.store;
    }
    let context: common.UIAbilityContext = globalThis.appContext;
    SearchHistoryStore.store = await preferences.getPreferences(context,
      { name: SearchHistoryStore.STORE_NAME });
    return SearchHistoryStore.store;
  }
}
