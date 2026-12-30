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

import { ReplyEmote, ReplyMember } from './../../model/response/ReplyResponse';
import { DynamicRichTextNode } from './../../model/response/DynamicFeedResponse';
import { theme } from '../../theme/ThemeManager';
import { DEFAULT_EMOTES } from './DefaultEmotes';

/** 富文本分段类型 */
export enum RichSegKind {
  Text = 0,
  Emote = 1,
  Link = 2,
  At = 3,
  Video = 4
}

/** 富文本分段：文本 / 表情图片 / 链接 / @用户 / 视频（按 kind 区分） */
export interface ReplyTextSegment {
  key: string
  kind: RichSegKind
  text: string
  /** Emote 图片 URL（空=非表情段） */
  emoteUrl: string
  /** 是否为大表情（emote.size==2），尺寸放大渲染 */
  emoteBig: boolean
  /** Link 目标 URL（空=非链接段） */
  url: string
  /** At 目标 mid（0=无映射不可点） */
  mid: number
  /** Video 目标 bvid（空=非视频段） */
  bvid: string
}

/** 展开阈值：正文长于该值且开启 expandable 时显示「展开/收起」（与动态正文一致） */
const RICH_TEXT_EXPAND_THRESHOLD: number = 120;

/** URL 终止字符：空白与中英文标点/引号/括号 */
function isUrlStopChar(ch: string): boolean {
  if (ch === '' || ch === ' ') {
    return true;
  }
  return "，。；：！？、（）【】「」《》“”‘’…—\"'\n\t\r".indexOf(ch) >= 0;
}

/** @ 昵称终止字符：空白与中英文标点 */
function isAtStopChar(ch: string): boolean {
  if (ch === '' || ch === ' ') {
    return true;
  }
  return '：:，,。；;！!？?）)（(【】「」《》\n\t\r'.indexOf(ch) >= 0;
}

/** @ 起始边界：行首、空白或标点（避免把邮箱 a@b.com 识别为 @） */
function isAtBoundaryChar(ch: string): boolean {
  if (ch === '') {
    return true;
  }
  if (ch === ' ') {
    return true;
  }
  return "，。；：！？、（）【】「」《》“”‘’…—\"'\n\t\r:;,.!?(".indexOf(ch) >= 0;
}

/** 剔除 URL 尾部的成对/多余标点（保留 URL 内部的合法字符） */
function trimUrlTail(raw: string): string {
  let end: number = raw.length;
  while (end > 0) {
    let ch: string = raw.charAt(end - 1);
    if ('.,;:!?。，、；：！？\'"”’】》」'.indexOf(ch) >= 0) {
      end--;
      continue;
    }
    if (ch === ')') {
      let open: number = 0;
      let close: number = 0;
      for (let i = 0; i < end; i++) {
        let c: string = raw.charAt(i);
        if (c === '(') {
          open++;
        } else if (c === ')') {
          close++;
        }
      }
      if (close > open) {
        end--;
        continue;
      }
    }
    break;
  }
  return raw.substring(0, end);
}

/** BV 号判定：以 BV 开头且后续为字母数字 */
function parseBvid(raw: string): string {
  if (raw == null || raw.length < 3) {
    return '';
  }
  if (raw.substring(0, 2) !== 'BV') {
    return '';
  }
  for (let i = 2; i < raw.length; i++) {
    let c: string = raw.charAt(i);
    let isDigit: boolean = c >= '0' && c <= '9';
    let isUpper: boolean = c >= 'A' && c <= 'Z';
    let isLower: boolean = c >= 'a' && c <= 'z';
    if (!isDigit && !isUpper && !isLower) {
      return '';
    }
  }
  return raw;
}

/** 抽奖/投票/商品等节点即使带 jump_url 也不做跳转（与设计非目标一致） */
function isNonNavigableNodeType(type: string): boolean {
  if (type == null || type.length === 0) {
    return false;
  }
  let upper: string = type.toUpperCase();
  return upper.indexOf('VOTE') >= 0 || upper.indexOf('LOTTERY') >= 0 || upper.indexOf('GOODS') >= 0;
}

