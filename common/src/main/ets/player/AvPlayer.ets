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

import { IPlayer } from './IPlayer';
import { IPlayStatus } from './IPlayStatus';
import media from '@ohos.multimedia.media';
import fs from '@ohos.file.fs';
import { BusinessError } from '@ohos.base';
import { audio } from '@kit.AudioKit';
import { StringUtil } from '../utils/StringUtil';

let xcSeq: number = 0;

export class AvPlayer extends IPlayer {
    xController: XComponentController = new XComponentController()
    private avPlayer: any;
    private count: number = 0;
    private surfaceId: string; // surfaceID用于播放画面显示
    private isSeek: boolean = true; // 用于区分模式是否支持seek操作
    /** 本地播放文件句柄（fdSrc 播放期间需保持打开，切换数据源时关闭上一个） */
    private localFd: number = -1;
    /** 已释放标记：release 后所有异步回调（prepare/seekDone 等）一律不再起播 */
    private isReleased: boolean = false;
    /** initPlay 重建序号：并发重建时旧 createAVPlayer 结果不得覆盖新实例 */
    private initSeq: number = 0;
    /** prepared 后是否自动起播（页面隐藏时置 false，防止被覆盖时自动出声） */
    private autoPlay: boolean = true;
    /** 是否处于系统音频焦点强制暂停中（来电/闹钟等）：仅此状态下收到 RESUME 才自动续播 */
    private audioInterrupted: boolean = false;
    /** 播放实例标识（多视频页叠栈时保证 XComponent id 唯一） */
    private myId: string = "xcomponent_" + (xcSeq++);
    /** 本实例的 playId（原为空实现导致上层 bvid==getPlayId() 恒 false，离开页面从不停止播放） */
    private playId: string = "";
    private updateProgressTimer: number = -1;
    /** 清晰度切换中：reset→idle 时不 release，改设新数据源 */
    private isSwitchingSource: boolean = false;
    /** 待切换的数据源（reset→idle 回调后应用） */
    private pendingSourceUrl: string = "";
    private pendingSourceHeaders: Map<string, string> | null = null;
    /** 待切换数据源的 ABR 起播档位提示（setDataSource 状态守卫挂起时随 pending 透传） */
    private pendingSourceStrategy: media.PlaybackStrategy | null = null;

    public initPlay(context: object): Promise<void> {
        this.xController.setXComponentSurfaceSize({surfaceWidth:1920,surfaceHeight:1080});
        this.surfaceId = this.xController.getXComponentSurfaceId();
        // 重建前彻底释放旧实例：看门狗超时回退时旧 DASH 实例可能仍存活于
        // initialized/preparing，不释放就覆盖 this.avPlayer 会泄漏实例，
        // 且旧实例迟到回调会 reset/接管新实例（身份守卫兜底，这里先掐断来源）
        this.disposeCurrentPlayer();
        this.isReleased = false;
        let seq: number = ++this.initSeq;
        let thisClass = this;
        var promise = new Promise<void>(function (resolve, reject) {
            media.createAVPlayer().then(player => {
                if (thisClass.isReleased || seq !== thisClass.initSeq) {
                    // 页面已销毁或本次创建已被更新的 initPlay 取代：释放新建实例，
                    // 避免起播出"幽灵"声音/旧实例覆盖新实例
                    player.release();
                    resolve();
                    return;
                }
                thisClass.avPlayer = player;
                thisClass.setAVPlayerCallback();
                resolve();
            }).catch((err: BusinessError) => {
                // 创建实例失败曾致 Promise 永挂：起播链路无限等待（看门狗除外无其他兜底）
                console.error(`AvPlayer createAVPlayer failed, code is ${err.code}, message is ${err.message}`);
                reject(err);
            });
        });
        return promise;
    }

    /**
     * 释放当前实例并摘除身份（initPlay 重建前调用）：
     * 先置空 this.avPlayer，回调身份守卫即丢弃旧实例所有迟到事件；
     * 再按状态释放旧实例，避免泄漏与重复起播。
     */
    private disposeCurrentPlayer(): void {
        this.pendingSourceUrl = '';
        this.pendingSourceHeaders = null;
        this.pendingSourceStrategy = null;
        this.isSwitchingSource = false;
        this.audioInterrupted = false;
        this.stopProgressTask();
        let old: media.AVPlayer | null = this.avPlayer;
        this.avPlayer = null;
        if (old != null) {
            try {
                if (old.state !== 'released') {
                    old.release();
                }
            } catch (error) {
                console.warn(`AvPlayer dispose old instance failed: ${JSON.stringify(error)}`);
            }
        }
        this.closeLocalFile();
    }

