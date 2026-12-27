import UIAbility from '@ohos.app.ability.UIAbility';
import hilog from '@ohos.hilog';
import window from '@ohos.window';
import { display } from '@kit.ArkUI';
import { Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { DownloadManager } from '@ohos/common';
import { ThemeUtil } from '@ohos/common';
import { ThemeManager } from '@ohos/common';
import { PlaylistController } from '@ohos/common';
import { ImageKnife, ImageKnifeDrawFactory } from '@ohos/imageknife'
import { CustomEngineKeyImpl } from './CustomEngineKeyImpl';
import { BLog } from '@ohos/common';
import connection from '@ohos.net.connection';
import bundleManager from '@ohos.bundle.bundleManager';

export default class PhoneAbility extends UIAbility {
  private netConn: connection.NetConnection;
  private statusWindow: window.Window | null = null;

  onCreate(want, launchParam) {
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onCreate');
    globalThis.appContext = this.context;
    globalThis.resourceMana = this.context.resourceManager;
    globalThis.ImageKnife = ImageKnife.with(this.context);
    // 占位进度色：onCreate 早于 palette load，用 brandSecondary 常量字面量（白名单），避免时序依赖
    globalThis.ImageKnife.setDefaultLifeCycle(ImageKnifeDrawFactory.createProgressLifeCycle("#23ade5", 0.5));
    globalThis.ImageKnife.setEngineKeyImpl(new CustomEngineKeyImpl());
  }

  onDestroy() {
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onDestroy');
    this.netConnUnregister();
  }

  onWindowStageCreate(windowStage: window.WindowStage) {
    // Main window is created, set main page for this ability
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    globalThis.windowStage = windowStage;
    this.bindStatusBarHeight(windowStage);
    globalThis.filesDir = this.context.filesDir;
    BLog.init(this.context.filesDir);
    // 离线缓存：启动恢复 index.json（DOWNLOADING 中断残留降级 FAILED）
    DownloadManager.getInstance().init(this.context);
    // 播放列表：启动恢复持久化播放模式（fire-and-forget）
    PlaylistController.getInstance().loadMode();
    AppStorage.SetOrCreate("netIsAvailable", true);
    this.netConnRegister();
    this.getAppBundleInfo();

    ThemeManager.load().then(() => {
      ThemeUtil.applyThemeBars();

      windowStage.loadContent('pages/Splash', (err, data) => {
        if (err.code) {
          hilog.error(0x0000, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err) ?? '');
          return;
        }
        hilog.info(0x0000, 'testTag', 'Succeeded in loading the content. Data: %{public}s', JSON.stringify(data) ?? '');
      });
    });
  }

  onWindowStageDestroy() {
    // Main window is destroyed, release UI related resources
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
    this.unbindStatusBarHeight();
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    // 跟随系统时，系统深浅色切换后重解析色板并刷新状态栏配色（页面颜色资源随配置自动切换）；
    // 回调时 context.config 可能尚未更新，深浅取值以回调参数为准；
    // colorMode 为 undefined 时（极端时序）不透传，避免被当作浅色
    if (newConfig.colorMode !== undefined) {
      ThemeManager.reResolve(newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } else {
      ThemeManager.reResolve();
    }
    // 启动页显示期间保持白色系统栏图标，不被颜色模式回调覆盖
    if (!(AppStorage.get<boolean>('ohBiliSplashVisible') ?? false)) {
      ThemeUtil.applyThemeBars();
    }
  }

  onForeground() {
    // Ability has brought to foreground
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onForeground');
    AppStorage.SetOrCreate('ohBiliAbilityBackground', false);
  }

  onBackground() {
    // Ability has back to background
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onBackground');
    AppStorage.SetOrCreate('ohBiliAbilityBackground', true);
  }

  private bindStatusBarHeight(windowStage: window.WindowStage): void {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      this.statusWindow = win;
      this.updateStatusBarHeight();
      win.on('windowSizeChange', () => {
        this.updateStatusBarHeight();
      });
      win.on('avoidAreaChange', () => {
        this.updateStatusBarHeight();
      });
    } catch (err) {
    }
  }

  private unbindStatusBarHeight(): void {
    if (this.statusWindow == null) {
      return;
    }
    try {
      this.statusWindow.off('windowSizeChange');
      this.statusWindow.off('avoidAreaChange');
    } catch (err) {
    }
    this.statusWindow = null;
  }

  private updateStatusBarHeight(): void {
    if (this.statusWindow == null) {
      return;
    }
    try {
      const avoid: window.AvoidArea = this.statusWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const px: number = avoid.topRect.height;
      const density: number = display.getDefaultDisplaySync().densityPixels;
      if (px <= 0 || density <= 0) {
        return;
      }
      const vp: number = px / density;
      const old: number | undefined = AppStorage.get<number>('ohBiliStatusBarHeightVp');
      if (old === undefined || Math.abs(old - vp) > 0.5) {
        AppStorage.setOrCreate('ohBiliStatusBarHeightVp', vp);
      }
    } catch (err) {
    }
  }

  netConnRegister() {
    let netCap = {
      bearerTypes: [connection.NetBearType.BEARER_CELLULAR,
      connection.NetBearType.BEARER_WIFI],
      networkCap: [connection.NetCap.NET_CAPABILITY_INTERNET],
    };
    let netSpec = {
      netCapabilities: netCap,
    };
    let timeout = 5 * 1000;
    this.netConn = connection.createNetConnection(netSpec, timeout);
    this.netConn.on('netAvailable', (data => {
      BLog.i("net is available, netId is " + data.netId);
      //this.netIsAvailable = true;
      AppStorage.SetOrCreate("netIsAvailable", true);
    }));
    this.netConn.on('netUnavailable', (data => {
      BLog.i("net is unavailable, data is " + JSON.stringify(data));
      //this.netIsAvailable = false;
      AppStorage.SetOrCreate("netIsAvailable", false);
    }));
    this.netConn.register((err, data) => { });
  }

  netConnUnregister() {
    this.netConn.unregister((err, data) => { });
  }

  getAppBundleInfo() {
    try {
      bundleManager.getBundleInfoForSelf(0).then(info => {
        BLog.i(`app info name: ${info.name}, versionName: ${info.versionName}`);
        AppStorage.SetOrCreate("appTargetVersion", info.targetVersion);
        AppStorage.SetOrCreate("appBundleName", info.name);
        AppStorage.SetOrCreate("appVersionName", info.versionName);
        AppStorage.SetOrCreate("appVendor", info.vendor);
      })
    } catch (err) {
      BLog.e(`getBundleInfo failed: ${err.message}`);
    }
  }
}
