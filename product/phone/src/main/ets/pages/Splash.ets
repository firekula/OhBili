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
import util from '@ohos.util';
import { WindowManager } from '@ohos/common';
import { ThemeUtil } from '@ohos/common';
import { ThemeManager } from '@ohos/common';
import { ApiManager } from '@ohos/common';
import { BLog } from '@ohos/common';
import { LoginHelper } from '@ohos/common';

storageInit();

@Entry
@Component
struct Splash {
  @StorageLink('appLogDebug') appLogDebug: string = '0';
  @StorageLink('appUuid') appUuid: string = 'undefined';

  aboutToAppear() {
    BLog.setDebug(this.appLogDebug == '1');

    if (this.appUuid == 'undefined') {
      this.appUuid = util.generateRandomUUID();
    }
    BLog.i("appUuid: " + this.appUuid);

    // 深浅色模式：应用持久化选择（跟随系统/浅色/深色），重解析主题色板后刷新状态栏配色
    let colorMode: string = AppStorage.get<string>('ohBiliColorMode') ?? ThemeUtil.MODE_FOLLOW_SYSTEM;
    ThemeUtil.applyColorMode(colorMode);
    ThemeManager.reResolve();
    AppStorage.SetOrCreate('ohBiliSplashVisible', true);
    WindowManager.setLayoutFullScreen(false, WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE,
      WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE);

    this.initTask();
    setTimeout(() => {
      router.replaceUrl({ url: "pages/Index" });
    }, 1000);
  }

  async initTask() {
    ApiManager.getInstance().requestRecommend(1, true);
    ApiManager.getInstance().requestPopular(1);
    // 异步校验并恢复登录态，不阻塞 1 秒跳转
    LoginHelper.validateAndRestoreLoginState().then((isValid: boolean) => {
      BLog.i("validateAndRestoreLoginState: " + isValid);
    });
    // 异步预取设备 Cookie（buvid3/buvid4，官方指纹接口），不阻塞跳转
    LoginHelper.ensureDeviceCookies().then(() => {
      BLog.i("ensureDeviceCookies done");
    });
  }

  onPageShow() {
    AppStorage.SetOrCreate('ohBiliSplashVisible', true);
    WindowManager.setLayoutFullScreen(false, WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE,
      WindowManager.COLOR_TRANSPARENT, WindowManager.COLOR_WHITE);
  }

  onPageHide() {
    AppStorage.SetOrCreate('ohBiliSplashVisible', false);
    ThemeUtil.applyThemeBars();
  }

  aboutToDisappear() {
    AppStorage.SetOrCreate('ohBiliSplashVisible', false);
    ThemeUtil.applyThemeBars();
  }

  build() {
    Column() {
      Image($r('app.media.bilibili'))
        .width('100%')
        .height('100%')
    }.width('100%').height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

function storageInit() {
  PersistentStorage.PersistProp('checkUpdates', '1');
  PersistentStorage.PersistProp('showDefaultKeyword', '1');
  PersistentStorage.PersistProp('showTopSearch', '1');

  PersistentStorage.PersistProp('openDanmu', '1');
  // 旧字号倍率键：仅保留声明供一次性迁移读取，解析/设置链路已改用 danmuFontPx
  PersistentStorage.PersistProp('danmuFontSize', '1.0X');
  PersistentStorage.PersistProp('danmuOpacity', '100%');
  // 弹幕绝对字号（vp，1-500）与渲染/显示区域偏好
  PersistentStorage.PersistProp('danmuFontPx', '25');
  PersistentStorage.PersistProp('danmuRenderStyle', '描边');
  PersistentStorage.PersistProp('danmuDisplayArea', '1/2屏');
  // 弹幕描边/投影的粗细（vp）与颜色（预设色名）
  PersistentStorage.PersistProp('danmuStrokeWidth', '2');
  PersistentStorage.PersistProp('danmuShadowRadius', '3');
  PersistentStorage.PersistProp('danmuStrokeColor', '自动');
  PersistentStorage.PersistProp('danmuShadowColor', '自动');
  // 弹幕字号倍率→绝对字号一次性迁移完成标志（防重复迁移）
  PersistentStorage.PersistProp('ohBiliDanmuMigrated', false);

  PersistentStorage.PersistProp('pagePlayOver', '1');
  PersistentStorage.PersistProp('videoQuality', '1080P');
  PersistentStorage.PersistProp('playSpeed', '1.0X');
  PersistentStorage.PersistProp('ohBiliMistouchGuard', '标准');
  // 播放器内选择的清晰度档位（qn，0=未指定走默认链路），跨启动记忆
  PersistentStorage.PersistProp('ohBiliPlayQn', 0);

  PersistentStorage.PersistProp('appLogDebug', '0');
  PersistentStorage.PersistProp('appUuid', 'undefined');

  // 深浅色模式（'跟随系统' | '浅色' | '深色'）
  PersistentStorage.PersistProp('ohBiliColorMode', '跟随系统');

  // 扫码登录相关持久化键
  PersistentStorage.PersistProp('isOhBiliLoggedIn', false);
  PersistentStorage.PersistProp('ohBiliSessdata', '');
  PersistentStorage.PersistProp('ohBiliBiliJct', '');
  PersistentStorage.PersistProp('ohBiliDedeUserId', '');
  PersistentStorage.PersistProp('ohBiliRefreshToken', '');
  PersistentStorage.PersistProp('ohBiliUname', '');
  PersistentStorage.PersistProp('ohBiliFace', '');

  // 设备 Cookie（对齐网页版：指纹接口获取 buvid3/buvid4）
  PersistentStorage.PersistProp('ohBiliBuvid3', '');
  PersistentStorage.PersistProp('ohBiliBuvid4', '');

  // 一次性迁移：旧字号倍率 danmuFontSize（'1.4X'）→ 绝对字号 danmuFontPx（35vp 量级），
  // 布尔键 ohBiliDanmuMigrated 防重（幂等：迁移后不再执行）
  if (!(AppStorage.get<boolean>('ohBiliDanmuMigrated') ?? false)) {
    let oldScale: string = AppStorage.get<string>('danmuFontSize') ?? '1.0X';
    let fontPx: string = AppStorage.get<string>('danmuFontPx') ?? '25';
    if (oldScale !== '1.0X' && fontPx === '25') {
      let scale: number = Number.parseFloat(oldScale);
      if (!isNaN(scale) && scale > 0) {
        AppStorage.setOrCreate('danmuFontPx', String(Math.round(scale * 25)));
      }
    }
    AppStorage.setOrCreate('ohBiliDanmuMigrated', true);
  }
}