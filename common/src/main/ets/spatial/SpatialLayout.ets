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

import { theme } from '../theme/ThemeManager';

export class SpatialLayout {
  static readonly TITLE_BAR_HEIGHT: number = 48;
  static readonly TAB_BAR_INSET: number = 88;
  static readonly TAB_BAR_BOTTOM_MARGIN: number = 12;
  static readonly QUICK_ACTION_GAP: number = 16;
  static USE_EDGE_TO_EDGE_TITLE: boolean = false;

  static tabBarMask(): string {
    const bg: string = theme.pageBg;
    if (bg.length === 7 && bg.startsWith('#')) {
      return '#CC' + bg.substring(1);
    }
    return '#CC000000';
  }

  static titleFallback(usePageBg: boolean, bgColor?: ResourceColor): ResourceColor {
    if (usePageBg) {
      return theme.pageBg;
    }
    return bgColor ?? theme.surface;
  }
}
