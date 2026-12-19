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

import { ConfigurationConstant, common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { BLog } from '../utils/BLog';
import { WindowManager } from '../utils/WindowManager';
import { SkinDef, SkinValues, SKINS, DEFAULT_SKIN_ID } from './SkinDefs';
import { SkinStore } from './SkinStore';

/** 运行时主题色板：@Trace 字段级响应，皮肤/深浅变化时由 ThemeManager.reResolve 就地重写 */
@ObservedV2
export class ThemePalette {
  @Trace public pageBg: string = '';
  @Trace public surface: string = '';
  @Trace public surfaceSoft: string = '';
  @Trace public surfaceElevated: string = '';
  @Trace public textPrimary: string = '';
  @Trace public textMid: string = '';
  @Trace public textSecondary: string = '';
  @Trace public textTertiary: string = '';
  @Trace public textFaint: string = '';
  @Trace public tabInactive: string = '';
  @Trace public divider: string = '';
  @Trace public border: string = '';
  @Trace public iconSecondary: string = '';
  @Trace public placeholder: string = '';
  @Trace public brandPrimary: string = '';
  @Trace public brandPrimarySoft: string = '';
  @Trace public onBrand: string = '';
  @Trace public brandSecondary: string = '';
  @Trace public success: string = '';
  @Trace public danger: string = '';
  @Trace public warning: string = '';
  @Trace public badgePremium: string = '';
  @Trace public mask: string = '';
  @Trace public playerBg: string = '';
  @Trace public playerControlBg: string = '';
}

/** 全局主题色板单例（不得被任何 V1/V2 状态装饰器修饰，只以普通成员或直接 import 读取） */
export const theme: ThemePalette = new ThemePalette();

/**
 * 主题引擎：皮肤 × 深浅 → theme 色板重解析；
 * 状态栏/导航条/窗口底色应用（applyBars）。
 * 只 import SkinDefs/SkinStore/WindowManager，不 import ThemeUtil（规避循环依赖）。
 */
export class ThemeManager {
  private static skinId: string = DEFAULT_SKIN_ID;
  /** 全窗口常驻沉浸式（仅 phone 开启；tablet 保持标准布局，默认关闭） */
  static immersiveEnabled: boolean = false;

  /**
   * 开启/关闭全窗口常驻沉浸式（产品级开关：PhoneAbility 启动时开启，tablet 不调用）
   */
  static setImmersiveEnabled(enabled: boolean): void {
    ThemeManager.immersiveEnabled = enabled;
  }

  /**
   * 当前是否深色模式：
   * 用户选了 浅色/深色 时以选择为准；跟随系统时读取当前生效配置。
   * darkFromConfig：配置回调场景传入回调参数的深浅值（回调时 context.config 可能尚未更新）。
   */
  static isDarkMode(darkFromConfig?: boolean): boolean {
    let mode: string = AppStorage.get<string>('ohBiliColorMode') ?? '跟随系统';
    if (mode === '深色') {
      return true;
    }
    if (mode === '浅色') {
      return false;
    }
    if (darkFromConfig !== undefined) {
      return darkFromConfig;
    }
    try {
      let ctx: common.UIAbilityContext = globalThis.appContext;
      if (ctx != undefined) {
        return ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      }
    } catch (err) {
      // 配置读取失败按浅色处理
    }
    return false;
  }

  /** 当前皮肤 id */
  static currentSkinId(): string {
    return ThemeManager.skinId;
  }

  /** 启动加载：读取持久化皮肤 id 并重解析色板（永不 reject，失败回落默认皮肤） */
  static async load(): Promise<void> {
    try {
      let id: string = await SkinStore.getSkinId();
      ThemeManager.skinId = id;
    } catch (error) {
      const err = error as BusinessError;
      BLog.e('ThemeManager load failed, code=' + err.code + ', msg=' + err.message);
      ThemeManager.skinId = DEFAULT_SKIN_ID;
    }
    // 持久化皮肤 id 合法性校验：未知 id 回落默认皮肤并写回持久化（保证设置页选中态一致）
    if (ThemeManager.findSkinDef(ThemeManager.skinId) == null) {
      BLog.w('ThemeManager load unknown skin id: ' + ThemeManager.skinId + ', fallback to default');
      ThemeManager.skinId = DEFAULT_SKIN_ID;
      await SkinStore.putSkinId(DEFAULT_SKIN_ID);
    }
    ThemeManager.reResolve();
  }

  /** 切换皮肤（未知 id 忽略）：赋值 → 重解析 → 刷新状态栏/窗口底色 → 持久化 */
  static async setSkin(id: string): Promise<void> {
    let known: boolean = false;
    for (let i = 0; i < SKINS.length; i++) {
      if (SKINS[i].id === id) {
        known = true;
        break;
      }
    }
    if (!known) {
      BLog.w('ThemeManager setSkin ignored unknown skin id: ' + id);
      return;
    }
    ThemeManager.skinId = id;
    ThemeManager.reResolve();
    ThemeManager.applyBars();
    await SkinStore.putSkinId(id);
  }

  /** 重解析：当前皮肤 × 深浅 → 就地重写 theme 全部 25 字段（darkFromConfig 透传给 isDarkMode，见其说明） */
  static reResolve(darkFromConfig?: boolean): void {
    let def: SkinDef | null = ThemeManager.findSkinDef(ThemeManager.skinId);
    if (def == null) {
      def = ThemeManager.findSkinDef(DEFAULT_SKIN_ID);
    }
    if (def == null) {
      return;
    }
    const v: SkinValues = ThemeManager.isDarkMode(darkFromConfig) ? def.dark : def.light;
    theme.pageBg = v.pageBg;
    theme.surface = v.surface;
    theme.surfaceSoft = v.surfaceSoft;
    theme.surfaceElevated = v.surfaceElevated;
    theme.textPrimary = v.textPrimary;
    theme.textMid = v.textMid;
    theme.textSecondary = v.textSecondary;
    theme.textTertiary = v.textTertiary;
    theme.textFaint = v.textFaint;
    theme.tabInactive = v.tabInactive;
    theme.divider = v.divider;
    theme.border = v.border;
    theme.iconSecondary = v.iconSecondary;
    theme.placeholder = v.placeholder;
    theme.brandPrimary = v.brandPrimary;
    theme.brandPrimarySoft = v.brandPrimarySoft;
    theme.onBrand = v.onBrand;
    theme.brandSecondary = v.brandSecondary;
    theme.success = v.success;
    theme.danger = v.danger;
    theme.warning = v.warning;
    theme.badgePremium = v.badgePremium;
    theme.mask = v.mask;
    theme.playerBg = v.playerBg;
    theme.playerControlBg = v.playerControlBg;
  }

  /**
   * 标准页面状态栏/导航条/窗口配色应用：
   * - 沉浸模式（phone）：窗口布局全程 immersive，系统栏保持主题实色（内容避让由页面
   *   padding 承担，视觉与标准布局一致）；
   * - 非沉浸（tablet/默认）：现状标准布局。
   * 状态栏/导航条背景与内容色、窗口底色全部取 theme 字段。
   */
  static applyBars(): void {
    WindowManager.setLayoutFullScreen(ThemeManager.immersiveEnabled, theme.surface, theme.textPrimary,
      theme.surface, theme.textPrimary);
    let win: window.Window | null = WindowManager.getMainWindow();
    if (win != null) {
      try {
        win.setWindowBackgroundColor(theme.pageBg);
      } catch (err) {
        // 忽略：窗口未就绪
      }
    }
  }

  /** 按皮肤 id 定位皮肤定义（未找到返回 null） */
  private static findSkinDef(id: string): SkinDef | null {
    for (let i = 0; i < SKINS.length; i++) {
      if (SKINS[i].id === id) {
        return SKINS[i];
      }
    }
    return null;
  }
}
