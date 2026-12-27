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
 * 消费 last_play_time/last_play_cid（任意入口续播）与 subtitle（字幕列表），
 * 响应其余字段（弹幕开关/互动等）一律忽略。
 */
export interface PlayerV2Response extends BaseResponse<PlayerV2Data> {

}

/**
 * 播放器信息数据：last_play_time 上次播放秒数，last_play_cid 上次播放分 P cid，
 * subtitle 字幕列表（含 AI 字幕，未登录匿名可见）。
 */
export interface PlayerV2Data {
    last_play_time?: number
    last_play_cid?: number
    subtitle?: SubtitleData
}

/**
 * 单条字幕元信息：lan/lan_doc 语言标识与名称，subtitle_url 字幕文本地址（协议相对 URL）。
 */
export interface SubtitleItem {
    id?: number
    lan?: string
    lan_doc?: string
    subtitle_url?: string
    type?: number
    ai_status?: number
    ai_type?: number
    id_str?: string
}

/**
 * 字幕列表数据：subtitles 各语言字幕条目（人工字幕与 AI 字幕）。
 */
export interface SubtitleData {
    allow_submit?: boolean
    lan?: string
    subtitles?: SubtitleItem[]
}

/**
 * 字幕文本原始条目：from/to 起止秒，content 文本。
 */
export interface SubtitleBodyItem {
    from?: number
    to?: number
    content?: string
}

/**
 * 字幕文本原始结构：body 为逐句时间轴条目。
 */
export interface SubtitleBody {
    body?: SubtitleBodyItem[]
}

/**
 * 归一化字幕句：from/to 起止秒，content 文本（to > from 且 content 非空）。
 */
export interface SubtitleCue {
    from: number
    to: number
    content: string
}

/**
 * taskPool 字幕文本下载结果：success 为 false 表示网络/HTTP 失败（不抛异常）。
 */
export class SubtitleBodyResult {
    public success: boolean = false;
    public body: string = '';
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
