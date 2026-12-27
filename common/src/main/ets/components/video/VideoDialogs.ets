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

import { ApiManager } from '../../network/ApiManager';
import { StringUtil } from '../../utils/StringUtil';
import { theme } from '../../theme/ThemeManager';
import { SpatialMaterial } from '../../spatial/SpatialMaterial';
import { FavFolder, FavFolderData } from '../../model/response/FavFolderResponse';
import { PlayUrlResponse } from '../../model/response/PlayUrlResponse';

/**
 * 收藏夹多选弹窗：fav_state 预勾选，确认时 favDeal 提交 add/del 差集；
 * 成功后回调 onResult(anyChecked) 更新收藏态。
 */
@CustomDialog
export struct FavFolderDialog {
  controller?: CustomDialogController;
  private aid: number = 0;
  onResult: (fav: boolean) => void = () => {
  };
  @State folders: FavFolder[] = [];
  @State checked: boolean[] = [];
  @State loading: boolean = true;
  @State loadFailed: boolean = false;
  private originalChecked: boolean[] = [];
  private materialOn: boolean = SpatialMaterial.isSupported();

  aboutToAppear() {
    this.loadFolders();
  }

  build() {
    Column() {
      Text('选择收藏夹')
        .fontSize(16)
        .fontColor(theme.textPrimary)
        .fontWeight(FontWeight.Medium)
        .margin({ top: 16, bottom: 8 })

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(32)
            .height(32)
            .margin({ top: 24, bottom: 24 })
        }
      } else if (this.loadFailed) {
        Column() {
          Text('收藏夹加载失败').fontSize(14).fontColor(theme.textSecondary).margin({ top: 16 })
          Text('重试').fontSize(14).fontColor(theme.brandPrimary).padding(8).margin({ top: 4 }).onClick(() => {
            this.loadFolders();
          })
        }
      } else if (this.folders.length == 0) {
        Column() {
          Text('暂无收藏夹').fontSize(14).fontColor(theme.textSecondary).margin({ top: 16, bottom: 16 })
        }
      } else {
        Scroll() {
          Column() {
            ForEach(this.folders, (folder: FavFolder, index: number) => {
              Row() {
                Text(this.checked[index] ? '✓' : '')
                  .fontSize(14)
                  .fontColor(theme.brandPrimary)
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .border({ width: 1, color: this.checked[index] ? theme.brandPrimary : theme.border })
                  .textAlign(TextAlign.Center)

                Column() {
                  Text(folder.title ?? '')
                    .fontSize(14)
                    .fontColor(theme.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(StringUtil.generateCN(folder.media_count ?? 0) + '个内容')
                    .fontSize(11)
                    .fontColor(theme.textTertiary)
                    .margin({ top: 2 })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                .margin({ left: 12 })
              }
              .width('100%')
              .padding({ top: 10, bottom: 10, left: 16, right: 16 })
              .onClick(() => {
                this.checked[index] = !this.checked[index];
              })
            }, (folder: FavFolder, index: number) => 'folder_' + (folder.id ?? 0) + '_' + this.checked[index])
          }
          .width('100%')
        }
        .constraintSize({ maxHeight: 320 })
        .scrollBar(BarState.Auto)
      }

      Divider().margin({ top: 8 })

      Row() {
        Text('取消')
          .fontSize(15)
          .fontColor(theme.textMid)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 12 })
          .onClick(() => {
            this.controller.close();
          })
        Divider().vertical(true).height(24)
        Text('收藏')
          .fontSize(15)
          .fontColor(theme.brandPrimary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 12 })
          .onClick(() => {
            this.confirmDeal();
          })
      }
      .width('100%')
    }
    .width('92%')
    .borderRadius(16)
    .backgroundColor(this.materialOn ? Color.Transparent : theme.surfaceElevated)
    .padding({ bottom: 8 })
  }

  private loadFolders(): void {
    this.loading = true;
    this.loadFailed = false;
    let mid: number = Number(AppStorage.get<string>('ohBiliDedeUserId') ?? '0');
    ApiManager.getInstance().requestFavFolders(mid, this.aid).then((data: FavFolderData | null) => {
      this.loading = false;
      if (data == null || data.list == null) {
        this.loadFailed = true;
        return;
      }
      this.folders = data.list;
      let checkedArr: boolean[] = [];
      let origArr: boolean[] = [];
      this.folders.forEach((folder: FavFolder) => {
        let fav: boolean = (folder.fav_state ?? 0) == 1;
        checkedArr.push(fav);
        origArr.push(fav);
      });
      this.checked = checkedArr;
      this.originalChecked = origArr;
    }).catch(() => {
      this.loading = false;
      this.loadFailed = true;
    });
  }

  /**
   * 确认收藏：favDeal 提交勾选差集（add=新勾选，del=取消勾选）
   */
  private confirmDeal(): void {
    let addIds: number[] = [];
    let delIds: number[] = [];
    let anyChecked: boolean = false;
    for (let i = 0; i < this.folders.length; i++) {
      let mediaId: number = this.folders[i].id ?? 0;
      if (mediaId <= 0) {
        continue;
      }
      if (this.checked[i]) {
        anyChecked = true;
        if (!this.originalChecked[i]) {
          addIds.push(mediaId);
        }
      } else {
        if (this.originalChecked[i]) {
          delIds.push(mediaId);
        }
      }
    }
    if (addIds.length == 0 && delIds.length == 0) {
      // 无变更：直接关闭
      this.controller.close();
      if (this.onResult != null) {
        this.onResult(anyChecked);
      }
      return;
    }
    ApiManager.getInstance().favDeal(this.aid, addIds, delIds).then((ok: boolean) => {
      if (ok) {
        this.showToast(anyChecked ? '收藏成功' : '已取消收藏');
        this.controller.close();
        if (this.onResult != null) {
          this.onResult(anyChecked);
        }
      } else {
        this.showToast('收藏操作失败，请重试');
      }
    }).catch(() => {
      this.showToast('收藏操作失败，请重试');
    });
  }

  private showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }
}

