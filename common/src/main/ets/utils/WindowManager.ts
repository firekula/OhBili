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

import window from '@ohos.window';
import deviceInfo from '@ohos.deviceInfo';

/**
 * 应用窗口工具
 */
export class WindowManager {
    static STATUS_BAR_HEIGHT = 36;

    /** 显式请求回竖屏的一次性标记：Player 在竖屏尺寸落定时消费，
     * 区分"退出按钮/返回键旋回竖屏"与"用户物理转回竖屏"（后者需保留传感器跟随） */
    private static explicitPortraitPending: boolean = false;

    static COLOR_WHITE = '#ffffff';
    static COLOR_BLACK = '#000000';
    static COLOR_TRANSPARENT = '#00000000';

    /**
     * 全屏，不显示导航栏、状态栏
     * @param windowStage
     */
    static setFullScreen(isFullScreen: boolean) {
        if (globalThis.windowStage != undefined) {
            // 1.获取应用主窗口
            globalThis.windowStage.getMainWindow((err, data) => {
                if (err.code) {
                    console.error('Failed to obtain the main window. Cause: ' + JSON.stringify(err));
                    return;
                }
                let windowClass = data;
                console.info('Succeeded in obtaining the main window. Data: ' + JSON.stringify(data));

                // 2.实现沉浸式效果。方式一：设置导航栏、状态栏不显示。
                let names = isFullScreen ? ['status', 'navigation'] : [];
                windowClass.setWindowSystemBarEnable(names, (err) => {
                    if (err.code) {
                        console.error('Failed to set the system bar to be visible. Cause:' + JSON.stringify(err));
                        return;
                    }
                    console.info('Succeeded in setting the system bar to be visible.');
                });
            })
        }
    }

    /**
     * 全屏，更改导航栏、状态栏配色
     * @param windowStage
     * @param sBarColor
     * @param sBarContentColor
     */
    static setLayoutFullScreen(isFullScreen: boolean, statusBarColor: string, statusBarContentColor: string, navigationBarColor: string, navigationBarContentColor: string) {
        if (globalThis.windowStage != undefined) {
            // 1.获取应用主窗口
            globalThis.windowStage.getMainWindow((err, data) => {
                if (err.code) {
                    console.error('Failed to obtain the main window. Cause: ' + JSON.stringify(err));
                    return;
                }
                let windowClass = data;
                console.info('Succeeded in obtaining the main window. Data: ' + JSON.stringify(data));

                // 2.实现沉浸式效果。方式二：设置窗口为全屏布局，配合设置导航栏、状态栏的透明度、背景/文字颜色及高亮图标等属性，与主窗口显示保持协调一致。
                // let isFullScreen = false;
                windowClass.setWindowLayoutFullScreen(isFullScreen, (err) => {
                    if (err.code) {
                        console.error('Failed to set the window layout to full-screen mode. Cause:' + JSON.stringify(err));
                        return;
                    }
                    console.info('Succeeded in setting the window layout to full-screen mode.');
                });
                let sysBarProps = {
                    statusBarColor: statusBarColor,
                    statusBarContentColor: statusBarContentColor, // API8+
                    navigationBarColor: navigationBarColor,
                    navigationBarContentColor: navigationBarContentColor // API8+
                };
                windowClass.setWindowSystemBarProperties(sysBarProps, (err) => {
                    if (err.code) {
                        console.error('Failed to set the system bar properties. Cause: ' + JSON.stringify(err));
                        return;
                    }
                    console.info('Succeeded in setting the system bar properties.');
                });
            })
        }
    }

