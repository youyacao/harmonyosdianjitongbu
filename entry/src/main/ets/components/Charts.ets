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
// 曲线图表组件：Canvas 定时重绘，直接读取模拟引擎缓冲区
import { LinkState } from '../model/ServoModels'
import { SimEngine } from '../service/SimEngine'

const AXIS_COLORS: string[] = ['#4DA3FF', '#5AC88C', '#FF8A4D']
const GRID_COLOR: string = '#232C38'
const CHART_BG: string = '#11161E'
const TEXT_DIM: string = '#8A93A6'
const TEXT_IDLE: string = '#5A6478'

function drawGrid(ctx: CanvasRenderingContext2D, w: number, h: number): void {
  ctx.fillStyle = CHART_BG
  ctx.fillRect(0, 0, w, h)
  ctx.strokeStyle = GRID_COLOR
  ctx.lineWidth = 1
  ctx.beginPath()
  for (let i = 1; i < 4; i++) {
    const y = h * i / 4
    ctx.moveTo(0, y)
    ctx.lineTo(w, y)
  }
  for (let i = 1; i < 6; i++) {
    const x = w * i / 6
    ctx.moveTo(x, 0)
    ctx.lineTo(x, h)
  }
  ctx.stroke()
}

function drawIdle(ctx: CanvasRenderingContext2D, w: number, h: number): void {
  ctx.fillStyle = TEXT_IDLE
  ctx.font = '14px sans-serif'
  ctx.fillText('未连接星闪链路', 12, h / 2)
}

// 对称坐标（跟随误差：上下镜像于中线）
function drawSeriesCentered(ctx: CanvasRenderingContext2D, data: number[], w: number, h: number,
  yMax: number, color: string): void {
  if (data.length < 2) {
    return
  }
  ctx.strokeStyle = color
  ctx.lineWidth = 1.6
  ctx.beginPath()
  const n = data.length
  const half = h / 2
  for (let i = 0; i < n; i++) {
    const x = w * i / (n - 1)
    let y = half - (data[i] / yMax) * (half - 8)
    if (y < 4) {
      y = 4
    }
    if (y > h - 4) {
      y = h - 4
    }
    if (i === 0) {
      ctx.moveTo(x, y)
    } else {
      ctx.lineTo(x, y)
    }
  }
  ctx.stroke()
}

// 底部坐标（同步误差：0 起向上）
function drawSeriesBottom(ctx: CanvasRenderingContext2D, data: number[], w: number, h: number,
  yMax: number, color: string): void {
  if (data.length < 2) {
    return
  }
  ctx.strokeStyle = color
  ctx.lineWidth = 1.8
  ctx.beginPath()
  const n = data.length
  for (let i = 0; i < n; i++) {
    const x = w * i / (n - 1)
    let y = h - 6 - (data[i] / yMax) * (h - 24)
    if (y < 4) {
      y = 4
    }
    if (y > h - 6) {
      y = h - 6
    }
    if (i === 0) {
      ctx.moveTo(x, y)
    } else {
      ctx.lineTo(x, y)
    }
  }
  ctx.stroke()
}

// 各轴跟随误差曲线（编码器 - 指令）
@Component
export struct FollowErrChart {
  engine: SimEngine | null = null
  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)
  private timerId: number = -1

  aboutToAppear(): void {
    this.timerId = setInterval(() => {
      if (this.engine !== null && this.engine.isOnline()) {
        this.redraw()
      }
    }, 100)
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId)
      this.timerId = -1
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(180)
      .borderRadius(10)
      .onReady(() => {
        this.redraw()
      })
  }

  private redraw(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 0 || h <= 0) {
      return
    }
    drawGrid(ctx, w, h)
    if (this.engine === null || this.engine.getState() !== LinkState.ONLINE) {
      drawIdle(ctx, w, h)
      return
    }
    const series = this.engine.followSeries()
    let yMax = 5
    for (const s of series) {
      for (const v of s) {
        const a = Math.abs(v)
        if (a > yMax) {
          yMax = a
        }
      }
    }
    yMax = yMax * 1.15
    // 中线
    ctx.strokeStyle = '#2E3948'
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.moveTo(0, h / 2)
    ctx.lineTo(w, h / 2)
    ctx.stroke()
    for (let i = 0; i < series.length; i++) {
      drawSeriesCentered(ctx, series[i], w, h, yMax, AXIS_COLORS[i])
    }
    ctx.fillStyle = TEXT_DIM
    ctx.font = '11px sans-serif'
    ctx.fillText('±' + yMax.toFixed(1) + ' mrad', 6, 14)
  }
}

// 同步误差曲线 + P95 参考线
@Component
export struct SyncErrChart {
  engine: SimEngine | null = null
  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)
  private timerId: number = -1

  aboutToAppear(): void {
    this.timerId = setInterval(() => {
      if (this.engine !== null && this.engine.isOnline()) {
        this.redraw()
      }
    }, 100)
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId)
      this.timerId = -1
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(180)
      .borderRadius(10)
      .onReady(() => {
        this.redraw()
      })
  }

  private redraw(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 0 || h <= 0) {
      return
    }
    drawGrid(ctx, w, h)
    if (this.engine === null || this.engine.getState() !== LinkState.ONLINE) {
      drawIdle(ctx, w, h)
      return
    }
    const series = this.engine.syncSeries()
    const st = this.engine.stats()
    let yMax = 2
    for (const v of series) {
      if (v > yMax) {
        yMax = v
      }
    }
    yMax = yMax * 1.2
    drawSeriesBottom(ctx, series, w, h, yMax, '#4DE0C0')
    // P95 虚线
    if (st.errP95Mrad > 0) {
      let y = h - 6 - (st.errP95Mrad / yMax) * (h - 24)
      if (y < 4) {
        y = 4
      }
      ctx.setLineDash([6, 5])
      ctx.strokeStyle = '#FF5A5A'
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(0, y)
      ctx.lineTo(w, y)
      ctx.stroke()
      ctx.setLineDash([])
      ctx.fillStyle = '#FF5A5A'
      ctx.font = '11px sans-serif'
      ctx.fillText('P95 ' + st.errP95Mrad.toFixed(1), w - 74, y - 4)
    }
    ctx.fillStyle = TEXT_DIM
    ctx.font = '11px sans-serif'
    ctx.fillText('0 ~ ' + yMax.toFixed(1) + ' mrad', 6, 14)
  }
}
