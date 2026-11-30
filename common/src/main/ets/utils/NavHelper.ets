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

import router from '@ohos.router';
import deviceInfo from '@ohos.deviceInfo';
import { BusinessError } from '@ohos.base';
import { BLog } from './BLog';

/**
 * 设备门禁导航工具：UserSpace/Gallery 仅在 phone 注册路由，
 * common 组件在 tablet 等其他设备上调用时静默记录日志返回（行为与现状一致）。
 */
export class NavHelper {
  /**
   * 进入用户空间页（仅 phone 生效）
   * @param mid 用户 mid
   */
  static goUserSpace(mid: number): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goUserSpace skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/UserSpace', params: { mid: mid } }).catch((error: BusinessError) => {
      BLog.e("NavHelper goUserSpace err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入全屏图片预览页（仅 phone 生效）
   * @param urls 图片 URL 列表
   * @param index 初始展示的图片下标
   */
  static goGallery(urls: string[], index: number): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goGallery skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/Gallery', params: { urls: urls, index: index } }).catch((error: BusinessError) => {
      BLog.e("NavHelper goGallery err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入登录页（仅 phone 生效）
   */
  static goLogin(): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goLogin skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/Login' }).catch((error: BusinessError) => {
      BLog.e("NavHelper goLogin err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入历史记录页（仅 phone 生效）
   */
  static goHistory(): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goHistory skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/History' }).catch((error: BusinessError) => {
      BLog.e("NavHelper goHistory err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入我的收藏页（收藏夹列表，仅 phone 生效）
   */
  static goFavorite(): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goFavorite skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/Favorite' }).catch((error: BusinessError) => {
      BLog.e("NavHelper goFavorite err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入稍后再看页（仅 phone 生效）
   */
  static goWatchLater(): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goWatchLater skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/WatchLater' }).catch((error: BusinessError) => {
      BLog.e("NavHelper goWatchLater err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入离线缓存管理页（仅 phone 生效）
   */
  static goOfflineCache(): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goOfflineCache skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/OfflineCache' }).catch((error: BusinessError) => {
      BLog.e("NavHelper goOfflineCache err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入番剧详情页（仅 phone 生效）
   * @param seasonId 番剧 season_id
   * @param epId 预选集 ep_id（0=默认第一集）
   */
  static goBangumi(seasonId: number, epId: number): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goBangumi skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    if (seasonId == null || seasonId <= 0) {
      BLog.i("NavHelper goBangumi skip, invalid seasonId");
      return;
    }
    router.pushUrl({ url: 'pages/Bangumi', params: { seasonId: seasonId, epId: epId } })
      .catch((error: BusinessError) => {
        BLog.e("NavHelper goBangumi err=" + error.code + ", msg=" + error.message);
      });
  }

  /**
   * 进入消息中心页（仅 phone 生效）
   */
  static goMessage(): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goMessage skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/Message' }).catch((error: BusinessError) => {
      BLog.e("NavHelper goMessage err=" + error.code + ", msg=" + error.message);
    });
  }

  /**
   * 进入粉丝/关注列表页（仅 phone 生效）
   * @param mid 用户 mid
   * @param type 'fans'=粉丝列表 | 'follows'=关注列表
   */
  static goFollowList(mid: number, type: string): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goFollowList skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    router.pushUrl({ url: 'pages/FollowList', params: { mid: mid, type: type } })
      .catch((error: BusinessError) => {
        BLog.e("NavHelper goFollowList err=" + error.code + ", msg=" + error.message);
      });
  }

  /**
   * 进入私信会话页（仅 phone 生效）
   * @param mid 对方用户 mid
   * @param name 对方昵称（导航栏标题）
   */
  static goChat(mid: number, name: string): void {
    if (deviceInfo.deviceType !== 'phone') {
      BLog.i("NavHelper goChat skip, deviceType=" + deviceInfo.deviceType);
      return;
    }
    if (mid == null || mid <= 0) {
      BLog.i("NavHelper goChat skip, invalid mid");
      return;
    }
    router.pushUrl({ url: 'pages/Chat', params: { mid: mid, name: name } })
      .catch((error: BusinessError) => {
        BLog.e("NavHelper goChat err=" + error.code + ", msg=" + error.message);
      });
  }
}
