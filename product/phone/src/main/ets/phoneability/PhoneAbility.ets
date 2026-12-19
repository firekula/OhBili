import UIAbility from '@ohos.app.ability.UIAbility';
import hilog from '@ohos.hilog';
import window from '@ohos.window';
import { Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { WindowManager } from '@ohos/common';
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
  /** avoidAreaChange 监听回调（onWindowStageDestroy 注销用） */
  private avoidAreaCallback: ((options: window.AvoidAreaOptions) => void) | null = null;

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
    globalThis.filesDir = this.context.filesDir;
    BLog.init(this.context.filesDir);
    // 离线缓存：启动恢复 index.json（DOWNLOADING 中断残留降级 FAILED）
    DownloadManager.getInstance().init(this.context);
    // 播放列表：启动恢复持久化播放模式（fire-and-forget）
    PlaylistController.getInstance().loadMode();
    AppStorage.SetOrCreate("netIsAvailable", true);
    this.netConnRegister();
    this.getAppBundleInfo();
    // 沉浸式避让供给：先于 loadContent 写入，首帧即可正确避让
    this.setupImmersivePads();

    // phone 端全局常驻沉浸式：窗口布局全程 immersive，页面自避让（tablet 不开启）
    ThemeManager.setImmersiveEnabled(true);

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

  /**
   * 沉浸式避让供给：把状态栏与系统栏底部避让高度（vp）写入 AppStorage，
   * 页面以 @StorageProp 读取做 padding；监听 avoidAreaChange 实时更新
   * （零值保护：播放器全屏隐藏系统栏时避让区报 0，保留旧值防退出全屏闪跳）
   */
  private setupImmersivePads(): void {
    AppStorage.SetOrCreate('ohBiliStatusBarPad', px2vp(WindowManager.getStatusBarAvoidHeight()));
    AppStorage.SetOrCreate('ohBiliNavBarPad', px2vp(WindowManager.getSystemBottomAvoidHeight()));
    let win: window.Window | null = WindowManager.getMainWindow();
    if (win == null) {
      return;
    }
    this.avoidAreaCallback = (options: window.AvoidAreaOptions): void => {
      let top: number = px2vp(WindowManager.getStatusBarAvoidHeight());
      let bottom: number = px2vp(WindowManager.getSystemBottomAvoidHeight());
      let oldTop: number = AppStorage.get<number>('ohBiliStatusBarPad') ?? 0;
      let oldBottom: number = AppStorage.get<number>('ohBiliNavBarPad') ?? 0;
      // 零值保护：新值 0 且旧值 > 0（系统栏被播放器全屏隐藏）不写回
      if (top !== oldTop && (top > 0 || oldTop <= 0)) {
        AppStorage.SetOrCreate('ohBiliStatusBarPad', top);
      }
      if (bottom !== oldBottom && (bottom > 0 || oldBottom <= 0)) {
        AppStorage.SetOrCreate('ohBiliNavBarPad', bottom);
      }
    };
    try {
      win.on('avoidAreaChange', this.avoidAreaCallback);
    } catch (err) {
      BLog.e('PhoneAbility setupImmersivePads on failed: ' + JSON.stringify(err));
    }
  }

  onWindowStageDestroy() {
    // Main window is destroyed, release UI related resources
    hilog.info(0x0000, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
    let win: window.Window | null = WindowManager.getMainWindow();
    if (win != null && this.avoidAreaCallback != null) {
      try {
        win.off('avoidAreaChange', this.avoidAreaCallback);
      } catch (err) {
        BLog.e('PhoneAbility setupImmersivePads off failed: ' + JSON.stringify(err));
      }
      this.avoidAreaCallback = null;
    }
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
    ThemeUtil.applyThemeBars();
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