/** 构造分段（统一入口，保证字段齐全） */
function makeSegment(key: string, kind: RichSegKind, text: string, emoteUrl: string,
                     emoteBig: boolean, url: string, mid: number, bvid: string): ReplyTextSegment {
  let seg: ReplyTextSegment = {
    key: key,
    kind: kind,
    text: text,
    emoteUrl: emoteUrl,
    emoteBig: emoteBig,
    url: url,
    mid: mid,
    bvid: bvid
  };
  return seg;
}

/** 评论富文本解析：表情、URL、@昵称逐段切分；动态节点解析见 fromNodes */
export class ReplyTextParser {
  static parse(message: string, emote: Record<string, ReplyEmote> | null,
               members?: ReplyMember[] | null): ReplyTextSegment[] {
    let segments: ReplyTextSegment[] = [];
    if (message == null || message.length === 0) {
      return segments;
    }
    let midMap: Record<string, number> = {};
    if (members != null) {
      for (let i = 0; i < members.length; i++) {
        let member: ReplyMember = members[i];
        let uname: string = member.uname ?? '';
        if (uname === '') {
          continue;
        }
        let midNum: number = Number(member.mid ?? 0);
        midMap[uname] = Number.isNaN(midNum) ? 0 : midNum;
      }
    }
    let textStart: number = 0;
    let idx: number = 0;
    let segCount: number = 0;
    while (idx < message.length) {
      let ch: string = message.charAt(idx);
      if (ch === '[') {
        let closeIdx: number = message.indexOf(']', idx);
        if (closeIdx > idx) {
          let token: string = message.substring(idx, closeIdx + 1);
          let emoteItem: ReplyEmote | undefined = emote != null ? emote[token] : undefined;
          if (emoteItem == null) {
            let fallbackUrl: string | undefined = DEFAULT_EMOTES[token];
            if (fallbackUrl != null && fallbackUrl.length > 0) {
              emoteItem = { url: fallbackUrl, size: 1 };
            }
          }
          if (emoteItem != null && emoteItem.url != null && emoteItem.url.length > 0) {
            if (idx > textStart) {
              segments.push(makeSegment('t' + (segCount++), RichSegKind.Text,
                message.substring(textStart, idx), '', false, '', 0, ''));
            }
            let big: boolean = emoteItem.size === 2 ||
              (emoteItem.meta != null && emoteItem.meta.size === 2);
            segments.push(makeSegment('e' + (segCount++), RichSegKind.Emote,
              token, emoteItem.url, big, '', 0, ''));
            idx = closeIdx + 1;
            textStart = idx;
            continue;
          }
        }
      }
      if (ch === 'h' && (message.startsWith('http://', idx) || message.startsWith('https://', idx))) {
        let end: number = idx;
        while (end < message.length && !isUrlStopChar(message.charAt(end))) {
          end++;
        }
        let url: string = trimUrlTail(message.substring(idx, end));
        if (url.length > 0) {
          if (idx > textStart) {
            segments.push(makeSegment('t' + (segCount++), RichSegKind.Text,
              message.substring(textStart, idx), '', false, '', 0, ''));
          }
          segments.push(makeSegment('l' + (segCount++), RichSegKind.Link,
            url, '', false, url, 0, ''));
          idx = idx + url.length;
          textStart = idx;
          continue;
        }
      }
      if (ch === '@' && (idx === 0 || isAtBoundaryChar(message.charAt(idx - 1)))) {
        let end: number = idx + 1;
        while (end < message.length && !isAtStopChar(message.charAt(end))) {
          end++;
        }
        let name: string = message.substring(idx + 1, end);
        if (name.length > 0) {
          if (idx > textStart) {
            segments.push(makeSegment('t' + (segCount++), RichSegKind.Text,
              message.substring(textStart, idx), '', false, '', 0, ''));
          }
          let mid: number = midMap[name] ?? 0;
          segments.push(makeSegment('a' + (segCount++), RichSegKind.At,
            '@' + name, '', false, '', mid, ''));
          idx = end;
          textStart = idx;
          continue;
        }
      }
      idx++;
    }
    if (textStart < message.length) {
      segments.push(makeSegment('t' + (segCount++), RichSegKind.Text,
        message.substring(textStart), '', false, '', 0, ''));
    }
    return segments;
  }