    public controller(): XComponentController {
        return this.xController;
    }

    public libraryName(): string {
        return null;
    }

    public id(): string {
        return this.myId;
    }

    public setDataSource(url: string, headers?:Map<string,string>, strategy?: media.PlaybackStrategy) {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        this.audioInterrupted = false;
        let state: string = this.avPlayer.state;
        if (state === 'released') {
            // 实例已释放（idle 分支自动 release 过），不可恢复
            console.warn('AvPlayer setDataSource skipped, player already released');
            return;
        }
        if (state !== 'idle') {
            // 非法状态直设源会 5400102（同步 throw 可致 unhandled rejection 白屏；异步 error 会释放实例）：
            // 复用 switchSource 的 reset 交换机制——挂起 pending，reset 回 idle 后由 stateChange 回调重设
            this.pendingSourceUrl = url;
            this.pendingSourceHeaders = headers ?? null;
            this.pendingSourceStrategy = strategy ?? null;
            this.isSwitchingSource = true;
            this.stopProgressTask();
            this.avPlayer.reset();
            return;
        }
        this.isSeek = false;
        this.applySource(url, headers, strategy);
    }

    /**
     * 播放中切换数据源（清晰度切换）：复用播放器实例，
     * reset 回到 idle 后设新源重新 prepare，由上层在 prepared 后 seek 续播。
     */
    public switchSource(url: string, headers?: Map<string, string>): void {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        this.audioInterrupted = false;
        let state: string = this.avPlayer.state;
        if (state === 'idle') {
            this.isSeek = false;
            this.applySource(url, headers);
            return;
        }
        this.pendingSourceUrl = url;
        this.pendingSourceHeaders = headers ?? null;
        this.isSwitchingSource = true;
        this.stopProgressTask();
        this.avPlayer.reset();
    }

    /** 实际设置数据源（本地 fdSrc / 带头 MediaSource / 直连 url）；strategy 存在时作为 ABR 起播档位提示传入 */
    private applySource(url: string, headers?: Map<string, string>, strategy?: media.PlaybackStrategy): void {
        console.info('AvPlayer applySource state=' + (this.avPlayer != null ? this.avPlayer.state : 'n/a')
            + ' hasStrategy=' + (strategy !== undefined && strategy !== null)
            + ' url=' + url.substring(0, 90));
        if (url.startsWith('/')) {
            // 本地文件：fs.open 取 fd 走 fdSrc 播放（AVPlayer.url 不支持沙箱绝对路径）
            this.openLocalFile(url);
            return;
        }
        if (headers !== undefined && headers !== null && headers.size > 0) {
            // 系统播放器默认 HTTP 请求不携带自定义头，B站 CDN 校验 User-Agent/Referer，
            // 直接赋值 url 会得到 403（content-type: text/html 错误页 → 5400106）。
            // 须通过 MediaSource 携带自定义请求头（API 12+）。
            let headerRecord: Record<string, string> = {};
            headers.forEach((value: string, key: string) => {
                if (key !== 'Connection') {
                    headerRecord[key] = value;
                }
            });
            let mediaSource: media.MediaSource = media.createMediaSourceWithUrl(url, headerRecord);
            // 部分 ROM 单参 setMediaSource() 返回 undefined（非 Promise）甚至同步 throw，
            // 直接 .catch 会抛 TypeError（BUG A），两条路径都要防御
            let result: Promise<void> | undefined = undefined;
            try {
                result = strategy !== undefined && strategy !== null
                    ? this.avPlayer.setMediaSource(mediaSource, strategy)
                    : this.avPlayer.setMediaSource(mediaSource);
            } catch (err) {
                console.error(`AvPlayer setMediaSource threw sync: ${err}`);
            }
            if (result !== undefined && result !== null) {
                result.catch((error: BusinessError) => {
                    console.error(`setMediaSource failed, code is ${error.code}, message is ${error.message}`);
                    this.avPlayer.url = url;
                });
            }
        } else {
            this.avPlayer.url = url;
        }
    }

    /**
     * 打开本地文件以 fdSrc 方式播放
     */
    private openLocalFile(path: string): void {
        this.closeLocalFile();
        try {
            let file: fs.File = fs.openSync(path, fs.OpenMode.READ_ONLY);
            this.localFd = file.fd;
            this.avPlayer.fdSrc = { fd: file.fd };
        } catch (error) {
            console.error(`AvPlayer openLocalFile failed, path: ${path}, error: ${JSON.stringify(error)}`);
        }
    }

