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

import { PullToRefresh, PullToRefreshOpt } from '../widget/PullToRefresh'
import { VideoInfoView } from './VideoRelated';
import { VideoTopBar } from './VideoTopBar';
import { SeasonCard } from './SeasonCard';
import { PopularItemView } from '../home/PopularItem';
import { BaseVideo } from './../../model/response/Response';
import { UgcSeason, UgcSeasonEpisode } from './../../model/response/ViewResponse';
import { DataSourceManager } from './../../model/DataSourceManager';
import { theme } from '../../theme/ThemeManager';

/** 相关列表骨架行 id（固定数量，静态灰块占位） */
const RELATED_SKELETON_IDS: number[] = [0, 1, 2, 3];

@Component
export struct VideoOverview {
  @Link @Watch('onVideoChanged') vInfo: BaseVideo;
  @Link isFollowing: boolean;
  @Link fansCount: number;
  @Link archiveCount: number;
  @Link isLiked: boolean;
  @Link isCoined: boolean;
  @Link mRelatedFailed: boolean;
  @Link mRelatedLoaded: boolean;
  @Prop headerExpanded: boolean = true;
  onReloadRelated: () => Promise<boolean> = () => {
    return new Promise<boolean>((resolve) => {
      resolve(false);
    });
  };
  /** 视频合集（无合集为 null，不渲染合集卡片） */
  @Prop season: UgcSeason | null = null;
  /** 合集选集点击回调（选集切集接线由页面实现） */
  onSeasonEpisodeTap: (ep: UgcSeasonEpisode) => void = (ep: UgcSeasonEpisode) => {
  };
  scroller: Scroller = new Scroller();
  @State dataList: BaseVideo[] = [];
  @State listEpoch: number = 0;
  private refreshOpt = new PullToRefreshOpt();

  aboutToAppear(): void {
    this.refreshOpt.enableRefresh = this.headerExpanded;
    this.refreshOpt.enableLoadMore = false;
  }

  private onVideoChanged(): void {
    this.listEpoch += 1;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.listEpoch % 2 === 0) {
        this.relatedListBlock()
      } else {
        this.relatedListBlock()
      }
    }.width('100%').height('100%')
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.refreshOpt.enableRefresh = this.headerExpanded;
      }
    })
  }

  @Builder
  private relatedListBlock() {
    PullToRefresh({
      data: $dataList,
      scroller: this.scroller,
      refreshOpt: this.refreshOpt,
      customList: (onItemClick: (item: BaseVideo, index: number) => void,
                   onListStatus: (isListStart: boolean, isListEnd: boolean) => void): void => {
        this.getRelatedListView(onListStatus);
      },
      onRefresh: () => {
        return this.onReloadRelated().then(() => '' as string);
      },
    })
      .width('100%')
      .height('100%')
  }

  /** 相关列表骨架行：左 50% 16:9 灰块 + 右两条灰条，对齐 PopularItemView 行高 */
  @Builder
  private relatedSkeletonRow() {
    Row() {
      Column()
        .width('50%')
        .aspectRatio(16 / 9)
        .borderRadius(4)
        .backgroundColor(theme.surfaceSoft)
      Column({ space: 10 }) {
        Column()
          .width('80%')
          .height(14)
          .borderRadius(4)
          .backgroundColor(theme.surfaceSoft)
        Column()
          .width('50%')
          .height(12)
          .borderRadius(4)
          .backgroundColor(theme.divider)
      }
      .width('50%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12 })
    }
    .width('100%')
    .margin({ top: 8, bottom: 8 })
  }

  @Builder
  private getRelatedListView(onListStatus: (isListStart: boolean, isListEnd: boolean) => void) {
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
      if (!this.mRelatedLoaded) {
        ForEach(RELATED_SKELETON_IDS, (id: number) => {
          ListItem() {
            this.relatedSkeletonRow()
          }
          .padding({ left: 16, right: 16 })
        }, (id: number) => 'relatedSk_' + id)
      }
      if (this.mRelatedFailed ||
        (this.mRelatedLoaded && DataSourceManager.getRelatedSource(this.vInfo.bvid).totalCount() <= 2)) {
        ListItem() {
          Column({ space: 10 }) {
            Text(this.mRelatedFailed ? '推荐加载失败' : '暂无推荐')
              .fontSize(15)
              .fontColor(theme.textTertiary)
            Button('重新加载')
              .fontSize(14)
              .width(160)
              .onClick(() => {
                this.onReloadRelated();
              })
          }
          .width('100%')
          .height(160)
          .justifyContent(FlexAlign.Center)
        }
      }
    }
    .width('100%')
    .height('100%')
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .scrollBar(BarState.Off)
    .onScrollIndex((start: number, end: number) => {
      onListStatus(start == 0,
        end == DataSourceManager.getRelatedSource(this.vInfo.bvid).totalCount() - 1)
    })
  }
}
