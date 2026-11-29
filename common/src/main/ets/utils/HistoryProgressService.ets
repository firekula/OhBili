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
import { BLog } from './BLog';
import { ApiManager } from '../network/ApiManager';

/**
 * 历史进度上报编排门面（fire-and-forget）：
 * Player 心跳/关键事件 → 本类 report() → ApiManager.reportHistoryProgress
 * （未登录仅本地；report 端点失败码降级 heartbeat，再失败 local；本地兜底必写）。
 * 上报不阻塞播放：调用后立即返回，失败静默。
 */
export class HistoryProgressService {
  /** 播放不足该秒数不上报（快速划过/误触不写历史） */
  static readonly MIN_PLAY_SEC: number = 5;
  /** 距结尾不足该秒数按完整时长上报（视为看完） */
  static readonly NEAR_END_SEC: number = 30;
  /** 心跳上报间隔（秒，对齐 web 播放器 15s 心跳） */
  static readonly HEARTBEAT_INTERVAL_SEC: number = 15;

  /**
   * fire-and-forget 上报历史进度（不抛异常，失败静默，日志兜底）
   * @param bvid 视频 bvid（番剧场景为空串，由 ApiManager 以 aid 生成本地键）
   * @param aid 视频 aid（>0，调用方保证）
   * @param cid 分 P cid
   * @param progressSec 观看进度（秒，片尾附近为完整时长）
   * @param realtimeSec 本次与上次上报的间隔秒（首次为当前进度）
   */
  static report(bvid: string, aid: number, cid: number,
    progressSec: number, realtimeSec: number): void {
    ApiManager.getInstance().reportHistoryProgress(bvid, aid, cid, progressSec, realtimeSec)
      .catch((error: BusinessError) => {
        BLog.w('HistoryProgressService report failed, aid=' + aid
          + ', msg=' + (error.message ?? ''));
      });
  }
}
