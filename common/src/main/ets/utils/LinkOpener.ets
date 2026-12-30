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
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@ohos.base';
import { BLog } from './BLog';
import { NavHelper } from './NavHelper';
import { ApiManager } from '../network/ApiManager';
import { BaseVideo, EmptyBaseVideo } from '../model/response/Response';
import { ViewData } from '../model/response/ViewResponse';

/**
 * 富文本链接路由：B 站视频/个人主页应用内跳转，其余 http(s) 链接拉起系统浏览器。
 * 专栏/番剧/动态详情/av 链/短链当前无应用内页面或需额外解析接口，统一外链。
 */
export class LinkOpener {
  /**
   * 打开视频：先拉 view 详情构造完整 BaseVideo（服务端字段补齐 header/UP/统计），
   * 失败 toast 且不跳转——只推 bvid 会导致详情页标题/UP 卡片空白并以 mid=0 请求用户卡片。
   */
  static async openVideoBvid(bvid: string, ui: UIContext): Promise<void> {
    if (bvid == null || bvid.length === 0) {
      return;
    }
    let data: ViewData | null = null;
    try {
      data = await ApiManager.getInstance().requestVideoView(bvid);
    } catch (error) {
      let err: BusinessError = error as BusinessError;
      BLog.e('LinkOpener requestVideoView err=' + err.code + ', msg=' + err.message);
    }
    if (data == null) {
      ui.getPromptAction().showToast({ message: '视频信息获取失败' });
      return;
    }
    let video: BaseVideo = EmptyBaseVideo(bvid);
    video.title = data.title ?? '';
    video.pic = data.pic ?? '';
    video.desc = data.desc ?? '';
    video.duration = data.duration ?? 0;
    video.cid = data.cid ?? 0;
    video.aid = data.aid ?? 0;
    video.pubdate = data.pubdate ?? 0;
    if (data.owner != null) {
      video.owner = data.owner;
    }
    if (data.stat != null) {
      video.stat = data.stat;
    }
    router.pushUrl({ url: 'pages/Video', params: { vInfo: video } })
      .catch((err: BusinessError) => {
        BLog.e('LinkOpener openVideo err=' + err.code + ', msg=' + err.message);
      });
  }

  /** 打开富文本链接：视频 → 应用内；空间 → phone 应用内 / 其他设备外链；其余 http(s) → 外链 */
  static async open(url: string, ui: UIContext): Promise<void> {
    if (url == null || url.length === 0) {
      return;
    }
    let bvid: string = LinkOpener.parseVideoBvid(url);
    if (bvid !== '') {
      await LinkOpener.openVideoBvid(bvid, ui);
      return;
    }
    let mid: number = LinkOpener.parseSpaceMid(url);
    if (mid > 0) {
      if (deviceInfo.deviceType === 'phone') {
        NavHelper.goUserSpace(mid);
      } else {
        await LinkOpener.openExternal(url, ui);
      }
      return;
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      await LinkOpener.openExternal(url, ui);
      return;
    }
    BLog.w('LinkOpener ignored url: ' + url);
  }

  /** 进入用户空间：phone 应用内直达，其他设备打开网页空间页 */
  static async openUserSpace(mid: number, ui: UIContext): Promise<void> {
    if (mid <= 0) {
      return;
    }
    if (deviceInfo.deviceType === 'phone') {
      NavHelper.goUserSpace(mid);
      return;
    }
    await LinkOpener.openExternal('https://space.bilibili.com/' + mid, ui);
  }

  private static openExternal(url: string, ui: UIContext): Promise<void> {
    let ctx: common.UIAbilityContext | undefined = ui.getHostContext() as common.UIAbilityContext;
    if (ctx == undefined) {
      BLog.w('LinkOpener external skip, no host context');
      return Promise.resolve();
    }
    let opener: Promise<void> = Promise.resolve();
    try {
      opener = ctx.startAbility({ action: 'ohos.want.action.viewData', uri: url })
        .then(() => {
        })
        .catch((err: BusinessError) => {
          BLog.w('LinkOpener external err=' + err.code + ', msg=' + err.message);
        });
    } catch (error) {
      let err: BusinessError = error as BusinessError;
      BLog.w('LinkOpener external sync err=' + err.code + ', msg=' + err.message);
    }
    return opener;
  }

  /** 从 URL 提取 BV 号（bilibili.com/video/BV...） */
  private static parseVideoBvid(url: string): string {
    let key: string = 'bilibili.com/video/';
    let idx: number = url.indexOf(key);
    if (idx < 0) {
      return '';
    }
    let start: number = idx + key.length;
    let end: number = start;
    while (end < url.length) {
      let ch: string = url.charAt(end);
      let isDigit: boolean = ch >= '0' && ch <= '9';
      let isUpper: boolean = ch >= 'A' && ch <= 'Z';
      let isLower: boolean = ch >= 'a' && ch <= 'z';
      if (!isDigit && !isUpper && !isLower) {
        break;
      }
      end++;
    }
    let token: string = url.substring(start, end);
    if (token.startsWith('BV') && token.length > 2) {
      return token;
    }
    return '';
  }

  /** 从 URL 提取用户 mid（space.bilibili.com/{mid}） */
  private static parseSpaceMid(url: string): number {
    let key: string = 'space.bilibili.com/';
    let idx: number = url.indexOf(key);
    if (idx < 0) {
      return 0;
    }
    let start: number = idx + key.length;
    let end: number = start;
    while (end < url.length) {
      let ch: string = url.charAt(end);
      if (ch < '0' || ch > '9') {
        break;
      }
      end++;
    }
    if (end === start) {
      return 0;
    }
    let mid: number = Number(url.substring(start, end));
    return Number.isNaN(mid) ? 0 : mid;
  }
}
