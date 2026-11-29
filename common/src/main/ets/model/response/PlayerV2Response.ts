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

import { BaseResponse } from './Response';

/**
 * 播放器信息响应（GET x/player/wbi/v2，WBI 签名 + 登录 Cookie）。
 * 仅消费 last_play_time/last_play_cid 两个字段（任意入口续播），
 * 响应其余字段（弹幕开关/字幕/互动等）一律忽略。
 */
export interface PlayerV2Response extends BaseResponse<PlayerV2Data> {

}

/**
 * 播放器信息数据：last_play_time 上次播放秒数，last_play_cid 上次播放分 P cid。
 */
export interface PlayerV2Data {
    last_play_time?: number
    last_play_cid?: number
}

/**
 * x/player/wbi/v2 归一化结果（任意入口续播判定用）。
 */
export class PlayerV2Info {
    public lastPlayTime: number = 0;
    public lastPlayCid: number = 0;

    constructor(lastPlayTime: number, lastPlayCid: number) {
        this.lastPlayTime = lastPlayTime;
        this.lastPlayCid = lastPlayCid;
    }
}
