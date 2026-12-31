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

import { http, socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import util from '@ohos.util';
import { ApiConstants } from '../network/ApiConstants';
import { BLog } from '../utils/BLog';

/**
 * 代理会话：每个视频页一份，MPD 内容与动态白名单主机随会话隔离。
 * 根治串台：OpenHarmony 允许同进程两个 TCPSocketServer 绑定同一端口（先绑定者接收连接），
 * 多视频页共存时旧页代理会截胡新页 MPD 请求；收敛为进程单例 + 会话路由后不再存在端口竞争。
 */
interface DashProxySession {
    sid: string;
    /** 该会话的 MPD 文档内容（MPD 请求按路径 sid 路由到此） */
    mpdContent: string;
    /** 该会话允许转发的目标主机（playurl 响应域名） */
    allowedHosts: Set<string>;
}

interface SegmentProgressStat {
    received: number;
    total: number;
}

/**
 * 单个分段转发上下文：上游流式请求 + 客户端串行写队列。
 * 上游经 http.requestInStream 流式取流（数据块到达即转发，不再整段缓冲后发送），
 * 每个数据块经串行写队列写入客户端 socket 保证顺序。
 * 注：netstack 的 requestInStream Promise 在整个流结束后才 resolve 响应码
 * （dataEnd 之后），因此响应头在 headersReceive 事件时按内容类型判定提交。
 */
class SegmentStreamContext {
    /** 客户端连接 */
    public client: socket.TCPSocketConnection | null = null;
    /** 上游流式请求（失败重试时由外层整体重建） */
    public upstream: http.HttpRequest | null = null;
    /** 客户端响应头字节（队首，先于所有数据块写出） */
    public headBytes: ArrayBuffer | null = null;
    /** 待写客户端的分段数据块队列（串行保序） */
    public pendingWrites: ArrayBuffer[] = [];
    /** 是否有写任务在途（保证同一时刻仅一个 client.send） */
    public writing: boolean = false;
    /** 响应头是否已确定写出（已向客户端承诺本次响应，此后上游失败只能断连交由播放器重试） */
    public headCommitted: boolean = false;
    /** 上游无 Content-Length 时对客户端采用 chunked 编码 */
    public chunked: boolean = false;
    /** 数据排空后关闭客户端连接 */
    public closeAfterDrain: boolean = false;
    /** 上下文已终结（防止重复清理） */
    public finished: boolean = false;
    /** 流式统计：上游累计接收字节数 */
    public totalBytes: number = 0;
    /** 流式统计：请求发起时间戳（ms） */
    public startTime: number = 0;
    /** 流式统计：上游首块数据到达时间戳（ms） */
    public firstByteTime: number = 0;
    public statId: number = 0;
    /** 客户端连接已被本方关闭（空闲止损后不再重试、不再回 502） */
    public clientClosed: boolean = false;
    /** 空闲止损定时器句柄（-1 表示未武装） */
    private idleTimer: number = -1;
    /** 空闲止损回调（武装时登记，重新武装复用） */
    private idleHandler: (() => void) | null = null;
    /** 当前空闲止损窗口（ms） */
    private idleMs: number = 0;
    /** 响应头提交后的空闲止损阈值：上游连续无字节即视为卡流 */
    public static readonly IDLE_ABORT_MS: number = 5000;
    /** 响应头提交前的空闲止损阈值：含建连与首包等待，过短会误杀正常起播 */
    public static readonly IDLE_PREHEAD_ABORT_MS: number = 15000;

    /** 响应头入队提交（队首，先于数据写出），随后接力排空队列 */
    public commitHead(headStr: string): void {
        if (this.headCommitted || this.finished) {
            return;
        }
        this.headCommitted = true;
        this.headBytes = SegmentStreamContext.stringToArrayBuffer(headStr);
        this.pump();
    }

    /** 上游数据块入队：响应头已提交时接力写出，否则暂存等待响应头提交 */
    public onUpstreamData(chunk: ArrayBuffer): void {
        if (this.finished) {
            return;
        }
        this.touchIdle();
        if (this.totalBytes === 0) {
            this.firstByteTime = Date.now();
        }
        this.totalBytes += chunk.byteLength;
        LocalDashServer.addSegmentBytes(this.statId, chunk.byteLength);
        this.pendingWrites.push(chunk);
        if (this.headCommitted) {
            this.pump();
        }
    }

    /** 上游数据接收完毕：排空后收尾关闭客户端 */
    public onUpstreamEnd(): void {
        if (this.finished) {
            return;
        }
        this.clearIdleWatch();
        this.closeAfterDrain = true;
        if (this.headCommitted) {
            this.pump();
        }
    }

    /** 武装空闲止损：超过 timeoutMs 无上游数据即回调（数据到达时经 touchIdle 重新计时） */
    public startIdleWatch(onIdle: () => void, timeoutMs: number): void {
        this.idleHandler = onIdle;
        this.idleMs = timeoutMs;
        this.touchIdle();
    }

    /** 收到上游数据后按当前窗口重新计时 */
    public touchIdle(): void {
        if (this.finished || this.idleHandler == null || this.idleMs <= 0) {
            return;
        }
        this.clearIdleWatch();
        this.idleTimer = setTimeout(() => {
            this.idleTimer = -1;
            let handler: (() => void) | null = this.idleHandler;
            if (handler != null) {
                handler();
            }
        }, this.idleMs);
    }

    /** 撤销空闲止损定时器 */
    public clearIdleWatch(): void {
        if (this.idleTimer !== -1) {
            clearTimeout(this.idleTimer);
            this.idleTimer = -1;
        }
    }

    /** 串行写出队列：同一时刻仅一个 client.send 在途，保证分片到达顺序 */
    public pump(): void {
        if (this.writing || this.finished) {
            return;
        }
        this.writing = true;
        this.drainNext();
    }

    private drainNext(): void {
        if (this.finished) {
            this.writing = false;
            return;
        }
        let toSend: ArrayBuffer | null = null;
        if (this.headBytes != null) {
            toSend = this.headBytes;
            this.headBytes = null;
        } else if (this.pendingWrites.length > 0) {
            let raw: ArrayBuffer = this.pendingWrites[0];
            this.pendingWrites.splice(0, 1);
            toSend = this.chunked ? SegmentStreamContext.frameChunk(raw) : raw;
        }
        if (toSend == null) {
            this.writing = false;
            if (this.closeAfterDrain) {
                this.completeStream();
            }
            return;
        }
        let client: socket.TCPSocketConnection | null = this.client;
        if (client == null) {
            this.writing = false;
            this.onClientClosed();
            return;
        }
        let sendOpts: socket.TCPSendOptions = { data: toSend };
        client.send(sendOpts).then(() => {
            this.drainNext();
        }, (err: BusinessError) => {
            BLog.w('LocalDashServer: client send failed ' + err.code + ', abort segment stream');
            this.writing = false;
            this.abortStream();
        });
    }

    /** 流正常收尾：chunked 补终止帧后关闭客户端，销毁上游，输出流式统计 */
    public completeStream(): void {
        if (this.finished) {
            return;
        }
        this.finished = true;
        this.clearIdleWatch();
        LocalDashServer.removeSegment(this.statId);
        this.pendingWrites = [];
        this.headBytes = null;
        this.destroyUpstream();
        let client: socket.TCPSocketConnection | null = this.client;
        if (client != null) {
            let target: socket.TCPSocketConnection = client;
            if (this.chunked) {
                let termOpts: socket.TCPSendOptions = { data: SegmentStreamContext.stringToArrayBuffer('0\r\n\r\n') };
                target.send(termOpts).then(() => {
                    LocalDashServer.closeQuietly(target);
                }, () => {
                    LocalDashServer.closeQuietly(target);
                });
            } else {
                LocalDashServer.closeQuietly(target);
            }
        }
        let cost: number = Date.now() - this.startTime;
        let firstByteCost: number = this.firstByteTime > 0 ? this.firstByteTime - this.startTime : -1;
        BLog.i('LocalDashServer: segment finished, bytes=' + this.totalBytes
            + ', firstByte=' + firstByteCost + 'ms, total=' + cost + 'ms');
    }

    /** 异常中止（已承诺响应后上游失败/客户端写失败）：断开客户端交由播放器重试 */
    public abortStream(): void {
        if (this.finished) {
            return;
        }
        this.finished = true;
        this.clearIdleWatch();
        LocalDashServer.removeSegment(this.statId);
        this.pendingWrites = [];
        this.headBytes = null;
        this.destroyUpstream();
        if (this.client != null) {
            this.clientClosed = true;
            LocalDashServer.closeQuietly(this.client);
        }
    }

    /** 未写出任何字节即失败：仅销毁上游释放资源，保留客户端连接供外层重试 */
    public discardForRetry(): void {
        if (this.finished) {
            return;
        }
        this.finished = true;
        this.clearIdleWatch();
        LocalDashServer.removeSegment(this.statId);
        this.pendingWrites = [];
        this.headBytes = null;
        this.destroyUpstream();
    }

    /** 客户端连接断开：销毁上游与队列（防孤儿连接/僵尸上游请求） */
    public onClientClosed(): void {
        if (this.finished) {
            return;
        }
        this.finished = true;
        this.clientClosed = true;
        this.clearIdleWatch();
        LocalDashServer.removeSegment(this.statId);
        this.pendingWrites = [];
        this.headBytes = null;
        this.destroyUpstream();
    }

    /** 销毁上游流式请求（取消事件订阅防泄漏） */
    public destroyUpstream(): void {
        this.clearIdleWatch();
        let req: http.HttpRequest | null = this.upstream;
        this.upstream = null;
        if (req == null) {
            return;
        }
        try {
            req.off('headersReceive');
            req.off('dataReceive');
            req.off('dataEnd');
            req.destroy();
        } catch (err) {
            BLog.w('LocalDashServer: destroy upstream request failed');
        }
    }

    /** chunked 数据帧封装：<hex 长度>\r\n<data>\r\n */
    private static frameChunk(data: ArrayBuffer): ArrayBuffer {
        let headAb: ArrayBuffer = SegmentStreamContext.stringToArrayBuffer(data.byteLength.toString(16) + '\r\n');
        let tailAb: ArrayBuffer = SegmentStreamContext.stringToArrayBuffer('\r\n');
        let total: number = headAb.byteLength + data.byteLength + tailAb.byteLength;
        let ab: ArrayBuffer = new ArrayBuffer(total);
        let all: Uint8Array = new Uint8Array(ab);
        all.set(new Uint8Array(headAb), 0);
        all.set(new Uint8Array(data), headAb.byteLength);
        all.set(new Uint8Array(tailAb), headAb.byteLength + data.byteLength);
        return ab;
    }

    private static stringToArrayBuffer(s: string): ArrayBuffer {
        let encoder: util.TextEncoder = new util.TextEncoder();
        return LocalDashServer.copyToArrayBuffer(encoder.encodeInto(s));
    }
}

export class LocalDashServer {
    private static readonly BASE_PORT: number = 34567;
    private static readonly PORT_RETRY_COUNT: number = 10;
    private static readonly MPD_PATH: string = '/dash.mpd';
    /** MPD 请求路径前缀（路径携带会话标识：/dash.mpd?sid={sid}） */
    private static readonly MPD_SID_PREFIX: string = '/dash.mpd?sid=';
    private static readonly SEG_PREFIX: string = '/seg?url=';
    private static readonly ALLOWED_HOST_SUFFIXES: string[] =
        ['.bilivideo.com', '.bilivideo.cn', '.akamaized.net', '.hdslb.com'];
    /** 分段首字节写出前上游失败自动重试次数（不含首次，共尝试 1+2 次） */
    private static readonly SEG_RETRY_COUNT: number = 2;
    /** 分段转发结果：已收尾（成功/断连/误判提交），无需重试 */
    private static readonly STREAM_DONE: number = 0;
    /** 分段转发结果：首字节前上游失败（连接失败/非 2xx），可重试 */
    private static readonly STREAM_RETRY: number = 1;
    /** 分段转发结果：2xx 但内容类型存疑被丢弃（未写出字节），需强制提交重试 */
    private static readonly STREAM_RETRY_COMMIT: number = 2;

    private static instance: LocalDashServer | null = null;
    private static readonly SPEED_WINDOW_SEC: number = 2;
    private static readonly SPEED_BUCKET_COUNT: number = 3;
    private static speedBucketSec: number[] = [-1, -1, -1];
    private static speedBucketBytes: number[] = [0, 0, 0];
    private static activeSegments: Map<number, SegmentProgressStat> = new Map<number, SegmentProgressStat>();
    private static nextSegmentId: number = 0;
    /** 最近一次收到上游分段字节的时间戳（ms，真实毫秒口径；0 表示无数据） */
    private static lastByteMs: number = 0;

    private server: socket.TCPSocketServer | null = null;
    private boundPort: number = -1;
    /** 会话表：sid → 会话（MPD 路由与白名单按会话隔离） */
    private sessions: Map<string, DashProxySession> = new Map<string, DashProxySession>();
    private stopped: boolean = false;
    private connections: Set<socket.TCPSocketConnection> = new Set<socket.TCPSocketConnection>();

    private constructor() {
    }

    /** 进程唯一实例：多视频页共享同一代理，消除端口竞争导致的跨页串台 */
    public static getInstance(): LocalDashServer {
        if (LocalDashServer.instance == null) {
            LocalDashServer.instance = new LocalDashServer();
        }
        return LocalDashServer.instance;
    }

    static registerSegment(): number {
        LocalDashServer.nextSegmentId++;
        let id: number = LocalDashServer.nextSegmentId;
        let stat: SegmentProgressStat = { received: 0, total: 0 };
        LocalDashServer.activeSegments.set(id, stat);
        return id;
    }

    static setSegmentTotal(id: number, total: number): void {
        let stat: SegmentProgressStat | undefined = LocalDashServer.activeSegments.get(id);
        if (stat == null) {
            return;
        }
        stat.total = total;
    }

    static addSegmentBytes(id: number, bytes: number): void {
        let stat: SegmentProgressStat | undefined = LocalDashServer.activeSegments.get(id);
        if (stat != null) {
            stat.received += bytes;
        }
        let nowSec: number = Math.floor(Date.now() / 1000);
        let slot: number = nowSec % LocalDashServer.SPEED_BUCKET_COUNT;
        if (LocalDashServer.speedBucketSec[slot] !== nowSec) {
            LocalDashServer.speedBucketSec[slot] = nowSec;
            LocalDashServer.speedBucketBytes[slot] = 0;
        }
        LocalDashServer.speedBucketBytes[slot] += bytes;
        LocalDashServer.lastByteMs = Date.now();
    }

    static removeSegment(id: number): void {
        LocalDashServer.activeSegments.delete(id);
    }

    public static getSpeedBps(): number {
        let nowSec: number = Math.floor(Date.now() / 1000);
        let bytes: number = 0;
        for (let i: number = 0; i < LocalDashServer.SPEED_BUCKET_COUNT; i++) {
            if (nowSec - LocalDashServer.speedBucketSec[i] < LocalDashServer.SPEED_WINDOW_SEC) {
                bytes += LocalDashServer.speedBucketBytes[i];
            }
        }
        return Math.round(bytes / LocalDashServer.SPEED_WINDOW_SEC);
    }

    /** 最近一次收到上游分段字节的时间戳（ms）；0 表示尚无数据 */
    public static getLastByteMs(): number {
        return LocalDashServer.lastByteMs;
    }

    public static getSegmentPercent(): number {
        let received: number = 0;
        let total: number = 0;
        LocalDashServer.activeSegments.forEach((stat: SegmentProgressStat) => {
            if (stat.total > 0) {
                received += stat.received;
                total += stat.total;
            }
        });
        if (total <= 0) {
            return -1;
        }
        return Math.min(100, received / total * 100);
    }

    /**
     * 注册会话并确保监听（按需启动），返回实际端口。
     * 会话由 PlayerView 创建（tryDashPlay），releasePlayer 时 stopSession 释放；
     * 活跃会话归零后关闭监听，下次 startSession 按需重启，避免长驻 socket 泄漏。
     */
    public async startSession(sid: string): Promise<number> {
        if (!this.sessions.has(sid)) {
            let session: DashProxySession = {
                sid: sid,
                mpdContent: '',
                allowedHosts: new Set<string>()
            };
            this.sessions.set(sid, session);
            BLog.i('LocalDashServer: session created, sid=' + sid + ', active=' + this.sessions.size);
        }
        if (this.server != null && this.boundPort > 0 && !this.stopped) {
            return this.boundPort;
        }
        return await this.ensureListening();
    }

    /** 更新会话 MPD 内容（清晰度切换/codec 重建复用同一会话时刷新） */
    public updateSessionMpd(sid: string, mpd: string): void {
        let session: DashProxySession | undefined = this.sessions.get(sid);
        if (session == null) {
            BLog.w('LocalDashServer: updateSessionMpd unknown sid=' + sid);
            return;
        }
        session.mpdContent = mpd;
    }

    /**
     * 更新会话动态 host 白名单。
     * B站合作 CDN 存在别名域（如 *.edge.mountaintoys.cn），静态后缀列表覆盖不全；
     * 代理的 URL 均来自同一份可信 playurl 响应，故以响应实际 host 放行。
     */
    public updateSessionHosts(sid: string, sourceUrls: string[]): void {
        let session: DashProxySession | undefined = this.sessions.get(sid);
        if (session == null) {
            BLog.w('LocalDashServer: updateSessionHosts unknown sid=' + sid);
            return;
        }
        session.allowedHosts.clear();
        for (let i: number = 0; i < sourceUrls.length; i++) {
            let host: string = LocalDashServer.extractHost(sourceUrls[i]);
            if (host.length === 0) {
                continue;
            }
            session.allowedHosts.add(host);
        }
    }

    /** 释放会话；活跃会话归零时关闭监听（下次 startSession 按需重启） */
    public stopSession(sid: string): void {
        if (this.sessions.delete(sid)) {
            BLog.i('LocalDashServer: session released, sid=' + sid + ', active=' + this.sessions.size);
        }
        if (this.sessions.size === 0) {
            this.stopListening();
        }
    }

    /** 按需启动监听：从基准端口起尝试绑定，失败顺延（最多 PORT_RETRY_COUNT 个端口） */
    private async ensureListening(): Promise<number> {
        for (let attempt: number = 0; attempt < LocalDashServer.PORT_RETRY_COUNT; attempt++) {
            let port: number = LocalDashServer.BASE_PORT + attempt;
            let candidate: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
            let listenAddr: socket.NetAddress = { address: '127.0.0.1', port: port, family: 1 };
            try {
                await candidate.listen(listenAddr);
            } catch (err) {
                BLog.w('LocalDashServer: listen on port ' + port + ' failed, retrying next port');
                LocalDashServer.closeServerQuietly(candidate);
                continue;
            }
            this.server = candidate;
            this.boundPort = port;
            this.stopped = false;
            this.registerConnectHandler(candidate);
            BLog.i('LocalDashServer: listening on 127.0.0.1:' + port);
            return port;
        }
        BLog.w('LocalDashServer: no available port after '
            + LocalDashServer.PORT_RETRY_COUNT + ' attempts');
        return -1;
    }

    /** 关闭监听与全部客户端连接（会话数据不动，会话表为空时才会进入） */
    private stopListening(): void {
        if (this.server == null && this.boundPort < 0) {
            return;
        }
        this.stopped = true;
        LocalDashServer.activeSegments.clear();
        LocalDashServer.lastByteMs = 0;
        for (let i: number = 0; i < LocalDashServer.SPEED_BUCKET_COUNT; i++) {
            LocalDashServer.speedBucketSec[i] = -1;
            LocalDashServer.speedBucketBytes[i] = 0;
        }
        let clients: socket.TCPSocketConnection[] = [];
        this.connections.forEach((client: socket.TCPSocketConnection) => {
            clients.push(client);
        });
        this.connections.clear();
        for (let i: number = 0; i < clients.length; i++) {
            LocalDashServer.closeQuietly(clients[i]);
        }
        let srv: socket.TCPSocketServer | null = this.server;
        this.server = null;
        this.boundPort = -1;
        if (srv != null) {
            LocalDashServer.closeServerQuietly(srv);
        }
        BLog.i('LocalDashServer: listener closed (no active sessions)');
    }

    private registerConnectHandler(server: socket.TCPSocketServer): void {
        server.on('connect', (client: socket.TCPSocketConnection) => {
            if (this.stopped || this.server !== server) {
                LocalDashServer.closeQuietly(client);
                return;
            }
            this.connections.add(client);
            client.on('message', (info: socket.SocketMessageInfo) => {
                if (this.stopped || this.server !== server) {
                    LocalDashServer.closeQuietly(client);
                    return;
                }
                this.handleHttpData(client, info.message);
            });
            client.on('close', () => {
                this.connections.delete(client);
            });
            client.on('error', (err: BusinessError) => {
                BLog.w('LocalDashServer: connection error ' + err.code);
                this.connections.delete(client);
                LocalDashServer.closeQuietly(client);
            });
        });
    }

    private handleHttpData(client: socket.TCPSocketConnection, msg: ArrayBuffer): void {
        try {
            let dec: util.TextDecoder = util.TextDecoder.create('utf-8');
            let reqStr: string = dec.decodeToString(new Uint8Array(msg));
            let headEnd: number = reqStr.indexOf('\r\n\r\n');
            let head: string = headEnd >= 0 ? reqStr.substring(0, headEnd) : reqStr;
            let lines: string[] = head.split('\r\n');
            let reqLine: string = lines.length > 0 ? lines[0] : '';
            let rangeHeader: string = '';
            for (let i: number = 1; i < lines.length; i++) {
                if (lines[i].toLowerCase().startsWith('range:')) {
                    rangeHeader = lines[i].substring('range:'.length).trim();
                }
            }
            let parts: string[] = reqLine.split(' ');
            if (parts.length < 2 || parts[0].length === 0 || parts[1].length === 0) {
                this.sendSimpleResponse(client, 400, 'Bad Request');
                return;
            }
            let method: string = parts[0];
            let path: string = parts[1];
            if (method !== 'GET') {
                this.sendSimpleResponse(client, 405, 'Method Not Allowed');
                return;
            }
            if (path === LocalDashServer.MPD_PATH || path.startsWith(LocalDashServer.MPD_SID_PREFIX)) {
                this.serveMpd(client, path);
            } else if (path.startsWith(LocalDashServer.SEG_PREFIX)) {
                this.handleSegmentRequest(client, path, rangeHeader);
            } else {
                this.sendSimpleResponse(client, 404, 'Not Found');
            }
        } catch (err) {
            BLog.w('LocalDashServer: request parse failed: ' + JSON.stringify(err));
            this.sendSimpleResponse(client, 400, 'Bad Request');
        }
    }

    /** MPD 请求：按路径查询参数 sid 路由到对应会话内容，未知 sid 返回 404 */
    private serveMpd(client: socket.TCPSocketConnection, path: string): void {
        let sid: string = LocalDashServer.extractSidFromMpdPath(path);
        let session: DashProxySession | undefined = this.sessions.get(sid);
        if (session == null || session.mpdContent.length === 0) {
            BLog.i('LocalDashServer: mpd 404, unknown sid=' + sid + ', active=' + this.sessions.size);
            this.sendSimpleResponse(client, 404, 'Not Found');
            return;
        }
        BLog.i('LocalDashServer: mpd routed, sid=' + sid);
        let encoder: util.TextEncoder = new util.TextEncoder();
        let body: Uint8Array = encoder.encodeInto(session.mpdContent);
        let headStr: string = 'HTTP/1.1 200 OK\r\n'
            + 'Content-Type: application/dash+xml\r\n'
            + 'Content-Length: ' + body.byteLength + '\r\n'
            + 'Connection: close\r\n\r\n';
        this.sendHttpBody(client, headStr, LocalDashServer.copyToArrayBuffer(body));
    }

    private handleSegmentRequest(client: socket.TCPSocketConnection, path: string, rangeHeader: string): void {
        let target: string = '';
        try {
            target = decodeURIComponent(path.substring(LocalDashServer.SEG_PREFIX.length));
        } catch (err) {
            this.sendSimpleResponse(client, 400, 'Bad Request');
            return;
        }
        let host: string = LocalDashServer.extractHost(target);
        if (!this.isHostAllowed(host)) {
            BLog.w('LocalDashServer: blocked non-whitelisted host=' + host);
            this.sendSimpleResponse(client, 403, 'Forbidden');
            return;
        }
        this.proxySegmentStream(client, target, rangeHeader);
    }

    /**
     * 分段流式转发（首字节即转发）：
     * 上游 http.requestInStream + headersReceive/dataReceive/dataEnd 事件流；
     * 首个字节写入客户端前上游失败（连接失败/非 2xx）自动重试最多 2 次（重建上游请求）；
     * 已有字节写出后失败则关闭客户端连接交由 HiPlayer 自身重试，避免半段内容拼接错乱。
     */
    private async proxySegmentStream(client: socket.TCPSocketConnection, target: string,
        range: string): Promise<void> {
        let attempts: number = LocalDashServer.SEG_RETRY_COUNT + 1;
        let forceCommit: boolean = false;
        for (let attempt: number = 1; attempt <= attempts; attempt++) {
            let outcome: number = await this.streamSegmentOnce(client, target, range, forceCommit);
            if (outcome === LocalDashServer.STREAM_DONE) {
                return;
            }
            if (outcome === LocalDashServer.STREAM_RETRY_COMMIT) {
                // 2xx 但内容类型存疑丢弃了数据：未写出任何字节，强制提交重试一次
                forceCommit = true;
                BLog.i('LocalDashServer: segment 2xx with suspect type, retry with commit, url='
                    + target.substring(0, 80));
                continue;
            }
            // STREAM_RETRY：首字节前失败
            if (attempt < attempts) {
                BLog.i('LocalDashServer: segment upstream failed before first byte, retry '
                    + (attempt + 1) + '/' + attempts + ', url=' + target.substring(0, 80));
            }
        }
        // 重试耗尽仍未写出首字节：向播放器返回失败（HiPlayer 将按自身策略重试/报错）
        BLog.w('LocalDashServer: segment failed after ' + attempts + ' attempts, url='
            + target.substring(0, 80));
        this.sendSimpleResponse(client, 502, 'Bad Gateway');
    }

    /**
     * 武装分段空闲止损。
     * 未提交响应头（preHead）：窗口放宽到 15s（含建连与首包等待），到点只销毁上游并走既有重试，
     * 客户端连接保留——提交前放弃不会产生半段污染，关连接反而会打断正常起播。
     * 已提交响应头：5s 无字节即视为流内卡流，断连交由播放器重试。
     */
    private static armSegmentIdle(ctx: SegmentStreamContext, preHead: boolean): void {
        ctx.startIdleWatch(() => {
            if (ctx.finished) {
                return;
            }
            if (ctx.headCommitted) {
                BLog.w('LocalDashServer: segment idle abort, committed=true, bytes=' + ctx.totalBytes);
                ctx.abortStream();
                return;
            }
            BLog.w('LocalDashServer: segment idle abort before head, retry with new upstream');
            ctx.discardForRetry();
        }, preHead ? SegmentStreamContext.IDLE_PREHEAD_ABORT_MS : SegmentStreamContext.IDLE_ABORT_MS);
    }

    /**
     * 单次上游流式转发。返回 STREAM_DONE / STREAM_RETRY / STREAM_RETRY_COMMIT。
     * 注：netstack 在 dataEnd 之后才 resolve 响应码，故非 2xx 与超时/连接失败
     * 统一在 Promise 结束后判定；响应头在 headersReceive 事件时按内容类型提前提交。
     */
    private async streamSegmentOnce(client: socket.TCPSocketConnection, target: string,
        range: string, forceCommit: boolean): Promise<number> {
        let ctx: SegmentStreamContext = new SegmentStreamContext();
        ctx.client = client;
        ctx.startTime = Date.now();
        ctx.statId = LocalDashServer.registerSegment();
        let req: http.HttpRequest = http.createHttp();
        ctx.upstream = req;
        let headersJson: string = '';
        let mediaSuspect: boolean = false;

        // 客户端断开时立即销毁上游与队列（防孤儿连接/僵尸上游请求）
        client.on('close', () => {
            ctx.onClientClosed();
        });

        // 上游响应头到达：媒体类型直接写响应头（首字节即转发，不等整段下载完成）；
        // 文本/JSON/XML 等疑似错误响应先不写，待流结束按响应码确认（403 等可重试）
        req.on('headersReceive', (header: Object) => {
            if (ctx.finished) {
                return;
            }
            headersJson = JSON.stringify(header);
            if (!forceCommit && LocalDashServer.isSuspectContentType(headersJson)) {
                mediaSuspect = true;
                return;
            }
            // 响应头已到：切换到提交后的短窗口，此后无字节即视为流内卡流
            LocalDashServer.armSegmentIdle(ctx, false);
            let contentLength: string = LocalDashServer.extractHeaderValue(headersJson, 'content-length');
            ctx.chunked = contentLength.length === 0;
            let declaredBytes: number = parseInt(contentLength);
            if (!isNaN(declaredBytes) && declaredBytes > 0) {
                LocalDashServer.setSegmentTotal(ctx.statId, declaredBytes);
            }
            ctx.commitHead(LocalDashServer.buildSegmentResponseHead(headersJson, range));
        });
        req.on('dataReceive', (chunk: ArrayBuffer) => {
            if (mediaSuspect) {
                return; // 疑似错误响应体，丢弃等待响应码确认
            }
            ctx.onUpstreamData(chunk);
        });
        req.on('dataEnd', () => {
            if (mediaSuspect) {
                return;
            }
            ctx.onUpstreamEnd();
        });
        try {
            let header: Record<string, string> = {
                'User-Agent': ApiConstants.userAgent,
                'Referer': ApiConstants.biliBase
            };
            if (range.length > 0) {
                header['Range'] = range;
            }
            LocalDashServer.armSegmentIdle(ctx, true);
            let code: number = await req.requestInStream(target, {
                method: http.RequestMethod.GET,
                header: header,
                readTimeout: 120000,
                connectTimeout: 10000
            });
            if (ctx.clientClosed) {
                return LocalDashServer.STREAM_DONE;
            }
            if (code !== 200 && code !== 206) {
                BLog.w('LocalDashServer: upstream status ' + code + ', url=' + target.substring(0, 80));
                if (ctx.headCommitted) {
                    // 已向客户端写出（误判为媒体）：只能断连交由播放器重试
                    ctx.abortStream();
                    return LocalDashServer.STREAM_DONE;
                }
                ctx.discardForRetry();
                return LocalDashServer.STREAM_RETRY;
            }
            if (mediaSuspect) {
                // 2xx 但内容类型存疑被丢弃：未写出任何字节，可安全重试（强制提交）
                ctx.discardForRetry();
                return LocalDashServer.STREAM_RETRY_COMMIT;
            }
            if (!ctx.headCommitted) {
                // 响应头事件缺失兜底：此刻响应码已确认 2xx，直接补写响应头接力排空
                LocalDashServer.armSegmentIdle(ctx, false);
                let contentLength: string = LocalDashServer.extractHeaderValue(headersJson, 'content-length');
                ctx.chunked = contentLength.length === 0;
                let declaredBytes: number = parseInt(contentLength);
                if (!isNaN(declaredBytes) && declaredBytes > 0) {
                    LocalDashServer.setSegmentTotal(ctx.statId, declaredBytes);
                }
                ctx.commitHead(LocalDashServer.buildSegmentResponseHead(headersJson, range));
            }
            // 正常路径：响应头已写、数据块经串行队列即时转发；dataEnd 已/将触发收尾
            return LocalDashServer.STREAM_DONE;
        } catch (err) {
            if (ctx.clientClosed) {
                // 空闲止损已断开客户端：重试无意义，且不可回 502
                return LocalDashServer.STREAM_DONE;
            }
            // 上游连接失败/超时/中断：首字节前可重试，已写出则断连交由播放器
            let committed: boolean = ctx.headCommitted;
            if (committed) {
                ctx.abortStream();
                BLog.w('LocalDashServer: upstream failed after commit, close client for player retry');
                return LocalDashServer.STREAM_DONE;
            }
            ctx.discardForRetry();
            BLog.w('LocalDashServer: upstream exception: ' + JSON.stringify(err));
            return LocalDashServer.STREAM_RETRY;
        }
    }

    /**
     * 构造发往客户端的分段响应头：
     * 上游带 Content-Length 时直传（免 chunked），缺失时用 Transfer-Encoding: chunked；
     * 带 Range 请求且上游返回 Content-Range 时按 206 直传。
     */
    private static buildSegmentResponseHead(headersJson: string, rangeRequested: string): string {
        let contentType: string = LocalDashServer.extractHeaderValue(headersJson, 'content-type');
        let contentRange: string = LocalDashServer.extractHeaderValue(headersJson, 'content-range');
        let contentLength: string = LocalDashServer.extractHeaderValue(headersJson, 'content-length');
        let status: number = (rangeRequested.length > 0 && contentRange.length > 0) ? 206 : 200;
        let statusText: string = status === 206 ? 'Partial Content' : 'OK';
        let headStr: string = 'HTTP/1.1 ' + status + ' ' + statusText + '\r\n'
            + 'Content-Type: ' + (contentType.length > 0 ? contentType : 'application/octet-stream') + '\r\n';
        if (contentLength.length > 0) {
            headStr += 'Content-Length: ' + contentLength + '\r\n';
        } else {
            headStr += 'Transfer-Encoding: chunked\r\n';
        }
        if (contentRange.length > 0) {
            headStr += 'Content-Range: ' + contentRange + '\r\n';
        }
        headStr += 'Connection: close\r\n\r\n';
        return headStr;
    }

    /**
     * 疑似错误响应判定：B 站 CDN 错误响应（如 403 签名过期）内容类型为 text/xml/json/html；
     * 正常分段为 video/mp4、audio/mp4、application/octet-stream（缺失内容类型亦按媒体放行）。
     */
    private static isSuspectContentType(headersJson: string): boolean {
        let contentType: string = LocalDashServer.extractHeaderValue(headersJson, 'content-type').toLowerCase();
        if (contentType.length === 0) {
            return false;
        }
        return contentType.startsWith('text/') || contentType.indexOf('json') >= 0
            || contentType.indexOf('xml') >= 0 || contentType.indexOf('html') >= 0;
    }

    /** 从 MPD 请求路径提取会话标识：/dash.mpd?sid={sid} */
    private static extractSidFromMpdPath(path: string): string {
        if (!path.startsWith(LocalDashServer.MPD_SID_PREFIX)) {
            return '';
        }
        let sid: string = path.substring(LocalDashServer.MPD_SID_PREFIX.length);
        let ampIdx: number = sid.indexOf('&');
        if (ampIdx >= 0) {
            sid = sid.substring(0, ampIdx);
        }
        try {
            return decodeURIComponent(sid);
        } catch (err) {
            return sid;
        }
    }

    private sendSimpleResponse(client: socket.TCPSocketConnection, status: number, reason: string): void {
        let headStr: string = 'HTTP/1.1 ' + status + ' ' + reason + '\r\n'
            + 'Content-Length: 0\r\n'
            + 'Connection: close\r\n\r\n';
        this.sendHttpBody(client, headStr, new ArrayBuffer(0));
    }

    private sendHttpBody(client: socket.TCPSocketConnection, headStr: string, body: ArrayBuffer): void {
        let encoder: util.TextEncoder = new util.TextEncoder();
        let head: Uint8Array = encoder.encodeInto(headStr);
        let total: number = head.byteLength + body.byteLength;
        let ab: ArrayBuffer = new ArrayBuffer(total);
        let all: Uint8Array = new Uint8Array(ab);
        all.set(head, 0);
        all.set(new Uint8Array(body), head.byteLength);
        let sendOpts: socket.TCPSendOptions = { data: ab };
        client.send(sendOpts).then(() => {
            LocalDashServer.closeQuietly(client);
        }, (err: BusinessError) => {
            BLog.w('LocalDashServer: send failed ' + err.code);
            LocalDashServer.closeQuietly(client);
        });
    }

    private static extractHost(url: string): string {
        let schemeIdx: number = url.indexOf('://');
        if (schemeIdx < 0) {
            return '';
        }
        let rest: string = url.substring(schemeIdx + 3);
        let endIdx: number = rest.length;
        let cutChars: string[] = ['/', '?', '#'];
        for (let i: number = 0; i < cutChars.length; i++) {
            let idx: number = rest.indexOf(cutChars[i]);
            if (idx >= 0 && idx < endIdx) {
                endIdx = idx;
            }
        }
        let hostPart: string = rest.substring(0, endIdx);
        let authorityLower: string = hostPart.toLowerCase();
        if (!/^[a-z0-9.-]+(:[0-9]+)?$/.test(authorityLower)) {
            return '';
        }
        let atIdx: number = hostPart.lastIndexOf('@');
        if (atIdx >= 0) {
            hostPart = hostPart.substring(atIdx + 1);
        }
        let colonIdx: number = hostPart.indexOf(':');
        if (colonIdx >= 0) {
            hostPart = hostPart.substring(0, colonIdx);
        }
        return hostPart.toLowerCase();
    }

    private isHostAllowed(host: string): boolean {
        if (host.length === 0) {
            return false;
        }
        if (!/^[a-z0-9.-]+$/.test(host)) {
            return false;
        }
        // 动态白名单：全部活跃会话的源 host 并集（分段不区分会话，分段 URL 由各会话 MPD 内嵌天然隔离）
        let sessionList: DashProxySession[] = [];
        this.sessions.forEach((session: DashProxySession) => {
            sessionList.push(session);
        });
        for (let i: number = 0; i < sessionList.length; i++) {
            if (sessionList[i].allowedHosts.has(host)) {
                return true;
            }
        }
        // 静态后缀列表保留作基础防线
        let suffixes: string[] = LocalDashServer.ALLOWED_HOST_SUFFIXES;
        for (let i: number = 0; i < suffixes.length; i++) {
            let suffix: string = suffixes[i];
            if (host === suffix.substring(1) || host.endsWith(suffix)) {
                return true;
            }
        }
        return false;
    }

    private static extractHeaderValue(headerJson: string, name: string): string {
        let lower: string = headerJson.toLowerCase();
        let key: string = '"' + name + '":';
        let idx: number = lower.indexOf(key);
        if (idx < 0) {
            return '';
        }
        let valStart: number = headerJson.indexOf('"', idx + key.length);
        if (valStart < 0) {
            return '';
        }
        let valEnd: number = headerJson.indexOf('"', valStart + 1);
        if (valEnd < 0) {
            return '';
        }
        return headerJson.substring(valStart + 1, valEnd);
    }

    /** 拷贝 Uint8Array 为独立 ArrayBuffer（SegmentStreamContext 同文件内共用，故不设 private） */
    static copyToArrayBuffer(u8: Uint8Array): ArrayBuffer {
        let ab: ArrayBuffer = new ArrayBuffer(u8.byteLength);
        new Uint8Array(ab).set(u8);
        return ab;
    }

    /** 静默关闭客户端连接（SegmentStreamContext 同文件内共用，故不设 private） */
    static closeQuietly(client: socket.TCPSocketConnection): void {
        try {
            client.close().catch((err: BusinessError) => {
                BLog.w('LocalDashServer: close connection failed ' + err.code);
            });
        } catch (err) {
            BLog.w('LocalDashServer: close connection threw');
        }
    }

    private static closeServerQuietly(srv: socket.TCPSocketServer): void {
        try {
            srv.close().catch((err: BusinessError) => {
                BLog.w('LocalDashServer: close server failed ' + err.code);
            });
        } catch (err) {
            BLog.w('LocalDashServer: close server threw');
        }
    }
}
