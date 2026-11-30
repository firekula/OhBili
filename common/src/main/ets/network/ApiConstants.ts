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

export class ApiConstants {
    static userAgent: string =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/104.0.5112.81 Safari/537.36 Edg/104.0.1293.54';

    static biliBase: string = "https://www.bilibili.com";

    static apiBase: string = "https://api.bilibili.com";

    static appBase: string = "https://app.bilibili.com";

    static GITEE_TOKEN: string = "b31f07248d9ed050c6de281e8a5851ed";

    static loginBase: string = "https://passport.bilibili.com";

    /** 系统通知分域（x/sys-msg/query_notify_list） */
    static messageBase: string = "https://message.bilibili.com";

    /** 私信分域（session_svr/svr_sync/web_im，旧版端点族） */
    static vcBase: string = "https://api.vc.bilibili.com";

    static itemNum: number = 24;

    /** 热门列表分页大小（对齐 B 站网页版热门页） */
    static popularPageSize: number = 20;
}