    /**
     * 视频页方向策略（仅 phone 生效）：
     * 竖屏视频固定竖屏（传感器不驱动；手动全屏仍是竖屏样式）＞ 锁定冻结当前方向 ＞
     * 手动按钮进入的横屏全屏跟随横向（反向横屏可跟，不掉回竖屏）＞ 其余跟随系统判定方向
     * （AUTO_ROTATION_UNSPECIFIED：通常排除反向竖屏，且受控制中心旋转开关控制）
     */
    static applyVideoRotationPolicy(portraitVideo: boolean, fullscreen: boolean,
                                    byManual: boolean, locked: boolean): void {
        if (deviceInfo.deviceType !== 'phone') {
            return;
        }
        if (portraitVideo) {
            WindowManager.changeWindowDirection(window.Orientation.PORTRAIT);
            return;
        }
        if (locked) {
            WindowManager.changeWindowDirection(window.Orientation.LOCKED);
            return;
        }
        if (fullscreen && byManual) {
            WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED);
            return;
        }
        WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_UNSPECIFIED);
    }

    /** 启用传感器跟随（系统判定方向集合，排除反向竖屏；尊重控制中心旋转开关） */
    static enableSensorRotation(): void {
        WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_UNSPECIFIED);
    }

    /** 消费显式回竖屏标记：true 表示本次竖屏尺寸变化来自退出按钮/返回键的主动旋转 */
    static consumeExplicitPortrait(): boolean {
        let pending: boolean = WindowManager.explicitPortraitPending;
        WindowManager.explicitPortraitPending = false;
        return pending;
    }

    static changeWindowDirection(orientation: window.Orientation) {
        if (globalThis.windowStage != undefined) {
            globalThis.windowStage.getMainWindow((err, data) => {
                if (err.code) {
                    console.error('IjkPlayer changeWindowDirection Failed to change the window: ' + JSON.stringify(err))
                    return
                }
                data.setPreferredOrientation(orientation);
            })
        }
    }

    /**
     * 获取应用主窗口（同步）：windowStage 未就绪或获取失败时返回 null
     */
    static getMainWindow(): window.Window | null {
        if (globalThis.windowStage != undefined) {
            try {
                return globalThis.windowStage.getMainWindowSync();
            } catch (err) {
                console.error('WindowManager getMainWindow failed: ' + JSON.stringify(err));
                return null;
            }
        }
        return null;
    }

    /**
     * 状态栏避让高度（px）：沉浸式全屏布局下，内容需要向下避让的系统区高度
     */
    static getStatusBarAvoidHeight(): number {
        let win = WindowManager.getMainWindow();
        if (win != null) {
            try {
                let avoid = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
                return avoid.topRect.height;
            } catch (err) {
                console.error('WindowManager getStatusBarAvoidHeight failed: ' + JSON.stringify(err));
            }
        }
        return 0;
    }

    /**
     * 导航条（手势指示条）避让高度（px）：沉浸式全屏布局下，内容需要向上避让的系统区高度
     */
    static getNavBarAvoidHeight(): number {
        let win = WindowManager.getMainWindow();
        if (win != null) {
            try {
                let avoid = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
                return avoid.bottomRect.height;
            } catch (err) {
                console.error('WindowManager getNavBarAvoidHeight failed: ' + JSON.stringify(err));
            }
        }
        return 0;
    }

    /**
     * 系统栏底部避让高度（px）：三键导航时导航栏归属 TYPE_SYSTEM、手势导航时
     * 指示条归属 TYPE_NAVIGATION_INDICATOR，取两者底部较大值保证两种模式都正确避让
     */
    static getSystemBottomAvoidHeight(): number {
        let win = WindowManager.getMainWindow();
        if (win != null) {
            try {
                let sys = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
                let indicator = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
                return Math.max(sys.bottomRect.height, indicator.bottomRect.height);
            } catch (err) {
                console.error('WindowManager getSystemBottomAvoidHeight failed: ' + JSON.stringify(err));
            }
        }
        return 0;
    }

    /**
     * 挖孔/刘海左右避让宽度（px）：横屏时挖孔位于左右长边，取两侧避让区较大值；
     * 全屏交互元素（锁定按钮/控制栏）避让挖孔用
     */
    static getCutoutSideAvoidWidth(): number {
        let win = WindowManager.getMainWindow();
        if (win != null) {
            try {
                let avoid = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
                return Math.max(avoid.leftRect.width, avoid.rightRect.width);
            } catch (err) {
                console.error('WindowManager getCutoutSideAvoidWidth failed: ' + JSON.stringify(err));
            }
        }
        return 0;
    }

    /**
     * 挖孔/刘海顶部避让高度（px）：竖屏全屏（B站样式）时顶部控制栏避让挖孔用
     */
    static getCutoutTopAvoidHeight(): number {
        let win = WindowManager.getMainWindow();
        if (win != null) {
            try {
                let avoid = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
                return avoid.topRect.height;
            } catch (err) {
                console.error('WindowManager getCutoutTopAvoidHeight failed: ' + JSON.stringify(err));
            }
        }
        return 0;
    }

    /**
     * 旋转窗口回竖屏（退出横屏全屏）：布局恢复由 windowSizeChange 回调跟随，
     * 不在旋转前预先改布局（setPreferredOrientation 存在延迟，先改布局会造成割裂动画）
     */
    static rotateWindowPortrait(): void {
        WindowManager.explicitPortraitPending = true;
        WindowManager.changeWindowDirection(window.Orientation.PORTRAIT);
    }

    /**
     * 锁定窗口为竖屏（进入视频页时防止传感器旋转）
     */
    static lockPortrait(): void {
        WindowManager.rotateWindowPortrait();
    }

    /**
     * 启用跟随系统自动旋转（受控旋转：尊重系统自动旋转开关）：
     * 视频页进入时使用，传感器转屏后由 windowSizeChange 自动进/退全屏
     */
    static enableAutoRotation(): void {
        WindowManager.changeWindowDirection(window.Orientation.AUTO_ROTATION_RESTRICTED);
    }

    /**
     * 获取当前窗口亮度（0.0-1.0），主窗口不可用或读取失败返回 -1
     */
    static getWindowBrightness(): number {
        let win = WindowManager.getMainWindow();
        if (win != null) {
            try {
                let v: number = win.getWindowProperties().brightness;
                if (v != null && v >= 0) {
                    return Math.min(v, 1.0);
                }
            } catch (err) {
                console.error('WindowManager getWindowBrightness failed: ' + JSON.stringify(err));
            }
        }
        return -1;
    }

    /**
     * 设置窗口亮度（0.0-1.0，超出范围截断）
     */
    static setWindowBrightness(brightness: number): void {
        let win = WindowManager.getMainWindow();
        if (win == null) {
            return;
        }
        let v: number = brightness;
        if (v < 0.0) {
            v = 0.0;
        } else if (v > 1.0) {
            v = 1.0;
        }
        try {
            win.setWindowBrightness(v);
        } catch (err) {
            console.error('WindowManager setWindowBrightness failed: ' + JSON.stringify(err));
        }
    }
}