    /**
     * 关闭上一次本地播放的文件句柄（fdSrc 播放期间须保持打开）
     */
    private closeLocalFile(): void {
        if (this.localFd >= 0) {
            try {
                fs.closeSync(this.localFd);
            } catch (error) {
                console.warn(`AvPlayer closeLocalFile failed: ${JSON.stringify(error)}`);
            }
            this.localFd = -1;
        }
    }

    public play() {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        // 显式起播（用户/上层）：清除打断续播标记，迟到的 RESUME 不得再次起播
        this.audioInterrupted = false;
        this.avPlayer.play();
    }

    public pause() {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        // 显式暂停（用户操作/页面隐藏）：清除打断续播标记，占用解除后不再自动继续
        this.audioInterrupted = false;
        if (this.avPlayer.state === 'playing') {
            this.avPlayer.pause();
        }
    }

    public stop() {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        this.audioInterrupted = false;
        this.avPlayer.stop();
    }

    public release(): void {
        if (this.isReleased) {
            return;
        }
        this.isReleased = true;
        this.audioInterrupted = false;
        this.stopProgressTask();
        this.closeLocalFile();
        try {
            if (this.avPlayer) {
                this.avPlayer.release();
            }
        } catch (error) {
            console.warn(`AvPlayer release failed: ${JSON.stringify(error)}`);
        }
    }

    public setAutoPlay(auto: boolean): void {
        this.autoPlay = auto;
        if (!auto) {
            // 页面隐藏/退出：放弃打断续播意图，隐藏页不得在占用解除后自行出声
            this.audioInterrupted = false;
        }
    }

    public seekTo(value: number) {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        this.avPlayer.seek(value);
    }

    // 将 XComponent 的 surface 缓冲区调整为视频实际宽高比，避免非 16:9 视频拉伸
    private updateSurfaceSize(videoWidth: number, videoHeight: number): void {
        if (videoWidth <= 0 || videoHeight <= 0) {
            return;
        }
        let targetWidth: number = videoWidth;
        let targetHeight: number = videoHeight;
        let maxDim: number = Math.max(targetWidth, targetHeight);
        if (maxDim > 1920) {
            let scale: number = 1920 / maxDim;
            targetWidth = Math.round(targetWidth * scale);
            targetHeight = Math.round(targetHeight * scale);
        }
        this.xController.setXComponentSurfaceSize({surfaceWidth: targetWidth, surfaceHeight: targetHeight});
    }

    public setScreenOn(on: boolean) {
    }

    public getDuration(): number {
        if (this.isReleased || !this.avPlayer) {
            return 0;
        }
        return this.avPlayer.duration;
    }

    public getCurrentTime(): number {
        if (this.isReleased || !this.avPlayer) {
            return 0;
        }
        let state: string = this.avPlayer.state;
        if (state === 'idle' || state === 'initialized' || state === 'released') {
            return 0;
        }
        let time: number = this.avPlayer.currentTime;
        return time > 0 ? time : 0;
    }

