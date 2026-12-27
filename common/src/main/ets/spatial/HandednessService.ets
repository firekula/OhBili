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

import { motion } from '@kit.MultimodalAwarenessKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { BLog } from '../utils/BLog';

export class HandednessService {
  private static started: boolean = false;
  private static callback: (status: motion.OperatingHandStatus) => void =
    (status: motion.OperatingHandStatus) => {
      BLog.i('HandednessService status=' + status);
      if (status === motion.OperatingHandStatus.LEFT_HAND_OPERATED) {
        AppStorage.setOrCreate('ohBiliIsRightHand', false);
      } else if (status === motion.OperatingHandStatus.RIGHT_HAND_OPERATED) {
        AppStorage.setOrCreate('ohBiliIsRightHand', true);
      }
    };

  static start(): void {
    if (HandednessService.started) {
      return;
    }
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      BLog.i('HandednessService unavailable');
      return;
    }
    AppStorage.setOrCreate('ohBiliIsRightHand', true);
    try {
      motion.on('operatingHandChanged', HandednessService.callback);
      HandednessService.started = true;
      BLog.i('HandednessService started');
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('HandednessService on failed code=' + err.code + ', msg=' + err.message);
    }
  }

  static stop(): void {
    if (!HandednessService.started) {
      return;
    }
    try {
      motion.off('operatingHandChanged', HandednessService.callback);
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('HandednessService off failed code=' + err.code + ', msg=' + err.message);
    }
    HandednessService.started = false;
  }
}
