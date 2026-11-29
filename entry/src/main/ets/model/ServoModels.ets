/*
 * Copyright (c) 2026 成都市一颗优雅草科技有限公司
 * 官方网站: www.youyacao.com
 *
 * 作者: 成都市一颗优雅草科技有限公司
 * 本项目参与组员: 风雪一剑，卓伊凡
 * 卓伊凡抖音号：zhuoivan
 * 联系邮箱: 422108995@qq.com
 * 所属企业: 成都市一颗优雅草科技有限公司
 * 优雅草开源QQ交流群：929353806
 */
// 伺服同步 Demo 数据模型

export enum RunMode {
  SYNC_SPIN = 0, // 连续同步运转
  SINE_CAM = 1 // 正弦电子凸轮
}

export enum LinkState {
  OFFLINE = 0,
  CONNECTING = 1,
  ONLINE = 2
}

// 单轴实时快照（供 UI 刷新）
export interface AxisSnapshot {
  id: number
  cmdPosDeg: number
  encPosDeg: number
  speedRpm: number
  followErrMrad: number
  dlLatencyUs: number
  ulLatencyUs: number
  lossRatePercent: number
}

// 同步误差统计
export interface SyncStats {
  sampleCount: number
  durationMs: number
  errMaxMrad: number
  errMinMrad: number
  errMeanMrad: number
  errStdMrad: number
  errP95Mrad: number
}

// 星闪通信帧日志
export interface FrameLogEntry {
  timeMs: number
  dir: string // 'DL' 下发 | 'UL' 回传
  axisId: number
  frameType: string // 'POS_CMD' | 'ENC_FB'
  latencyUs: number
  ok: boolean
}

// 链路汇总
export interface LinkSummary {
  avgDlUs: number
  avgUlUs: number
  maxDlUs: number
  maxUlUs: number
  totalFrames: number
  droppedFrames: number
  lossRatePercent: number
}

// 角度归一化到 [-180, 180)
export function wrapDeg(deg: number): number {
  let d = deg % 360
  if (d >= 180) {
    d -= 360
  }
  if (d < -180) {
    d += 360
  }
  return d
}
