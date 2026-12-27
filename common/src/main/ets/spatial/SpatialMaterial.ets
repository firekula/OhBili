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

import { uiMaterial } from '@kit.ArkUI';
import { hdsMaterial, SystemMaterialParams } from '@kit.UIDesignKit';
import { BLog } from '../utils/BLog';
import { theme } from '../theme/ThemeManager';

export class SpatialMaterial {
  private static supported: boolean | undefined = undefined;
  private static logged: boolean = false;

  static isSupported(): boolean {
    if (SpatialMaterial.supported === undefined) {
      try {
        SpatialMaterial.supported = uiMaterial.isImmersiveMaterialSupported();
      } catch (err) {
        SpatialMaterial.supported = false;
      }
      if (!SpatialMaterial.logged) {
        SpatialMaterial.logged = true;
        try {
          BLog.i('SpatialMaterial supported=' + SpatialMaterial.supported +
            ', level=' + uiMaterial.getGlobalMaterialLevel());
        } catch (err) {
          BLog.i('SpatialMaterial supported=' + SpatialMaterial.supported + ', level=unknown');
        }
      }
    }
    return SpatialMaterial.supported === true;
  }

  static tabBar(): uiMaterial.ImmersiveMaterial | undefined {
    if (!SpatialMaterial.isSupported()) {
      return undefined;
    }
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THIN,
      interactive: true,
      lightEffect: { color: SpatialMaterial.brandLight() }
    });
  }

  static titleBar(tint?: string): uiMaterial.ImmersiveMaterial | undefined {
    if (!SpatialMaterial.isSupported()) {
      return undefined;
    }
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      applyShadow: false,
      materialColor: SpatialMaterial.tint(tint)
    });
  }

  private static tint(color?: string): ResourceColor {
    if (color !== undefined && color.length === 7 && color.startsWith('#')) {
      return '#80' + color.substring(1);
    }
    return '#801E1E1E';
  }

  static dialog(): uiMaterial.ImmersiveMaterial | undefined {
    if (!SpatialMaterial.isSupported()) {
      return undefined;
    }
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.ULTRA_THICK
    });
  }

  static menu(): uiMaterial.ImmersiveMaterial | undefined {
    if (!SpatialMaterial.isSupported()) {
      return undefined;
    }
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THICK
    });
  }

  static empty(): uiMaterial.Material {
    return uiMaterial.Material.empty;
  }

  static hdsTabBarEffect(): SystemMaterialParams {
    return {
      materialType: hdsMaterial.MaterialType.ADAPTIVE,
      materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
    };
  }

  private static brandLight(): ResourceColor {
    const brand: string = theme.brandPrimary;
    if (brand.length === 7 && brand.startsWith('#')) {
      return '#33' + brand.substring(1);
    }
    return '#33FFFFFF';
  }
}
