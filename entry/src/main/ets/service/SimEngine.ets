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
// 星闪 3 轴伺服同步模拟引擎
// 真实设备接入后，可将本引擎替换为真实星闪数据源（保持对外接口不变）
import { AxisSnapshot, FrameLogEntry, LinkState, LinkSummary, RunMode, SyncStats, wrapDeg } from '../model/ServoModels'

const AXIS_COUNT = 3
const CYCLE_MS = 1 // 控制周期 1ms（1kHz），模拟细粒度
const RECORD_EVERY = 2 // 每 2 个周期记录一次（500Hz 记录）
const DISPLAY_EVERY = 10 // 100Hz 刷新显示缓冲
const DISPLAY_MAX = 600 // 显示缓冲约 6s 窗口
const LOG_MAX = 400
const RECORD_MAX = 150000
const ERR_SAMPLE_MAX = 20000
const ACCEL_LIMIT = 30 // rad/s^2
const CAM_AMPLITUDE = 3.14159265 // rad
const BASE_NOISE = 0.00025 // rad
const BURST_NOISE = 0.004 // rad

// 标准高斯白噪声
function gauss(): number {
  const u = Math.max(1e-12, Math.random())
  const v = Math.random()
  return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * v)
}

// 单轴仿真状态（带宽、时延参数刻意差异化，制造真实同步误差）
class SimAxis {
  id: number
  cmdPos: number = 0
  encPos: number = 0
  prevEnc: number = 0
  encVel: number = 0
  bandwidth: number // 伺服等效一阶带宽 1/s
  dlBaseUs: number
  dlJitterUs: number
  ulBaseUs: number
  ulJitterUs: number
  dlNowUs: number = 0
  ulNowUs: number = 0
  frames: number = 0
  drops: number = 0
  dropHold: number = 0

  constructor(id: number, bandwidth: number, dlBaseUs: number, ulBaseUs: number) {
    this.id = id
    this.bandwidth = bandwidth
    this.dlBaseUs = dlBaseUs
    this.dlJitterUs = dlBaseUs * 0.35
    this.ulBaseUs = ulBaseUs
    this.ulJitterUs = ulBaseUs * 0.35
  }
}

export class SimEngine {
  private state: LinkState = LinkState.OFFLINE
  private running: boolean = false
  private mode: RunMode = RunMode.SYNC_SPIN
  private targetRps: number = 3
  private simTimeMs: number = 0
  private connectDeadlineMs: number = 0
  private burstUntilMs: number = 0
  private masterPos: number = 0
  private masterVel: number = 0
  private camPhase: number = 0
  private camFreqNow: number = 0
  private cycleCount: number = 0
  private carriedMs: number = 0
  private logRotate: number = 0
  private axes: SimAxis[] = []
  private followDisp: number[][] = [] // 各轴跟随误差 mrad，显示缓冲
  private syncDisp: number[] = [] // 同步误差 mrad，显示缓冲
  private lastSyncErrMrad: number = 0
  // 统计（Welford 增量）
  private statCount: number = 0
  private statMean: number = 0
  private statM2: number = 0
  private statMin: number = Number.MAX_VALUE
  private statMax: number = -Number.MAX_VALUE
  private statStartMs: number = 0
  private errSamples: number[] = []
  private p95Cache: number = 0
  private p95ComputedAtMs: number = -10000
  // CSV 原始记录
  private csvRows: string[] = []
  private csvTruncated: boolean = false
  // 通信日志与链路统计
  private logRing: FrameLogEntry[] = []
  private dlSumUs: number = 0
  private ulSumUs: number = 0
  private dlMaxUs: number = 0
  private ulMaxUs: number = 0
  private totalFrames: number = 0
  private droppedFrames: number = 0

  constructor() {
    this.axes.push(new SimAxis(0, 190, 180, 150))
    this.axes.push(new SimAxis(1, 152, 195, 158))
    this.axes.push(new SimAxis(2, 168, 188, 154))
    for (let i = 0; i < AXIS_COUNT; i++) {
      const buf: number[] = []
      this.followDisp.push(buf)
    }
    this.statStartMs = 0
  }

  getState(): LinkState {
    return this.state
  }

  isRunning(): boolean {
    return this.running
  }

