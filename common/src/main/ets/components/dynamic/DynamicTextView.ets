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

import { DynamicRichTextNode } from '../../model/response/DynamicFeedResponse';
import { NavHelper } from '../../utils/NavHelper';
import { LinkOpener } from '../../utils/LinkOpener';
import { theme } from '../../theme/ThemeManager';
import { ReplyTextView } from '../video/ReplyTextView';

/**
 * 动态文字内容：复用 ReplyTextView 渲染（富文本节点/表情/链接/@/BV），
 * 默认最多 6 行，超长折叠显示"展开"；空文本不渲染。
 */
@Component
export struct DynamicTextView {
  @Prop text: string;
  /** 富文本节点（module_dynamic.desc.rich_text_nodes），优先于纯文本渲染 */
  private nodes: DynamicRichTextNode[] | null = null;

  build() {
    if (this.hasContent()) {
      ReplyTextView({
        message: this.text ?? '',
        nodes: this.nodes,
        fontSize: 14,
        fontColor: theme.textPrimary,
        maxLines: 6,
        expandable: true,
        onLink: (url: string) => {
          LinkOpener.open(url, this.getUIContext());
        },
        onAt: (mid: number) => {
          NavHelper.goUserSpace(mid);
        },
        onVideo: (bvid: string) => {
          LinkOpener.openVideoBvid(bvid, this.getUIContext());
        }
      })
    }
  }

  private hasContent(): boolean {
    if (this.text != null && this.text !== '') {
      return true;
    }
    return this.nodes != null && this.nodes.length > 0;
  }
}
