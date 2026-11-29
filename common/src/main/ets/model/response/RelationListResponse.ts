import { BaseResponse } from './Response';

/**
 * x/relation/followers | x/relation/followings 粉丝/关注列表响应（pn/ps 分页，无需 WBI）
 */
export interface RelationListResponse extends BaseResponse<RelationListData> {};

export interface RelationListData {
  /** 粉丝/关注用户列表 */
  list: RelationUser[];
  /** 总数（判断翻尽） */
  total: number;
}

export interface RelationUser {
  mid: number;
  uname: string;
  face: string;
  sign: string;
  /** 关注关系属性：0 未关注 1 悄悄关注 2 关注 6 互相关注 */
  attribute: number;
}
