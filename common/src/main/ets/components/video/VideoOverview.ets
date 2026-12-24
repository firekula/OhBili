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

import { VideoInfoView } from './VideoRelated';
import { VideoTopBar } from './VideoTopBar';
import { SeasonCard } from './SeasonCard';
import { PopularItemView } from '../home/PopularItem';
import { BaseVideo } from './../../model/response/Response';
import { UgcSeason, UgcSeasonEpisode } from './../../model/response/ViewResponse';
import { DataSourceManager } from './../../model/DataSourceManager';
import { theme } from '../../theme/ThemeManager';

@Component
export struct VideoOverview {
  @Link vInfo: BaseVideo;
  @Link isFollowing: boolean;
  @Link fansCount: number;
  @Link archiveCount: number;
  @Link isLiked: boolean;
  @Link isCoined: boolean;
  /** 视频合集（无合集为 null，不渲染合集卡片） */
  @Prop season: UgcSeason | null = null;
  /** 合集选集点击回调（选集切集接线由页面实现） */
  onSeasonEpisodeTap: (ep: UgcSeasonEpisode) => void = (ep: UgcSeasonEpisode) => {
  };
  scroller: Scroller = new Scroller();
  @State dataList: BaseVideo[] = [];

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      List({ scroller: this.scroller }) {
        LazyForEach(DataSourceManager.getRelatedSource(this.vInfo.bvid), (item: BaseVideo, index: number) => {
          ListItem() {
            if (index == 0) {
              VideoInfoView({ vInfo: $vInfo, isFollowing: $isFollowing, fansCount: $fansCount, archiveCount: $archiveCount })
            } else if (index == 1) {
              VideoTopBar({ vInfo: $vInfo, isLiked: $isLiked, isCoined: $isCoined })
            } else if (index == 2) {
              // 第 2 项相关视频上方插入合集卡片（无合集不渲染，相关视频不丢失）
              Column() {
                if (this.season != null) {
                  SeasonCard({ season: this.season, vInfo: $vInfo, onEpisodeTap: this.onSeasonEpisodeTap })
                    .margin({ left: 12, right: 12, top: 4, bottom: 4 })
                }
                Column() {
                  Flex().width('100%').height(1)
                    .backgroundColor(theme.divider)
                  PopularItemView({ item: item })
                }.padding({ left: 16, right: 16 })
              }
            } else {
              Column() {
                Flex().width('100%').height(1)
                  .backgroundColor(theme.divider)
                PopularItemView({ item: item })
              }.padding({ left: 16, right: 16 })
            }
          }
        }, item => item.bvid)
      }
      .nestedScroll({
        scrollForward: NestedScrollMode.PARENT_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
      .scrollBar(BarState.Off)
    }.width('100%').height('100%')
  }
}