  /** 动态正文节点解析（字段驱动，不依赖节点数字枚举）：话题不可点、@/BV 可点、链接走外链 */
  static fromNodes(nodes: DynamicRichTextNode[]): ReplyTextSegment[] {
    let segments: ReplyTextSegment[] = [];
    if (nodes == null || nodes.length === 0) {
      return segments;
    }
    let segCount: number = 0;
    for (let i = 0; i < nodes.length; i++) {
      let node: DynamicRichTextNode = nodes[i];
      let text: string = node.text ?? node.orig_text ?? '';
      let emojiUrl: string = node.emoji != null ? (node.emoji.url ?? '') : '';
      let jumpUrl: string = node.jump_url ?? '';
      let ridText: string = node.rid != null ? String(node.rid) : '';
      if (emojiUrl.length > 0) {
        let big: boolean = node.emoji != null && node.emoji.size === 2;
        segments.push(makeSegment('e' + (segCount++), RichSegKind.Emote,
          text, emojiUrl, big, '', 0, ''));
        continue;
      }
      let trimmed: string = text.trim();
      let isTopic: boolean = trimmed.length >= 2 && trimmed.startsWith('#') && trimmed.endsWith('#');
      if (!isTopic && text.startsWith('@')) {
        let midNum: number = Number(ridText);
        if (!Number.isNaN(midNum) && midNum > 0) {
          segments.push(makeSegment('a' + (segCount++), RichSegKind.At,
            text, '', false, '', midNum, ''));
          continue;
        }
      }
      if (!isTopic) {
        let bvid: string = parseBvid(text);
        if (bvid === '') {
          bvid = parseBvid(ridText);
        }
        if (bvid !== '') {
          segments.push(makeSegment('v' + (segCount++), RichSegKind.Video,
            text.length > 0 ? text : bvid, '', false, '', 0, bvid));
          continue;
        }
      }
      if (!isTopic && jumpUrl.length > 0 && !isNonNavigableNodeType(node.type ?? '')) {
        segments.push(makeSegment('l' + (segCount++), RichSegKind.Link,
          text.length > 0 ? text : jumpUrl, '', false, jumpUrl, 0, ''));
        continue;
      }
      if (text.length === 0) {
        continue;
      }
      if (segments.length > 0 && segments[segments.length - 1].kind === RichSegKind.Text) {
        segments[segments.length - 1].text += text;
        continue;
      }
      segments.push(makeSegment('t' + (segCount++), RichSegKind.Text,
        text, '', false, '', 0, ''));
    }
    return segments;
  }
}

/**
 * 富文本：文本 + [doge] 等 emote 表情内联渲染（ImageSpan），链接/@/视频逐段可点；
 * 可选展开/收起（评论长文与动态正文共用）。
 */
