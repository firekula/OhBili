/**
 * Copyright (c) 2023 Wathinst <wxz@xkzhineng.com>
 * OhBili is licensed under Mulan PSL v2.
 * You can use this software according to the terms and conditions of the Mulan PSL v2.
 * You may obtain a copy of Mulan PSL v2 at:
 * http://license.coscl.org.cn/MulanPSL2/
 * THIS SOFTWARE IS PROVIDED ON AN "AS IS" BASIS, WITHOUT WARRANTIES OF ANY KIND,
 * EITHER EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO NON-INFRINGEMENT,
 * MERCHANTABILITY OR FIT FOR A PARTICULAR PURPOSE.
 * See the Mulan PSL v2 for more details.
 */

import { ReplyEmote } from './ReplyResponse';

/**
 * 私信会话消息（api.vc.bilibili.com/svr_sync/v1/svr_sync/fetch_session_msgs）
 * messages 按时间逆序返回；content 为 JSON 字符串（文本消息形如 {"content":"文本"}）
 * 会话列表（get_sessions）的 last_msg 与本结构同构
 */
export interface ChatMessagesResponse {
    code?: number
    message?: string
    data?: ChatMessagesData
}

export interface ChatMessagesData {
    messages?: ChatMessage[]
    /** 0/1 整型（实测与 BiliPai 模型一致），1 表示 seqno 更小方向还有历史 */
    has_more?: number
    min_seqno?: number
    max_seqno?: number
}

export interface ChatMessage {
    msg_key?: number
    sender_uid?: number
    receiver_type?: number
    receiver_id?: number
    /** 1=文本 2=图片 5=撤销提示 */
    msg_type?: number
    /** JSON 字符串（文本消息 {"content":"文本"}） */
    content?: string
    msg_seqno?: number
    timestamp?: number
    /** 1=已撤回 */
    msg_status?: number
    msg_source?: number
    new_face_version?: number
}

/** 私信图片 */
export interface ChatPicture {
    url?: string
    img_src?: string
    width?: number
    height?: number
    img_width?: number
    img_height?: number
}

/** content 字段 JSON 解析模型（文本/图片/表情/卡片混合） */
export interface ChatMsgContent {
    content?: string
    url?: string
    width?: number
    height?: number
    picture?: ChatPicture
    pictures?: ChatPicture[]
    emote?: Record<string, ReplyEmote>
}

/** 私信图片展示信息 */
export interface ChatImageInfo {
    url: string
    width: number
    height: number
}

function parseChatContent(msg: ChatMessage): ChatMsgContent | null {
    if (msg == null || typeof msg.content !== 'string' || msg.content.length === 0) {
        return null;
    }
    try {
        return JSON.parse(msg.content) as ChatMsgContent;
    } catch (err) {
        return null;
    }
}

/** 提取私信图片 URL/尺寸；非图片消息返回 null */
export function extractChatImage(msg: ChatMessage): ChatImageInfo | null {
    if (msg == null || msg.msg_type == null || msg.msg_type != 2) {
        return null;
    }
    let parsed: ChatMsgContent | null = parseChatContent(msg);
    let url: string = '';
    let width: number = 0;
    let height: number = 0;
    if (parsed != null) {
        if (typeof parsed.url === 'string' && parsed.url.length > 0) {
            url = parsed.url;
            width = parsed.width ?? 0;
            height = parsed.height ?? 0;
        } else if (parsed.picture != null) {
            url = parsed.picture.url ?? parsed.picture.img_src ?? '';
            width = parsed.picture.width ?? parsed.picture.img_width ?? 0;
            height = parsed.picture.height ?? parsed.picture.img_height ?? 0;
        } else if (parsed.pictures != null && parsed.pictures.length > 0) {
            let pic: ChatPicture = parsed.pictures[0];
            url = pic.url ?? pic.img_src ?? '';
            width = pic.width ?? pic.img_width ?? 0;
            height = pic.height ?? pic.img_height ?? 0;
        } else if (typeof parsed.content === 'string' && parsed.content.startsWith('http')) {
            url = parsed.content;
        }
    }
    if (url.length === 0) {
        let raw: string = typeof msg.content === 'string' ? msg.content : '';
        let match: RegExpMatchArray | null = raw.match(/https?:\/\/[^"\\]+/);
        if (match != null && match.length > 0) {
            url = match[0];
        }
    }
    if (url.length === 0) {
        return null;
    }
    return { url: url, width: width, height: height };
}

/** 提取私信文本里的 emote 映射（部分消息带） */
export function extractChatEmote(msg: ChatMessage): Record<string, ReplyEmote> | null {
    let parsed: ChatMsgContent | null = parseChatContent(msg);
    return parsed != null && parsed.emote != null ? parsed.emote : null;
}

/** 系统提示 content 数组项（形如 [{"text":"提示","color_day":...}]） */
export interface ChatTipItem {
    text?: string
}

/**
 * 提取私信消息可展示文本：
 * msg_status==1 → '[消息已撤回]'；msg_type==2 → '[图片]'；
 * content 按对象解析取 .content（typeof 守卫：content 字段可能为数字/对象等
 * 非 string 值，直接赋给 text 会让后续 startsWith 抛 TypeError）；
 * 系统提示的 .content 值本身是 JSON 数组
 * （形如 [{"text":"对方主动回复或关注你前，最多发送1条消息"}]），拼接 text 字段；
 * 解析失败或为空时回退原文 content。
 */
export function extractChatText(msg: ChatMessage): string {
    if (msg == null) {
        return '';
    }
    if (msg.msg_status != null && msg.msg_status == 1) {
        return '[消息已撤回]';
    }
    if (msg.msg_type != null && msg.msg_type == 2) {
        return '[图片]';
    }
    let raw: string = typeof msg.content === 'string' ? msg.content : '';
    let text: string = raw;
    let parsed: ChatMsgContent | null = parseChatContent(msg);
    if (parsed != null && typeof parsed.content === 'string' && parsed.content !== '') {
        text = parsed.content;
    }
    // 系统提示：content 值为 JSON 数组 [{"text":"提示",...}]
    if (text.startsWith('[{') && text.indexOf('"text"') >= 0) {
        try {
            let tips: ChatTipItem[] = JSON.parse(text) as ChatTipItem[];
            if (tips != null && tips.length > 0) {
                let texts: string[] = [];
                for (let i: number = 0; i < tips.length; i++) {
                    let tip: ChatTipItem = tips[i];
                    if (tip != null && typeof tip.text === 'string' && tip.text !== '') {
                        texts.push(tip.text);
                    }
                }
                if (texts.length > 0) {
                    return texts.join('\n');
                }
            }
        } catch (err) {
            // 数组解析失败原样展示
        }
    }
    return text;
}