    public setSpeed(speed: number): void {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        let state: string = this.avPlayer.state;
        if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
            // 未就绪：由上层在 prepared 后重新下发
            return;
        }
        // AVPlayer 仅支持 0.75/1.0/1.25/1.75/2.0 五档，就近吸附
        let playbackSpeed: media.PlaybackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
        if (speed < 0.875) {
            playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_0_75_X;
        } else if (speed < 1.125) {
            playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
        } else if (speed < 1.5) {
            playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_25_X;
        } else if (speed < 1.875) {
            playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_75_X;
        } else {
            playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
        }
        try {
            this.avPlayer.speed = playbackSpeed;
        } catch (error) {
            console.warn(`AvPlayer setSpeed failed: ${JSON.stringify(error)}`);
        }
    }

    public setLoop(loop: boolean): void {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        try {
            this.avPlayer.loop = loop;
        } catch (error) {
            console.warn(`AvPlayer setLoop failed: ${JSON.stringify(error)}`);
        }
    }

    public setVolume(volume: number): void {
        if (this.isReleased || !this.avPlayer) {
            return;
        }
        let v: number = volume;
        if (v < 0.0) {
            v = 0.0;
        } else if (v > 1.0) {
            v = 1.0;
        }
        try {
            this.avPlayer.setVolume(v);
        } catch (error) {
            console.warn(`AvPlayer setVolume failed: ${JSON.stringify(error)}`);
        }
    }

    public getVolume(): number {
        if (this.isReleased || !this.avPlayer) {
            return 1.0;
        }
        try {
            let v: number = this.avPlayer.volume;
            if (v == null || isNaN(v) || v < 0.0) {
                return 1.0;
            }
            return Math.min(v, 1.0);
        } catch (error) {
            return 1.0;
        }
    }

    public setPlayId(playId: string) {
        this.playId = playId;
    }

    public getPlayId(): string {
        return this.playId;
    }

    // 注册avplayer回调函数
    private setAVPlayerCallback() {
        // 实例身份快照：重建后旧实例的迟到回调一律丢弃，不得操作新实例
        let player: media.AVPlayer = this.avPlayer;
        // 缓冲事件回调：START/END/PERCENT/CACHED_DURATION 透传上层（缓冲胶囊与进度条缓冲轨道）
        this.avPlayer.on('bufferingUpdate', (infoType: media.BufferingInfoType, value: number) => {
            if (this.isReleased || this.avPlayer !== player || this.mOnBufferingUpdateCallback == undefined) {
                return;
            }
            this.mOnBufferingUpdateCallback.onBufferingUpdate(infoType as number, value);
        })
        // seek操作结果回调函数
        this.avPlayer.on('seekDone', (seekDoneTime) => {
            console.info(`AVPlayer seek succeeded, seek time is ${seekDoneTime}`);
            // 页面已销毁/隐藏或实例已被重建时不再自动恢复播放，防止"幽灵"起播与接管新实例
            if (this.isReleased || this.avPlayer !== player || !this.autoPlay) {
                return;
            }
            this.avPlayer.play();
        })
        // error回调监听函数,当avPlayer在操作过程中出现错误时调用reset接口触发重置流程
        this.avPlayer.on('error', (err) => {
            console.error(`Invoke avPlayer failed, code is ${err.code}, message is ${err.message}`);
            if (this.isReleased || this.avPlayer !== player) {
                // 已释放/已被重建取代的旧实例：迟到 error 不得重置新实例
                return;
            }
            this.updateState(IPlayStatus.ERROR);
            this.avPlayer.reset(); // 调用reset重置资源，触发idle状态
        })
        // 音频焦点中断（来电/闹钟/其他媒体抢占）：FORCE 型操作已由系统执行，应用只需同步状态；
        // RESUME 为 SHARE 型，必须由应用自行调用 play() 续播——不监听会停在暂停态（占用解除不自动继续）
        this.avPlayer.on('audioInterrupt', (info: audio.InterruptEvent) => {
            if (this.isReleased || this.avPlayer !== player) {
                return;
            }
            console.info(`AVPlayer audioInterrupt force=${info.forceType} hint=${info.hintType}`);
            // 默认策略下 RESUME 为 SHARE 型；按 hint 判断以兼容个别设备的上报差异
            if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME) {
                if (!this.audioInterrupted) {
                    // 打断期间用户已手动暂停/切源/页面隐藏：尊重用户意图，不续播
                    return;
                }
                this.audioInterrupted = false;
                if (!this.autoPlay || this.avPlayer.state !== 'paused') {
                    return;
                }
                console.info('AVPlayer audioInterrupt RESUME, resume playback');
                this.avPlayer.play();
                return;
            }
            if (info.forceType === audio.InterruptForceType.INTERRUPT_FORCE) {
                if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
                    // 临时失去焦点（系统已暂停）：标记等待 RESUME
                    this.audioInterrupted = true;
                } else if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
                    // 永久失去焦点：后续不再有 RESUME，不自动续播
                    this.audioInterrupted = false;
                }
                // DUCK/UNDUCK 音量由系统调节，无需处理
            }
        });
        // 状态机变化回调函数
        this.avPlayer.on('stateChange', async (state, reason) => {
            if (this.avPlayer !== player) {
                // 旧实例迟到状态事件：实例身份已不属于当前播放器，全部忽略
                return;
            }
            switch (state) {
                case 'idle': // 成功调用reset接口后触发该状态机上报
                    console.info('AVPlayer state idle called.');
                    if (this.isSwitchingSource) {
                        // 清晰度切换：复用实例重设数据源，不销毁
                        this.isSwitchingSource = false;
                        this.isSeek = false;
                        this.applySource(this.pendingSourceUrl, this.pendingSourceHeaders ?? undefined,
                            this.pendingSourceStrategy ?? undefined);
                        this.pendingSourceUrl = '';
                        this.pendingSourceHeaders = null;
                        this.pendingSourceStrategy = null;
                        break;
                    }
                    this.avPlayer.release(); // 调用release接口销毁实例对象
                    break;
                case 'initialized': // avplayer 设置播放源后触发该状态上报
                    console.info('AVPlayerstate initialized called.');
                    if (this.isReleased) {
                        // 页面已销毁：不再 prepare，直接释放，防止 prepare 完成后自动起播
                        this.avPlayer.release();
                        break;
                    }
                    this.updateState(IPlayStatus.INIT);
                    this.avPlayer.surfaceId = this.surfaceId; // 设置显示画面，当播放的资源为纯音频时无需设置
                    this.avPlayer.prepare().then(() => {
                        console.info('AVPlayer prepare succeeded.');
                    }, (err) => {
                        console.error(`Invoke prepare failed, code is ${err.code}, message is ${err.message}`);
                        // prepare 静默失败曾致上层永久停留 loading：上报 ERROR 走回退/重试链路；
                        // 与 error 事件同生命周期，reset 触发 idle→release，避免实例悬挂与重复 ERROR。
                        // 页面退出并发/实例已重建时不得再上报或 reset（对已释放实例 reset 产生未处理拒绝）
                        if (this.isReleased || this.avPlayer !== player) {
                            return;
                        }
                        this.updateState(IPlayStatus.ERROR);
                        try {
                            this.avPlayer.reset();
                        } catch (error) {
                            console.warn(`AvPlayer reset after prepare failure threw: ${JSON.stringify(error)}`);
                        }
                    });
                    break;
                case 'prepared': // prepare调用成功后上报该状态机
                    console.info('AVPlayer state prepared called.');
                    if (this.isReleased) {
                        this.avPlayer.release();
                        break;
                    }
                    this.updateState(IPlayStatus.PREPARED);
                    if (this.mOnSizeChangeCallback) {
                        this.mOnSizeChangeCallback.OnSizeChange(this.avPlayer.width, this.avPlayer.height);
                    }
                    // surface 缓冲区初始为 1920x1080，与视频实际宽高比不一致可能导致拉伸，
                    // 播放前把缓冲区调整为视频实际宽高比（最大边 1920 封顶）
                    this.updateSurfaceSize(this.avPlayer.width, this.avPlayer.height);
                    // 页面隐藏（被其他视频页覆盖）时不自动起播，防止上一个视频在后台出声
                    if (this.autoPlay) {
                        this.avPlayer.play(); // 调用播放接口开始播放
                    }
                    break;
                case 'playing': // play成功调用后触发该状态机上报
                    this.updateState(IPlayStatus.PLAY);
                    this.stopProgressTask();
                    this.startProgressTask();
                    console.info('AVPlayer state playing called.');
                    break;
                case 'paused': // pause成功调用后触发该状态机上报
                    this.updateState(IPlayStatus.PAUSE);
                    this.stopProgressTask();
                    console.info('AVPlayer state paused called.');
                    break;
                case 'completed': // 播放结束后触发该状态机上报
                    this.updateState(IPlayStatus.DONE);
                    this.stopProgressTask();
                    console.info('AVPlayer state completed called.');
                    // this.avPlayer.stop(); //调用播放结束接口
                    break;
                case 'stopped': // stop接口成功调用后触发该状态机上报
                    this.updateState(IPlayStatus.DONE);
                    this.stopProgressTask();
                    console.info('AVPlayer state stopped called.');
                    if (!this.isReleased) {
                        this.avPlayer.reset(); // 调用reset接口初始化avplayer状态
                    }
                    break;
                case 'released':
                    console.info('AVPlayer state released called.');
                    break;
                default:
                    console.info('AVPlayer state unknown called.');
                    break;
            }
        })
    }

    private updateState(state: IPlayStatus) {
        if (this.mOnStateChangeCallback) {
            this.mOnStateChangeCallback.OnStateChange(state);
        }
    }

    private setProgress() {
        let position = this.avPlayer.currentTime;
        let duration = this.avPlayer.duration;
        let pos = 0;

        if (this.mOnTimeUpdateCallback) {
            this.mOnTimeUpdateCallback.onTimeUpdate(position, duration)
        }

        if (duration > 0) {
            let curPercent = position / duration;
            pos = curPercent * 100;
        }
        console.info("setProgress position:" + position + ",duration:" + duration + ",progressValue:" + pos);
        let totalTime = StringUtil.stringForTime(duration);
        if (position > duration) {
            position = duration;
        }
        let currentTime = StringUtil.stringForTime(position);

        if (this.mOnTimeStrUpdateCallback) {
            this.mOnTimeStrUpdateCallback.onTimeStrUpdate(currentTime, totalTime)
        }

    }

    private startProgressTask() {
        let thisClass = this;
        this.updateProgressTimer = setInterval(function () {
            console.info("AVPlayer startProgressTask");
            thisClass.setProgress();
        }, 1000);
    }

    private stopProgressTask() {
        console.info("AVPlayer stopProgressTask");
        clearInterval(this.updateProgressTimer);
        this.updateProgressTimer = -1;
    }
}