@Component
export struct ReplyTextView {
  private message: string = '';
  private emote: Record<string, ReplyEmote> | null = null;
  /** 动态正文节点（非空时优先于 message 解析） */
  private nodes: DynamicRichTextNode[] | null = null;
  /** @昵称 -> mid 映射（评论 content.members） */
  private members: ReplyMember[] | null = null;
  private fontSize: number = 16;
  /** 文字颜色，未传时用主题 textPrimary（渲染期取值，切皮肤即时变色） */
  private fontColor?: ResourceColor;
  /** 最大行数（0 = 不限） */
  private maxLines: number = 0;
  /** 前缀文本（楼中楼预览的用户名等），与前缀颜色配对使用 */
  private prefix: string = '';
  /** 前缀颜色，未传时用主题 textPrimary（渲染期取值，切皮肤即时变色） */
  private prefixColor?: ResourceColor;
  /** 开启长文展开/收起（超过阈值时显示按钮） */
  private expandable: boolean = false;
  /** 链接点击：调用方负责站内/外链路由 */
  private onLink: (url: string) => void = (url: string) => {
  };
  /** @用户点击：mid>0 时回调 */
  private onAt: (mid: number) => void = (mid: number) => {
  };
  /** 视频 BV 点击 */
  private onVideo: (bvid: string) => void = (bvid: string) => {
  };
  @State private expanded: boolean = false;

  build() {
    Column() {
      Text() {
        if (this.prefix.length > 0) {
          Span(this.prefix)
            .fontSize(this.fontSize)
            .fontColor(this.prefixColor ?? theme.textPrimary)
        }
        ForEach(this.segments(), (seg: ReplyTextSegment) => {
          if (seg.kind === RichSegKind.Emote) {
            ImageSpan(seg.emoteUrl)
              .width(seg.emoteBig ? this.fontSize * 2 : this.fontSize * 1.15)
              .height(seg.emoteBig ? this.fontSize * 2 : this.fontSize * 1.15)
              .verticalAlign(ImageSpanAlignment.CENTER)
          } else if (seg.kind === RichSegKind.Link || seg.kind === RichSegKind.Video
            || (seg.kind === RichSegKind.At && seg.mid > 0)) {
            Span(seg.text)
              .fontSize(this.fontSize)
              .fontColor(theme.brandSecondary)
              .onClick(() => {
                if (seg.kind === RichSegKind.Link) {
                  this.onLink(seg.url);
                } else if (seg.kind === RichSegKind.Video) {
                  this.onVideo(seg.bvid);
                } else {
                  this.onAt(seg.mid);
                }
              })
          } else if (seg.kind === RichSegKind.At) {
            Span(seg.text)
              .fontSize(this.fontSize)
              .fontColor(theme.brandSecondary)
          } else {
            Span(seg.text)
              .fontSize(this.fontSize)
              .fontColor(this.fontColor ?? theme.textPrimary)
          }
        }, (seg: ReplyTextSegment) => seg.key)
      }
      .fontSize(this.fontSize)
      .fontColor(this.fontColor ?? theme.textPrimary)
      .width('100%')
      .textAlign(TextAlign.Start)
      .maxLines(this.lineLimit())
      .textOverflow({ overflow: this.expanded ? TextOverflow.None : TextOverflow.Ellipsis })
      if (this.expandable && this.contentLength() >= RICH_TEXT_EXPAND_THRESHOLD) {
        Text(this.expanded ? '收起' : '展开')
          .fontSize(12)
          .fontColor(theme.brandSecondary)
          .margin({ top: 4 })
          .onClick(() => {
            this.expanded = !this.expanded;
          })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private segments(): ReplyTextSegment[] {
    if (this.nodes != null && this.nodes.length > 0) {
      return ReplyTextParser.fromNodes(this.nodes);
    }
    return ReplyTextParser.parse(this.message, this.emote, this.members);
  }

  private lineLimit(): number {
    if (this.expanded) {
      return 100;
    }
    return this.maxLines > 0 ? this.maxLines : 100;
  }

  private contentLength(): number {
    if (this.nodes != null && this.nodes.length > 0) {
      let total: number = 0;
      for (let i = 0; i < this.nodes.length; i++) {
        let node: DynamicRichTextNode = this.nodes[i];
        total += (node.text ?? node.orig_text ?? '').length;
      }
      return total;
    }
    return this.message != null ? this.message.length : 0;
  }
}
