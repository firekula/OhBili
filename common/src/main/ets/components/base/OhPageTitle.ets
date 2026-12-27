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

import { OhNavBar } from './OhNavBar';
import { SpatialLayout } from '../../spatial/SpatialLayout';
import { SpatialMaterial } from '../../spatial/SpatialMaterial';
import { WindowManager } from '../../utils/WindowManager';

@Component
export struct OhPageTitle {
  private title: string = '';
  private isBack: boolean = true;
  private isTitleCenter: boolean = false;
  private bgColor?: ResourceColor;
  private usePageBg?: boolean;
  private shadowRadius: number = 0;
  private rightText?: string;
  private rightColor?: ResourceColor;
  private showRight?: boolean;
  private onRightClick?: () => void;
  @StorageProp('ohBiliStatusBarHeightVp') statusBarHeightVp: number = 0;

  aboutToAppear(): void {
    if (this.statusBarHeightVp <= 0) {
      const px: number = WindowManager.getStatusBarAvoidHeight();
      if (px > 0) {
        AppStorage.setOrCreate('ohBiliStatusBarHeightVp', this.getUIContext().px2vp(px));
      }
    }
  }

  build() {
    Column() {
      OhNavBar({
        title: this.title,
        isBack: this.isBack,
        isTitleCenter: this.isTitleCenter,
        bgColor: this.bgColor,
        usePageBg: this.usePageBg,
        shadowRadius: this.shadowRadius,
        transparent: SpatialMaterial.isSupported(),
        rightText: this.rightText,
        rightColor: this.rightColor,
        showRight: this.showRight,
        onRightClick: this.onRightClick
      })
    }
    .width('100%')
    .padding({ top: SpatialLayout.USE_EDGE_TO_EDGE_TITLE ? this.statusBarHeightVp : 0 })
    .background(SpatialLayout.titleFallback(this.usePageBg === true, this.bgColor))
    .systemMaterial(SpatialMaterial.titleBar())
  }
}