  isOnline(): boolean {
    return this.state === LinkState.ONLINE
  }

  isCsvTruncated(): boolean {
    return this.csvTruncated
  }

  getSimTimeMs(): number {
    return this.simTimeMs
  }

  setMode(mode: RunMode): void {
    this.mode = mode
  }

  setTargetRps(rps: number): void {
    this.targetRps = rps
  }

  start(): void {
    if (this.state === LinkState.OFFLINE) {
      this.state = LinkState.CONNECTING
      this.connectDeadlineMs = this.simTimeMs + 1200
    } else if (this.state === LinkState.ONLINE) {
      this.running = true
    }
  }

  stop(): void {
    this.running = false
  }

  injectBurst(ms: number): void {
    this.burstUntilMs = this.simTimeMs + ms
  }

  resetStats(): void {
    this.statCount = 0
    this.statMean = 0
    this.statM2 = 0
    this.statMin = Number.MAX_VALUE
    this.statMax = -Number.MAX_VALUE
    this.errSamples = []
    this.csvRows = []
    this.csvTruncated = false
    this.statStartMs = this.simTimeMs
    this.p95Cache = 0
    this.p95ComputedAtMs = -10000
    this.dlSumUs = 0
    this.ulSumUs = 0
    this.dlMaxUs = 0
    this.ulMaxUs = 0
    this.totalFrames = 0
    this.droppedFrames = 0
    for (const ax of this.axes) {
      ax.frames = 0
      ax.drops = 0
    }
  }

  // 以真实流逝时间驱动仿真（UI 定时器调用）
  step(dtMs: number): void {
    if (dtMs <= 0) {
      return
    }
    this.carriedMs += Math.min(dtMs, 200)
    while (this.carriedMs >= CYCLE_MS) {
      this.carriedMs -= CYCLE_MS
      this.simTimeMs += CYCLE_MS
      this.simulateCycle()
    }
  }

