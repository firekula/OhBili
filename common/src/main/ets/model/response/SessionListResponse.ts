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

import { ChatMessage } from './ChatMessagesResponse';

/**
 * 私信会话列表（api.vc.bilibili.com/session_svr/v1/session_svr/get_sessions）
 * session_type=1 用户与系统会话；携带 build=0 时返回 account_info（昵称/头像）
 */
export interface SessionListResponse {
    code?: number
    message?: string
    data?: SessionListData
}

export interface SessionListData {
    session_list?: SessionInfo[]
    has_more?: boolean
}

export interface SessionInfo {
    /** 会话对方 mid（用户会话即对方用户 mid） */
    talker_id?: number
    session_type?: number
    /** 会话最后活跃时间（秒级时间戳） */
    session_ts?: number
    unread_count?: number
    is_follow?: number
    /** 系统会话名称（用户会话为空，回退 account_info.name） */
    group_name?: string
    group_cover?: string
    system_msg_type?: number
    /** 与 ChatMessage 同构的最后一条消息 */
    last_msg?: ChatMessage
    /** 携带 build 参数时返回的对端账号信息 */
    account_info?: SessionAccountInfo
}

export interface SessionAccountInfo {
    name?: string
    pic_url?: string
    mid?: number
}