/**
 * 清晰度选择弹窗（缓存用）：已登录走 WBI DASH 线路拉全量档位表（1080P+），
 * 未登录/失败回退匿名 playurl（封顶 720P），
 * 点选某一档后回调 onSelected(qn, desc) 并关闭。
 */
@CustomDialog
export struct QualitySelectDialog {
  controller?: CustomDialogController;
  private bvid: string = '';
  private cid: number = 0;
  onSelected: (qn: number, desc: string) => void = () => {
  };
  @State qualities: number[] = [];
  @State descriptions: string[] = [];
  @State loading: boolean = true;
  @State loadFailed: boolean = false;
  private materialOn: boolean = SpatialMaterial.isSupported();

  aboutToAppear() {
    this.loadQualities();
  }

  build() {
    Column() {
      Text('选择清晰度')
        .fontSize(16)
        .fontColor(theme.textPrimary)
        .fontWeight(FontWeight.Medium)
        .margin({ top: 16, bottom: 8 })

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(32)
            .height(32)
            .margin({ top: 24, bottom: 24 })
        }
      } else if (this.loadFailed) {
        Column() {
          Text('清晰度加载失败').fontSize(14).fontColor(theme.textSecondary).margin({ top: 16 })
          Text('重试').fontSize(14).fontColor(theme.brandPrimary).padding(8).margin({ top: 4 }).onClick(() => {
            this.loadQualities();
          })
        }
      } else if (this.qualities.length == 0) {
        Column() {
          Text('暂无可用清晰度').fontSize(14).fontColor(theme.textSecondary).margin({ top: 16, bottom: 16 })
        }
      } else {
        Scroll() {
          Column() {
            ForEach(this.descriptions, (desc: string, index: number) => {
              Row() {
                Text(desc)
                  .fontSize(14)
                  .fontColor(theme.textPrimary)
                  .layoutWeight(1)
                Text('缓存')
                  .fontSize(12)
                  .fontColor(theme.brandPrimary)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .onClick(() => {
                this.selectQuality(index);
              })
            })
          }
        }
        .constraintSize({ maxHeight: 300 })
      }
    }
    .width('100%')
    .borderRadius(12)
    .backgroundColor(this.materialOn ? Color.Transparent : theme.surfaceElevated)
    .padding({ bottom: 16 })
  }

  /**
   * 加载可用清晰度列表：已登录走 WBI DASH 线路（qn=120 拉全量档位表，解锁 1080P+），
   * 未登录或登录线路失败回退匿名 playurl（封顶 720P）
   */
  private loadQualities(): void {
    this.loading = true;
    this.loadFailed = false;
    let loggedIn: boolean = AppStorage.get<boolean>('isOhBiliLoggedIn') ?? false;
    if (!loggedIn) {
      this.loadQualitiesFallback();
      return;
    }
    ApiManager.getInstance().requestPlayUrlWbiDash(this.bvid, this.cid, 120)
      .then((resp: PlayUrlResponse | null) => {
        if (resp == null || resp.data == null || resp.data.accept_quality == null
          || resp.data.accept_quality.length == 0) {
          this.loadQualitiesFallback();
          return;
        }
        this.applyQualities(resp.data.accept_quality, resp.data.accept_description);
      })
      .catch(() => {
        this.loadQualitiesFallback();
      });
  }

  /**
   * 匿名 playurl 拉档位表（兜底线路）
   */
  private loadQualitiesFallback(): void {
    ApiManager.getInstance().requestPlayUrl(this.bvid, this.cid)
      .then((response: PlayUrlResponse) => {
        this.loading = false;
        if (response == null || response.data == null
          || response.data.accept_quality == null || response.data.accept_quality.length == 0) {
          this.loadFailed = true;
          return;
        }
        this.applyQualities(response.data.accept_quality, response.data.accept_description);
      }).catch(() => {
        this.loading = false;
        this.loadFailed = true;
      });
  }

  /**
   * 应用档位表：描述缺失或不匹配时以 qn 值兜底
   */
  private applyQualities(qualities: number[], descriptions: string[]): void {
    this.loading = false;
    this.qualities = qualities;
    if (descriptions != null && descriptions.length == qualities.length) {
      this.descriptions = descriptions;
    } else {
      let descs: string[] = [];
      qualities.forEach(qn => {
        descs.push(qn + 'P');
      });
      this.descriptions = descs;
    }
  }

  /**
   * 点选清晰度：回调并关闭
   */
  private selectQuality(index: number): void {
    let qn: number = this.qualities[index];
    let desc: string = this.descriptions[index];
    this.controller.close();
    if (this.onSelected != null) {
      this.onSelected(qn, desc);
    }
  }
}
