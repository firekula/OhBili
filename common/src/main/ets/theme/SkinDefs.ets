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

/** 皮肤取值：25 个语义色 token（snake_case token → camelCase 字段一一对应） */
export class SkinValues {
  public pageBg: string = '';
  public surface: string = '';
  public surfaceSoft: string = '';
  public surfaceElevated: string = '';
  public textPrimary: string = '';
  public textMid: string = '';
  public textSecondary: string = '';
  public textTertiary: string = '';
  public textFaint: string = '';
  public tabInactive: string = '';
  public divider: string = '';
  public border: string = '';
  public iconSecondary: string = '';
  public placeholder: string = '';
  public brandPrimary: string = '';
  public brandPrimarySoft: string = '';
  public onBrand: string = '';
  public brandSecondary: string = '';
  public success: string = '';
  public danger: string = '';
  public warning: string = '';
  public badgePremium: string = '';
  public mask: string = '';
  public playerBg: string = '';
  public playerControlBg: string = '';
}

/** 皮肤定义：id + 名称 + 深/浅两套取值（浅色缺失的皮肤以 light 持有回落值） */
export class SkinDef {
  public id: string = '';
  public name: string = '';
  public light: SkinValues = new SkinValues();
  public dark: SkinValues = new SkinValues();
}

const BILIBILI_LIGHT: SkinValues = {
  pageBg: '#F3F4F6',
  surface: '#FFFFFF',
  // 浅灰层与 pageBg 拉开亮度差：搜索框、次级卡片边界不再需要凑近才看得出
  surfaceSoft: '#E4E7EB',
  surfaceElevated: '#FFFFFF',
  textPrimary: '#333333',
  textMid: '#666666',
  textSecondary: '#888888',
  textTertiary: '#999999',
  textFaint: '#AAAAAA',
  tabInactive: '#6B6B6B',
  divider: '#EEEEEE',
  border: '#C4C9D1',
  iconSecondary: '#CCCCCC',
  placeholder: '#BBBBBB',
  brandPrimary: '#FB7299',
  brandPrimarySoft: '#FDEBF1',
  onBrand: '#FFFFFF',
  brandSecondary: '#23ADE5',
  success: '#2AC864',
  danger: '#F25D57',
  warning: '#FF9F43',
  badgePremium: '#F6BA47',
  mask: '#66000000',
  playerBg: '#000000',
  playerControlBg: '#66000000'
};

const BILIBILI_DARK: SkinValues = {
  pageBg: '#121212',
  surface: '#1E1E1E',
  surfaceSoft: '#2A2A2A',
  surfaceElevated: '#262626',
  textPrimary: '#E6E6E6',
  textMid: '#C2C2C2',
  textSecondary: '#A6A6A6',
  textTertiary: '#8E8E8E',
  textFaint: '#787878',
  tabInactive: '#8F8F8F',
  divider: '#333333',
  border: '#3A3A3A',
  iconSecondary: '#6E6E6E',
  placeholder: '#5A5A5A',
  brandPrimary: '#FB7299',
  brandPrimarySoft: '#3A2A31',
  onBrand: '#FFFFFF',
  brandSecondary: '#23ADE5',
  success: '#2AC864',
  danger: '#E85D6A',
  warning: '#FF9F43',
  badgePremium: '#F6BA47',
  mask: '#99000000',
  playerBg: '#000000',
  playerControlBg: '#66000000'
};

const DEEPBLUE_LIGHT: SkinValues = {
  pageBg: '#F0F4F8',
  surface: '#FFFFFF',
  // 与 B站粉浅色同理：拉开浅灰层与页面底的亮度差
  surfaceSoft: '#DCE6F0',
  surfaceElevated: '#FFFFFF',
  textPrimary: '#2A3540',
  textMid: '#51606E',
  textSecondary: '#71808E',
  textTertiary: '#82909E',
  textFaint: '#93A1AF',
  tabInactive: '#75828E',
  divider: '#E3E9F0',
  border: '#B5C3D2',
  iconSecondary: '#BFC9D3',
  placeholder: '#ACB8C4',
  brandPrimary: '#23ADE5',
  brandPrimarySoft: '#E3F2FB',
  onBrand: '#FFFFFF',
  brandSecondary: '#FB7299',
  success: '#2AC864',
  danger: '#F25D57',
  warning: '#FF9F43',
  badgePremium: '#F6BA47',
  mask: '#66000000',
  playerBg: '#000000',
  playerControlBg: '#66000000'
};

const DEEPBLUE_DARK: SkinValues = {
  pageBg: '#0C1A26',
  surface: '#12232F',
  surfaceSoft: '#1A2E3D',
  surfaceElevated: '#1C3245',
  textPrimary: '#E2EAF2',
  textMid: '#B9C6D2',
  textSecondary: '#94A5B4',
  textTertiary: '#7E92A4',
  textFaint: '#68809A',
  tabInactive: '#8FA0B0',
  divider: '#1E3446',
  border: '#24405A',
  iconSecondary: '#5A7288',
  placeholder: '#4E6680',
  brandPrimary: '#38B6FF',
  brandPrimarySoft: '#12293A',
  onBrand: '#06263A',
  brandSecondary: '#FB7299',
  success: '#3BC96E',
  danger: '#E85D6A',
  warning: '#FF9F43',
  badgePremium: '#F6BA47',
  mask: '#99000000',
  playerBg: '#000000',
  playerControlBg: '#66000000'
};

const AMOLED_DARK: SkinValues = {
  pageBg: '#000000',
  surface: '#0A0A0A',
  surfaceSoft: '#141414',
  surfaceElevated: '#0F0F0F',
  textPrimary: '#E8E8E8',
  textMid: '#C6C6C6',
  textSecondary: '#A8A8A8',
  textTertiary: '#909090',
  textFaint: '#808080',
  tabInactive: '#8C8C8C',
  divider: '#1C1C1C',
  border: '#262626',
  iconSecondary: '#666666',
  placeholder: '#5A5A5A',
  brandPrimary: '#FB7299',
  brandPrimarySoft: '#2A1A21',
  onBrand: '#FFFFFF',
  brandSecondary: '#23ADE5',
  success: '#2AC864',
  danger: '#E85D6A',
  warning: '#FF9F43',
  badgePremium: '#F6BA47',
  mask: '#99000000',
  playerBg: '#000000',
  playerControlBg: '#66000000'
};

const BILIBILI: SkinDef = {
  id: 'bilibili',
  name: 'B站粉',
  light: BILIBILI_LIGHT,
  dark: BILIBILI_DARK
};

const DEEPBLUE: SkinDef = {
  id: 'deepblue',
  name: '深海蓝',
  light: DEEPBLUE_LIGHT,
  dark: DEEPBLUE_DARK
};

/** AMOLED 纯黑：浅色模式回落 B站粉浅色（设置项标注「深色」） */
const AMOLED: SkinDef = {
  id: 'amoled',
  name: 'AMOLED 纯黑',
  light: BILIBILI_LIGHT,
  dark: AMOLED_DARK
};

/** 默认皮肤 id */
export const DEFAULT_SKIN_ID: string = 'bilibili';

/** 全部皮肤定义（含默认皮肤） */
export const SKINS: SkinDef[] = [BILIBILI, DEEPBLUE, AMOLED];