  private simulateCycle(): void {
    this.cycleCount++
    if (this.state === LinkState.CONNECTING && this.simTimeMs >= this.connectDeadlineMs) {
      this.state = LinkState.ONLINE
      this.running = true
    }
    if (this.state !== LinkState.ONLINE) {
      return
    }
    const burst = this.simTimeMs < this.burstUntilMs
    const dtS = CYCLE_MS / 1000
    // 主轴速度规划（梯形加减速）
    let cmdMaster = 0
    if (this.mode === RunMode.SYNC_SPIN) {
      const targetVel = this.running ? 2 * Math.PI * this.targetRps : 0
      const dv = targetVel - this.masterVel
      const maxDv = ACCEL_LIMIT * dtS
      if (dv > maxDv) {
        this.masterVel += maxDv
      } else if (dv < -maxDv) {
        this.masterVel -= maxDv
      } else {
        this.masterVel = targetVel
      }
      this.masterPos += this.masterVel * dtS
      cmdMaster = this.masterPos
    } else {
      // 正弦凸轮：幅值固定 π rad，频率 = 目标速度的一半（行程换向）
      const targetFreq = this.running ? this.targetRps * 0.5 : 0
      const df = targetFreq - this.camFreqNow
      const maxDf = (ACCEL_LIMIT / (2 * Math.PI * CAM_AMPLITUDE)) * dtS
      if (df > maxDf) {
        this.camFreqNow += maxDf
      } else if (df < -maxDf) {
        this.camFreqNow -= maxDf
      } else {
        this.camFreqNow = targetFreq
      }
      this.camPhase += this.camFreqNow * dtS
      cmdMaster = CAM_AMPLITUDE * Math.sin(2 * Math.PI * this.camPhase)
    }
    // 各轴：星闪时延 / 丢帧 / 伺服一阶跟随
    const noiseSigma = burst ? BURST_NOISE : BASE_NOISE
    const latencyScale = burst ? 6 : 1
    const jitterScale = burst ? 8 : 1
    const dropP = burst ? 0.03 : 0.001
    for (const ax of this.axes) {
      ax.cmdPos = cmdMaster
      const dl = Math.max(40, ax.dlBaseUs * latencyScale + gauss() * ax.dlJitterUs * jitterScale)
      const ul = Math.max(40, ax.ulBaseUs * latencyScale + gauss() * ax.ulJitterUs * jitterScale)
      ax.dlNowUs = dl
      ax.ulNowUs = ul
      this.totalFrames++
      this.dlSumUs += dl
      this.ulSumUs += ul
      if (dl > this.dlMaxUs) {
        this.dlMaxUs = dl
      }
      if (ul > this.ulMaxUs) {
        this.ulMaxUs = ul
      }
      ax.frames++
      let dropped = false
      if (ax.dropHold > 0) {
        ax.dropHold--
        dropped = true
      } else if (Math.random() < dropP) {
        ax.dropHold = 2 + Math.floor(Math.random() * 3)
        dropped = true
      }
      if (dropped) {
        ax.drops++
        this.droppedFrames++
      } else {
        const err = ax.cmdPos - ax.encPos
        const approach = Math.min(1, ax.bandwidth * dtS)
        ax.encPos += err * approach + gauss() * noiseSigma * Math.sqrt(dtS)
      }
      ax.encVel = (ax.encPos - ax.prevEnc) / dtS
      ax.prevEnc = ax.encPos
    }
    // 同步误差：两两最大偏差（1:1 电子齿轮比）
    const e01 = Math.abs(this.axes[0].encPos - this.axes[1].encPos)
    const e02 = Math.abs(this.axes[0].encPos - this.axes[2].encPos)
    const e12 = Math.abs(this.axes[1].encPos - this.axes[2].encPos)
    const errMrad = Math.max(e01, Math.max(e02, e12)) * 1000
    this.lastSyncErrMrad = errMrad
    // 记录（运动中才记）
    const moving = this.mode === RunMode.SYNC_SPIN ? Math.abs(this.masterVel) > 0.05 : this.camFreqNow > 0.02
    if (moving && this.cycleCount % RECORD_EVERY === 0) {
      this.record(errMrad)
    }
    // 显示缓冲
    if (this.cycleCount % DISPLAY_EVERY === 0) {
      for (let i = 0; i < AXIS_COUNT; i++) {
        const buf = this.followDisp[i]
        buf.push((this.axes[i].encPos - this.axes[i].cmdPos) * 1000)
        if (buf.length > DISPLAY_MAX) {
          buf.shift()
        }
      }
      this.syncDisp.push(errMrad)
      if (this.syncDisp.length > DISPLAY_MAX) {
        this.syncDisp.shift()
      }
    }
    // 通信帧日志（限流）
    if (this.cycleCount % 15 === 0) {
      const ax = this.axes[this.logRotate % AXIS_COUNT]
      this.logRotate++
      this.pushLog('DL', ax.id, 'POS_CMD', ax.dlNowUs, true)
      this.pushLog('UL', ax.id, 'ENC_FB', ax.ulNowUs, ax.dropHold === 0)
    }
  }

  private record(errMrad: number): void {
    this.statCount++
    const d = errMrad - this.statMean
    this.statMean += d / this.statCount
    this.statM2 += d * (errMrad - this.statMean)
    if (errMrad < this.statMin) {
      this.statMin = errMrad
    }
    if (errMrad > this.statMax) {
      this.statMax = errMrad
    }
    this.errSamples.push(errMrad)
    if (this.errSamples.length > ERR_SAMPLE_MAX) {
      this.errSamples.shift()
    }
    if (this.csvRows.length < RECORD_MAX) {
      this.csvRows.push(this.buildCsvRow(errMrad))
    } else {
      this.csvTruncated = true
    }
  }

  private buildCsvRow(errMrad: number): string {
    const a0 = this.axes[0]
    const a1 = this.axes[1]
    const a2 = this.axes[2]
    return Math.round(this.simTimeMs).toString() + ',' +
      a0.cmdPos.toFixed(6) + ',' + a0.encPos.toFixed(6) + ',' +
      a1.cmdPos.toFixed(6) + ',' + a1.encPos.toFixed(6) + ',' +
      a2.cmdPos.toFixed(6) + ',' + a2.encPos.toFixed(6) + ',' +
      errMrad.toFixed(4) + ',' +
      Math.round(a0.dlNowUs).toString() + ',' + Math.round(a1.dlNowUs).toString() + ',' +
      Math.round(a2.dlNowUs).toString() + ',' +
      Math.round(a0.ulNowUs).toString() + ',' + Math.round(a1.ulNowUs).toString() + ',' +
      Math.round(a2.ulNowUs).toString()
  }

