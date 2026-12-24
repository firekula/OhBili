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

import router from '@ohos.router';
import { SearchBar } from '@ohos/common';
import { RankingItem } from '@ohos/common';
import { ApiManager } from '@ohos/common';
import { SearchHistoryStore } from '@ohos/common';
import { theme } from '@ohos/common';

@Entry
@Component
struct SearchPage {
  /** 沉浸式避让：状态栏高度（vp），PhoneAbility 启动写入并随 avoidAreaChange 更新 */
  @StorageProp('ohBiliStatusBarPad') statusBarPad: number = 0;
  /** 沉浸式避让：导航条/三键栏高度（vp） */
  @StorageProp('ohBiliNavBarPad') navBarPad: number = 0;

  @State rankings: Array<RankingItem> = []
  @State histories: Array<string> = []
  private defaultKeyword = router.getParams()["defaultKeyword"]

  aboutToAppear() {
    ApiManager.getInstance().requestRanking().then((resp) => {
      this.rankings = resp.data.list;
    });
  }

  onPageShow() {
    // 搜索页常驻栈中：每次回到本页重新加载历史（含从结果页返回后的最新记录）
    this.loadHistory();
  }

  private loadHistory(): void {
    SearchHistoryStore.list().then((list: Array<string>) => {
      this.histories = list;
    });
  }

  private goSearch(keyword: string): void {
    if (keyword == null || keyword === '') {
      return;
    }
    SearchHistoryStore.add(keyword).catch(() => {
    });
    router.pushUrl({ url: 'pages/SearchResult', params: { keyword: keyword } });
  }

  private clearHistory(): void {
    SearchHistoryStore.clear().then(() => {
      this.histories = [];
    });
  }

  build() {
    Column() {
      SearchBar({placeholder: this.defaultKeyword})
      if (this.histories.length > 0) {
        Row() {
          Text('搜索历史')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Blank()
          Text('清空')
            .fontSize(13)
            .fontColor(theme.textSecondary)
            .onClick(() => {
              this.clearHistory();
            })
        }.width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 8 })

        Flex({ wrap: FlexWrap.Wrap }) {
          // 最多展示 10 条：搜索页无滚动容器，历史区过高会把热搜榜挤出屏幕
          ForEach(this.histories.slice(0, 10), (keyword: string) => {
            Text(keyword)
              .fontSize(13)
              .fontColor(theme.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 180 })
              .backgroundColor(theme.surfaceSoft)
              .borderRadius(14)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .margin({ right: 8, bottom: 8 })
              .onClick(() => {
                this.goSearch(keyword);
              })
          }, (keyword: string) => keyword)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      Row() {
        Text($r('app.string.bili_top_search'))
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
        Blank()
        Text("完整榜单").fontSize(14).fontColor(theme.textSecondary).onClick(() => {
          router.pushUrl({ url: 'pages/TopSearch', params: { rankings: this.rankings } });
        })
      }.width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 8 })
      Grid() {
        ForEach(this.rankings.slice(0, 10), (item: RankingItem) => {
          GridItem() {
            Flex({ direction: FlexDirection.Row }) {
              Text(item.keyword).maxLines(1)
                .fontSize(14)
                .textOverflow({overflow: TextOverflow.Ellipsis})
              if (item.icon != undefined && item.icon != "") {
                Image(item.icon)
                  .height(16)
                  .margin({left: 4})
              }
            }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }.onClick(() => {
            this.goSearch(item.keyword);
          })
        }, (item: RankingItem) => item.keyword)
      }.columnsTemplate('1fr 1fr')
      .width('100%')

    }.width('100%').alignItems(HorizontalAlign.Start)
    .padding({ top: this.statusBarPad, bottom: this.navBarPad })
  }
}