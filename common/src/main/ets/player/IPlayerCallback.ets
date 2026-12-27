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

import { IPlayStatus } from './IPlayStatus';

export interface OnTimeUpdateCallback {
    onTimeUpdate(current: number, total: number);
}

export interface OnTimeStrUpdateCallback {
    onTimeStrUpdate(current: string, total: string);
}

export interface OnStateChangeCallback {
    OnStateChange(status: IPlayStatus);
}

export interface OnSizeChangeCallback {
    OnSizeChange(width: number, height: number);
}

/** 缓冲事件类型（与 media.BufferingInfoType 数值一致） */
export enum BufferingKind {
    START = 1,
    END = 2,
    PERCENT = 3,
    CACHED_DURATION = 4
}

export interface OnBufferingUpdateCallback {
    onBufferingUpdate(kind: BufferingKind, value: number): void;
}

/** OnBufferingUpdateCallback 的标准实现：以箭头函数承载处理逻辑，注册处构造使用（避免对象字面量回调静态检查告警） */
export class BufferingUpdateCallback implements OnBufferingUpdateCallback {
    private handler: (kind: BufferingKind, value: number) => void;

    constructor(handler: (kind: BufferingKind, value: number) => void) {
        this.handler = handler;
    }

    onBufferingUpdate(kind: BufferingKind, value: number): void {
        this.handler(kind, value);
    }
}

/** 未注册回调时的占位实现（字段初始化用，行为为空） */
export class NoopBufferingCallback implements OnBufferingUpdateCallback {
    onBufferingUpdate(kind: BufferingKind, value: number): void {
    }
}