  private pushLog(dir: string, axisId: number, frameType: string, latencyUs: number, ok: boolean): void {
    const entry: FrameLogEntry = {
      timeMs: this.simTimeMs,
      dir: dir,
      axisId: axisId,
      frameType: frameType,
      latencyUs: Math.round(latencyUs),
      ok: ok
    }
    this.logRing.push(entry)
    if (this.logRing.length > LOG_MAX) {
      this.logRing.shift()
    }
  }

  private percentile95(): number {
    if (this.simTimeMs - this.p95ComputedAtMs < 1000 && this.p95ComputedAtMs >= 0) {
      return this.p95Cache
    }
    this.p95ComputedAtMs = this.simTimeMs
    if (this.errSamples.length === 0) {
      this.p95Cache = 0
      return 0
    }
    const sorted: number[] = []
    for (const v of this.errSamples) {
      sorted.push(v)
    }
    sorted.sort((a: number, b: number) => a - b)
    const idx = Math.min(sorted.length - 1, Math.floor(sorted.length * 0.95))
    this.p95Cache = sorted[idx]
    return this.p95Cache
  }

  currentSyncErrMrad(): number {
    return this.lastSyncErrMrad
  }

  snapshots(): AxisSnapshot[] {
    const list: AxisSnapshot[] = []
    for (const ax of this.axes) {
      const snap: AxisSnapshot = {
        id: ax.id,
        cmdPosDeg: wrapDeg(ax.cmdPos * 180 / Math.PI),
        encPosDeg: wrapDeg(ax.encPos * 180 / Math.PI),
        speedRpm: ax.encVel * 60 / (2 * Math.PI),
        followErrMrad: (ax.encPos - ax.cmdPos) * 1000,
        dlLatencyUs: Math.round(ax.dlNowUs),
        ulLatencyUs: Math.round(ax.ulNowUs),
        lossRatePercent: ax.frames > 0 ? ax.drops * 100 / ax.frames : 0
      }
      list.push(snap)
    }
    return list
  }

  stats(): SyncStats {
    const s: SyncStats = {
      sampleCount: this.statCount,
      durationMs: this.simTimeMs - this.statStartMs,
      errMaxMrad: this.statCount > 0 ? this.statMax : 0,
      errMinMrad: this.statCount > 0 ? this.statMin : 0,
      errMeanMrad: this.statCount > 0 ? this.statMean : 0,
      errStdMrad: this.statCount > 1 ? Math.sqrt(this.statM2 / (this.statCount - 1)) : 0,
      errP95Mrad: this.percentile95()
    }
    return s
  }

  linkSummary(): LinkSummary {
    const s: LinkSummary = {
      avgDlUs: this.totalFrames > 0 ? this.dlSumUs / this.totalFrames : 0,
      avgUlUs: this.totalFrames > 0 ? this.ulSumUs / this.totalFrames : 0,
      maxDlUs: this.dlMaxUs,
      maxUlUs: this.ulMaxUs,
      totalFrames: this.totalFrames,
      droppedFrames: this.droppedFrames,
      lossRatePercent: this.totalFrames > 0 ? this.droppedFrames * 100 / this.totalFrames : 0
    }
    return s
  }

  logSlice(): FrameLogEntry[] {
    const list: FrameLogEntry[] = []
    const n = this.logRing.length
    const start = Math.max(0, n - 120)
    for (let i = n - 1; i >= start; i--) {
      list.push(this.logRing[i])
    }
    return list
  }

  followSeries(): number[][] {
    return this.followDisp
  }

  syncSeries(): number[] {
    return this.syncDisp
  }

  buildCsv(): string {
    const header = 't_ms,cmd1_rad,enc1_rad,cmd2_rad,enc2_rad,cmd3_rad,enc3_rad,sync_err_mrad,dl1_us,dl2_us,dl3_us,ul1_us,ul2_us,ul3_us'
    if (this.csvRows.length === 0) {
      return header
    }
    return header + '\n' + this.csvRows.join('\n')
  }
}
