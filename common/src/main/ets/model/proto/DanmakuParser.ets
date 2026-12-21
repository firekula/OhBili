/*
 * Copyright (C) 2022 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { BaseDanmaku } from '@ohos/danmakuflamemaster';
import { Duration } from '@ohos/danmakuflamemaster';
import { IDisplayer } from '@ohos/danmakuflamemaster';
import { SpecialDanmaku } from '@ohos/danmakuflamemaster';
import { Danmakus } from '@ohos/danmakuflamemaster';
import { BaseDanmakuParser } from '@ohos/danmakuflamemaster';
import { DanmakuFactory } from '@ohos/danmakuflamemaster';
import { DanmakuUtils } from '@ohos/danmakuflamemaster';
import { IDanmakus, ST_BY_TIME } from '@ohos/danmakuflamemaster';
import { ResUtils } from '../../utils/ResUtils';

export class DanmakuParser extends BaseDanmakuParser {
  protected mDispScaleX: number;
  protected mDispScaleY: number;

  parse(): IDanmakus {

    // 弹幕绝对字号（vp）：设置值为 vp，库内 font 按物理 px 绘制，这里换算成 px 烘焙
    let rawFontVp: string | undefined = AppStorage.get<string>("danmuFontPx");
    let danmuFontVp: string = rawFontVp ?? "25";
    let fontVp: number = Number.parseFloat(danmuFontVp);
    if (isNaN(fontVp) || fontVp <= 0) {
      fontVp = 25;
    }
    fontVp = Math.min(Math.max(fontVp, 1), 500);
    let fontPx: number = vp2px(fontVp);

    // 按当前渲染模式取颜色偏好：描边色/投影色，'-1' 表示按文字亮度自动黑白
    let renderStyle: string = AppStorage.get<string>('danmuRenderStyle') ?? '描边';
    let colorPref: string = renderStyle === '投影'
      ? (AppStorage.get<string>('danmuShadowColor') ?? '自动')
      : (AppStorage.get<string>('danmuStrokeColor') ?? '自动');
    let fixedColor: number = ResUtils.danmakuColorValue(colorPref);

    if (this.mDataSource != null) {
      let result: Danmakus = new Danmakus({
        sortType: ST_BY_TIME,
        duplicateMergingEnabled: false,
        baseComparator: this.mContext.getBaseComparator()
      })

      this.mDataSource.data().forEach((sourceItem) => {
        let item = this.mContext.mDanmakuFactory.createDanmakuByContext(Number(sourceItem.DanmakuType), this.mContext)
        if (item != null) {
          item.setTime(Number.parseFloat(sourceItem.time));
          // 源字号按基准 25 等比换算到当前 px 字号（保留小/标准弹幕相对差异）
          item.textSize = Number.parseFloat(sourceItem.textSize) * fontPx / 25;
          item.textColor = Number(sourceItem.textColor);
          item.textShadowColor = fixedColor >= 0 ? fixedColor : Number(sourceItem.textShadowColor);


          item.text = sourceItem.text;
          item.index = Number(sourceItem.index);
          DanmakuUtils.fillText(item, item.text);
          if (Number(sourceItem.DanmakuType) == BaseDanmaku.TYPE_SPECIAL) {
            item.duration = new Duration(Number.parseFloat(sourceItem.duration));
            item.rotationZ = Number.parseFloat(sourceItem.rotationZ);
            item.rotationY = Number.parseFloat(sourceItem.rotationY);

            this.mContext.mDanmakuFactory.fillTranslationData(item,
              Number.parseFloat(sourceItem.beginX),
              Number.parseFloat(sourceItem.beginY),
              Number.parseFloat(sourceItem.endX),
              Number.parseFloat(sourceItem.endY),
              Number.parseFloat(sourceItem.translationDuration),
              Number.parseFloat(sourceItem.translationStartDelay),
              this.mDispScaleX, this.mDispScaleY);
            this.mContext.mDanmakuFactory.fillAlphaData(item,
              Number(sourceItem.beginAlpha),
              Number(sourceItem.endAlpha),
              Number.parseFloat(sourceItem.alphaDuration));
            (<SpecialDanmaku> item).isQuadraticEaseOut = Boolean(sourceItem.isQuadraticEaseOut)

          }

        }

        if (item.text != null) {
          if (item.duration != null) {
            item.setTimer(this.mTimer);
            item.flags = this.mContext.mGlobalFlagValues
            result.addItem(item)
          }
        }
      })
      return result
    }

  }

  setDisplayer(disp: IDisplayer) {
    super.setDisplayer(disp)
    this.mDispScaleX = this.mDispWidth / DanmakuFactory.BILI_PLAYER_WIDTH;
    this.mDispScaleY = this.mDispHeight / DanmakuFactory.BILI_PLAYER_HEIGHT;
    return this
  }
}