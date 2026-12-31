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

/** 横屏防误触档位持久化键：设置页写入（关/标准/严格），播放器读取 */
export const MISTOUCH_GUARD_KEY: string = 'ohBiliMistouchGuard';

/**
 * 防误触档位参数（vp）：关档整体为 null，不参与判定。
 * edgeDeadVp 左右边缘死区宽度；doubleTapMaxVp 双击两次落点允许的最大距离；
 * contactMaxVp 触点面积上限（0 表示不启用面积过滤）。
 */
export class GestureGuardParams {
  edgeDeadVp: number = 0;
  doubleTapMaxVp: number = 0;
  contactMaxVp: number = 0;
}

/** 档位文案 → 参数；「关」与未知值返回 null（不拦截任何手势） */
export function resolveGestureGuardParams(setting: string): GestureGuardParams | null {
  let params: GestureGuardParams = new GestureGuardParams();
  if (setting === '标准') {
    params.edgeDeadVp = 12;
    params.doubleTapMaxVp = 60;
    params.contactMaxVp = 0;
    return params;
  }
  if (setting === '严格') {
    params.edgeDeadVp = 24;
    params.doubleTapMaxVp = 32;
    params.contactMaxVp = 24;
    return params;
  }
  return null;
}

/** 按下点是否落在左右边缘死区内（只判左右，不判上下；尺寸未就绪一律放行） */
export function isEdgeBlocked(params: GestureGuardParams, x: number, containerW: number): boolean {
  if (Number.isNaN(x) || Number.isNaN(containerW) || containerW <= 0) {
    return false;
  }
  if (params.edgeDeadVp <= 0) {
    return false;
  }
  return x < params.edgeDeadVp || x > containerW - params.edgeDeadVp;
}

/** 触点面积是否超过上限（掌根/大面接触）；contactMaxVp 为 0 表示该档不启用 */
export function isContactBlocked(params: GestureGuardParams, contactW: number, contactH: number): boolean {
  if (params.contactMaxVp <= 0) {
    return false;
  }
  let longest: number = Math.max(contactW, contactH);
  if (Number.isNaN(longest)) {
    return false;
  }
  return longest > params.contactMaxVp;
}

/** 两次落点相距过远 → 视为两次独立接触而非一次双击（欧氏距离） */
export function isDoubleTapTooFar(params: GestureGuardParams, x1: number, y1: number,
  x2: number, y2: number): boolean {
  let dx: number = x2 - x1;
  let dy: number = y2 - y1;
  let distance: number = Math.sqrt(dx * dx + dy * dy);
  if (Number.isNaN(distance)) {
    return false;
  }
  return distance > params.doubleTapMaxVp;
}
