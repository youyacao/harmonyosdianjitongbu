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
// 星闪无线伺服电机同步控制 Demo —— 网关控制台
// 数据源为内置模拟引擎，真实星闪链路接入后替换 SimEngine 实现即可
import { BusinessError } from '@kit.BasicServicesKit'
import { fileIo, picker } from '@kit.CoreFileKit'
import { AxisSnapshot, FrameLogEntry, LinkState, LinkSummary, RunMode, SyncStats } from '../model/ServoModels'
import { SimEngine } from '../service/SimEngine'
import { FollowErrChart, SyncErrChart } from '../components/Charts'

const AXIS_NAMES: string[] = ['轴1 · 送料', '轴2 · 贴标', '轴3 · 收料']
const AXIS_COLORS: string[] = ['#4DA3FF', '#5AC88C', '#FF8A4D']
const COLOR_DIM: string = '#8A93A6'
const COLOR_TEXT: string = '#E8ECF2'
const COLOR_SUB: string = '#C6CDD9'
const CARD_BG: string = '#161D26'
const CELL_BG: string = '#131922'

function emptyStats(): SyncStats {
  const s: SyncStats = {
    sampleCount: 0,
    durationMs: 0,
    errMaxMrad: 0,
    errMinMrad: 0,
    errMeanMrad: 0,
    errStdMrad: 0,
    errP95Mrad: 0
  }
  return s
}

function emptySummary(): LinkSummary {
  const s: LinkSummary = {
    avgDlUs: 0,
    avgUlUs: 0,
    maxDlUs: 0,
    maxUlUs: 0,
    totalFrames: 0,
    droppedFrames: 0,
    lossRatePercent: 0
  }
  return s
}

function fmtTime(ms: number): string {
  const total = Math.floor(ms / 1000)
  const m = Math.floor(total / 60)
  const sec = total % 60
  const mm = m < 10 ? '0' + m.toString() : m.toString()
  const ss = sec < 10 ? '0' + sec.toString() : sec.toString()
  return mm + ':' + ss
}

@Entry
@Component
struct Index {
  private engine: SimEngine = new SimEngine()
  @State linkState: LinkState = LinkState.OFFLINE
  @State running: boolean = false
  @State mode: RunMode = RunMode.SYNC_SPIN
  @State targetRps: number = 3
  @State axisSnap: AxisSnapshot[] = []
  @State syncErrMrad: number = 0
  @State stats: SyncStats = emptyStats()
  @State summary: LinkSummary = emptySummary()
  @State logs: FrameLogEntry[] = []
  @State elapsedText: string = '00:00'
  @State breath: number = 1
  @State currentTab: number = 0
  private tabsController: TabsController = new TabsController()
  private tickerId: number = -1
  private logTimerId: number = -1
  private lastTickMs: number = 0
  private scrollerConsole: Scroller = new Scroller()
  private scrollerData: Scroller = new Scroller()

  aboutToAppear(): void {
    this.axisSnap = this.engine.snapshots()
    this.lastTickMs = Date.now()
    this.tickerId = setInterval(() => {
      const now = Date.now()
      const dt = now - this.lastTickMs
      this.lastTickMs = now
      this.engine.step(dt)
      this.linkState = this.engine.getState()
      this.running = this.engine.isRunning()
      const elapsedMs: number = this.engine.getSimTimeMs()
      this.elapsedText = fmtTime(elapsedMs)
      const stats: SyncStats = this.engine.stats()
      // 未连接时只有时长在变化，清除统计后两处时长可能跨秒不同步。
      if (!this.engine.isOnline()) {
        if (Math.floor(stats.durationMs / 1000) !== Math.floor(this.stats.durationMs / 1000)) {
          this.stats = stats
        }
        return
      }
      this.breath = 0.5 + 0.5 * Math.sin(elapsedMs / 1200 * 2 * Math.PI)
      this.axisSnap = this.engine.snapshots()
      this.syncErrMrad = this.engine.currentSyncErrMrad()
      this.stats = stats
      this.summary = this.engine.linkSummary()
    }, 50)
    this.logTimerId = setInterval(() => {
      if (this.engine.isOnline()) {
        this.logs = this.engine.logSlice()
      }
    }, 400)
  }

  aboutToDisappear(): void {
    if (this.tickerId >= 0) {
      clearInterval(this.tickerId)
      this.tickerId = -1
    }
    if (this.logTimerId >= 0) {
      clearInterval(this.logTimerId)
      this.logTimerId = -1
    }
  }

  private stateLabel(): string {
    if (this.linkState === LinkState.ONLINE) {
      return '星闪SLB 已连接'
    }
    if (this.linkState === LinkState.CONNECTING) {
      return '建立SLB链路…'
    }
    return '链路未建立'
  }

  private stateColor(): string {
    if (this.linkState === LinkState.ONLINE) {
      return '#5AC88C'
    }
    if (this.linkState === LinkState.CONNECTING) {
      return '#FFC94D'
    }
    return COLOR_DIM
  }

  private runLabel(): string {
    return this.running ? '同步运行中' : '已停止'
  }

  private runColor(): string {
    return this.running ? '#4DE0C0' : COLOR_DIM
  }

  private modeLabel(): string {
    return this.mode === RunMode.SYNC_SPIN ? '连续同步运转' : '正弦电子凸轮'
  }

  private startStopLabel(): string {
    return this.running ? '停止' : '启动同步'
  }

  private startStopBg(): string {
    return this.running ? '#7A3A3A' : '#1F6E5C'
  }

  private errColor(): string {
    return this.syncErrMrad > 40 ? '#FF5A5A' : '#4DE0C0'
  }

  private breathOpacity(): number {
    return 0.35 + 0.65 * this.breath
  }

  private modeBtnBg(target: RunMode): string {
    return this.mode === target ? '#2B5D8C' : '#232C38'
  }

  private modeBtnFg(target: RunMode): string {
    return this.mode === target ? '#FFFFFF' : COLOR_DIM
  }

  private axisColor(id: number): string {
    return AXIS_COLORS[id]
  }

  private dirColor(dir: string): string {
    return dir === 'DL' ? '#4DA3FF' : '#FFC94D'
  }

  private logLatencyText(entry: FrameLogEntry): string {
    return entry.ok ? entry.latencyUs.toString() + ' µs' : '丢帧'
  }

  private logLatencyColor(entry: FrameLogEntry): string {
    return entry.ok ? COLOR_SUB : '#FF5A5A'
  }

  private csvNote(): string {
    if (this.engine.isCsvTruncated()) {
      return '已记录 ' + this.stats.sampleCount.toString() + ' 个样本（达上限，仅保留前 150000 行）'
    }
    return '已记录 ' + this.stats.sampleCount.toString() + ' 个样本（500Hz，单位 rad / µs）'
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg })
    } catch (ignore) {
    }
  }

  private async exportCsv(): Promise<void> {
    try {
      const saveOption = new picker.DocumentSaveOptions()
      saveOption.newFileNames = ['sync_record_' + Date.now().toString() + '.csv']
      const docPicker = new picker.DocumentViewPicker()
      const paths = await docPicker.save(saveOption)
      if (paths !== undefined && paths.length > 0) {
        const csv: string = this.engine.buildCsv()
        const file: fileIo.File = await fileIo.open(paths[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC)
        try {
          await fileIo.write(file.fd, csv)
        } finally {
          await fileIo.close(file)
        }
        this.toast('CSV 已导出')
      }
    } catch (error) {
      const err = error as BusinessError
      this.toast('导出失败: ' + err.message)
    }
  }

  @Builder
  statCell(label: string, value: string) {
    Column({ space: 2 }) {
      Text(label)
        .fontSize(10)
        .fontColor(COLOR_DIM)
      Text(value)
        .fontSize(14)
        .fontColor(COLOR_TEXT)
        .fontWeight(FontWeight.Bold)
    }
    .layoutWeight(1)
    .padding(8)
    .backgroundColor(CELL_BG)
    .borderRadius(8)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  dot(size: number, color: string, marginLeft: number) {
    Column()
      .width(size)
      .height(size)
      .borderRadius(size / 2)
      .backgroundColor(color)
      .margin({ left: marginLeft })
  }

  @Builder
  cardTitle(title: string) {
    Text(title)
      .fontSize(13)
      .fontColor(COLOR_SUB)
      .fontWeight(FontWeight.Bold)
  }

  @Builder
  statusDot(size: number, color: string, breathOn: boolean) {
    Column()
      .width(size)
      .height(size)
      .borderRadius(size / 2)
      .backgroundColor(color)
      .opacity(breathOn ? this.breathOpacity() : 1)
  }

  @Builder
  tabBuilder(title: string, index: number) {
    Column() {
      Divider()
        .strokeWidth(2)
        .color(this.currentTab === index ? '#4DA3FF' : Color.Transparent)
        .width(this.currentTab === index ? 24 : 0)
      Text(title)
        .fontSize(14)
        .lineHeight(20)
        .margin({ top: 4 })
        .fontColor(this.currentTab === index ? '#4DA3FF' : COLOR_DIM)
        .fontWeight(this.currentTab === index ? FontWeight.Bold : FontWeight.Normal)
    }
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .height('100%')
    .onClick(() => {
      this.tabsController.changeIndex(index)
    })
  }

  @Builder
  consoleTab() {
    Scroll(this.scrollerConsole) {
      Column({ space: 10 }) {
        // 运行状态卡
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            if (this.running) {
              this.statusDot(7, this.runColor(), true)
            }
            Text(this.runLabel())
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.runColor())
            Blank()
            Text('模式: ' + this.modeLabel())
              .fontSize(12)
              .fontColor(COLOR_DIM)
          }
          .width('100%')

          Row() {
            Text('运行时长')
              .fontSize(11)
              .fontColor(COLOR_DIM)
            Text(this.elapsedText)
              .fontSize(11)
              .fontColor(COLOR_SUB)
              .margin({ left: 6 })
            Blank()
            Text('目标速度')
              .fontSize(11)
              .fontColor(COLOR_DIM)
            Text(this.targetRps.toFixed(1) + ' rps / ' + (this.targetRps * 60).toFixed(0) + ' rpm')
              .fontSize(11)
              .fontColor(COLOR_SUB)
              .margin({ left: 6 })
          }
          .width('100%')

          Divider().color('#232C38')

          Column({ space: 2 }) {
            Text('当前同步误差（轴间最大）')
              .fontSize(11)
              .fontColor(COLOR_DIM)
            Text(this.syncErrMrad.toFixed(2) + ' mrad')
              .fontSize(32)
              .fontWeight(FontWeight.Bold)
              .fontFamily('monospace')
              .fontColor(this.errColor())
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }
        .padding(12)
        .backgroundColor(CARD_BG)
        .borderRadius(12)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .border({ width: 0.5, color: '#232C38' })

        // 运动控制卡
        Column({ space: 10 }) {
          this.cardTitle('运动控制')
          Row({ space: 8 }) {
            Button('连续运转')
              .fontSize(13)
              .height(34)
              .layoutWeight(1)
              .backgroundColor(this.modeBtnBg(RunMode.SYNC_SPIN))
              .fontColor(this.modeBtnFg(RunMode.SYNC_SPIN))
              .onClick(() => {
                this.mode = RunMode.SYNC_SPIN
                this.engine.setMode(RunMode.SYNC_SPIN)
              })
            Button('正弦凸轮')
              .fontSize(13)
              .height(34)
              .layoutWeight(1)
              .backgroundColor(this.modeBtnBg(RunMode.SINE_CAM))
              .fontColor(this.modeBtnFg(RunMode.SINE_CAM))
              .onClick(() => {
                this.mode = RunMode.SINE_CAM
                this.engine.setMode(RunMode.SINE_CAM)
              })
          }
          .width('100%')

          Slider({ value: this.targetRps, min: 0.5, max: 10, step: 0.5, style: SliderStyle.OutSet })
            .blockColor('#4DA3FF')
            .selectedColor('#4DA3FF')
            .trackColor('#232C38')
            .width('100%')
            .onChange((value: number) => {
              this.targetRps = value
              this.engine.setTargetRps(value)
            })

          Row({ space: 8 }) {
            Button(this.startStopLabel())
              .fontSize(14)
              .height(38)
              .layoutWeight(1.4)
              .backgroundColor(this.startStopBg())
              .fontColor('#FFFFFF')
              .enabled(this.linkState !== LinkState.CONNECTING)
              .onClick(() => {
                if (this.running) {
                  this.engine.stop()
                } else {
                  this.engine.start()
                }
              })
            Button('注入干扰')
              .fontSize(14)
              .height(38)
              .layoutWeight(1)
              .backgroundColor('#4A3B1E')
              .fontColor('#FFD37A')
              .enabled(this.linkState === LinkState.ONLINE)
              .onClick(() => {
                this.engine.injectBurst(800)
              })
            Button('清除统计')
              .fontSize(14)
              .height(38)
              .layoutWeight(1)
              .backgroundColor('#232C38')
              .fontColor(COLOR_SUB)
              .onClick(() => {
                this.engine.resetStats()
              })
          }
          .width('100%')
        }
        .padding(12)
        .backgroundColor(CARD_BG)
        .borderRadius(12)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .border({ width: 0.5, color: '#232C38' })

        // 各轴状态卡
        ForEach(this.axisSnap, (snap: AxisSnapshot) => {
          Column({ space: 6 }) {
            Row() {
              this.dot(8, this.axisColor(snap.id), 0)
              Text(AXIS_NAMES[snap.id])
                .fontSize(13)
                .fontColor(COLOR_TEXT)
                .margin({ left: 6 })
              Blank()
              Text(snap.speedRpm.toFixed(0) + ' rpm')
                .fontSize(12)
                .fontColor(COLOR_DIM)
            }
            .width('100%')

            Row() {
              Text('指令 ' + snap.cmdPosDeg.toFixed(1) + '°')
                .fontSize(11)
                .fontColor(COLOR_DIM)
                .layoutWeight(1)
              Text('编码器 ' + snap.encPosDeg.toFixed(1) + '°')
                .fontSize(11)
                .fontColor(COLOR_SUB)
                .layoutWeight(1)
              Text('跟随 ' + snap.followErrMrad.toFixed(2) + ' mrad')
                .fontSize(11)
                .fontColor(COLOR_SUB)
                .layoutWeight(1)
            }
            .width('100%')

            Row() {
              Text('SLB↓ ' + snap.dlLatencyUs.toString() + ' µs')
                .fontSize(11)
                .fontColor(this.axisColor(snap.id))
                .layoutWeight(1)
              Text('SLB↑ ' + snap.ulLatencyUs.toString() + ' µs')
                .fontSize(11)
                .fontColor(this.axisColor(snap.id))
                .layoutWeight(1)
              Text('丢帧 ' + snap.lossRatePercent.toFixed(2) + '%')
                .fontSize(11)
                .fontColor(COLOR_DIM)
                .layoutWeight(1)
            }
            .width('100%')
          }
          .padding(10)
          .backgroundColor(CARD_BG)
          .borderRadius(12)
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .border({ width: 0.5, color: '#232C38' })
        }, (snap: AxisSnapshot) => snap.id.toString())
      }
      .padding({ left: 12, right: 12, top: 8, bottom: 16 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  dataTab() {
    Scroll(this.scrollerData) {
      Column({ space: 10 }) {
        Column({ space: 6 }) {
          this.cardTitle('各轴跟随误差（编码器 − 指令）')
          FollowErrChart({ engine: this.engine })
            .width('100%')
          Row() {
            this.dot(7, AXIS_COLORS[0], 0)
            Text('轴1')
              .fontSize(10)
              .fontColor(COLOR_DIM)
              .margin({ left: 3 })
            this.dot(7, AXIS_COLORS[1], 12)
            Text('轴2')
              .fontSize(10)
              .fontColor(COLOR_DIM)
              .margin({ left: 3 })
            this.dot(7, AXIS_COLORS[2], 12)
            Text('轴3')
              .fontSize(10)
              .fontColor(COLOR_DIM)
              .margin({ left: 3 })
            Blank()
            Text('约 6s 窗口')
              .fontSize(10)
              .fontColor(COLOR_DIM)
          }
          .width('100%')
        }
        .padding(10)
        .backgroundColor(CARD_BG)
        .borderRadius(12)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .border({ width: 0.5, color: '#232C38' })

        Column({ space: 6 }) {
          this.cardTitle('同步误差（轴间最大偏差）')
          SyncErrChart({ engine: this.engine })
            .width('100%')
        }
        .padding(10)
        .backgroundColor(CARD_BG)
        .borderRadius(12)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .border({ width: 0.5, color: '#232C38' })

        Column({ space: 8 }) {
          this.cardTitle('同步误差统计')
          Row({ space: 8 }) {
            this.statCell('样本数', this.stats.sampleCount.toString())
            this.statCell('统计时长', fmtTime(this.stats.durationMs))
          }
          .width('100%')
          Row({ space: 8 }) {
            this.statCell('最大 mrad', this.stats.errMaxMrad.toFixed(2))
            this.statCell('最小 mrad', this.stats.errMinMrad.toFixed(2))
          }
          .width('100%')
          Row({ space: 8 }) {
            this.statCell('平均 mrad', this.stats.errMeanMrad.toFixed(2))
            this.statCell('标准差 σ', this.stats.errStdMrad.toFixed(2))
          }
          .width('100%')
          Row({ space: 8 }) {
            this.statCell('P95 mrad', this.stats.errP95Mrad.toFixed(2))
            this.statCell('同步周期', '1 kHz')
          }
          .width('100%')
        }
        .padding(12)
        .backgroundColor(CARD_BG)
        .borderRadius(12)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .border({ width: 0.5, color: '#232C38' })

        // CSV 原始记录导出
        Column({ space: 8 }) {
          this.cardTitle('测试原始记录（CSV）')
          Text(this.csvNote())
            .fontSize(11)
            .fontColor(COLOR_DIM)
          if (this.stats.sampleCount > 0) {
            SaveButton({ text: SaveDescription.SAVE_FILE, icon: SaveIconStyle.FULL_FILLED })
              .backgroundColor('#1F6E5C')
              .onClick((event: ClickEvent, result: SaveButtonOnClickResult) => {
                if (result === SaveButtonOnClickResult.SUCCESS) {
                  this.exportCsv()
                }
              })
          } else {
            Text('启动同步运行后开始记录')
              .fontSize(11)
              .fontColor('#5A6478')
          }
        }
        .padding(12)
        .backgroundColor(CARD_BG)
        .borderRadius(12)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .border({ width: 0.5, color: '#232C38' })
      }
      .padding({ left: 12, right: 12, top: 8, bottom: 16 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  commTab() {
    Column({ space: 10 }) {
      Column({ space: 8 }) {
        this.cardTitle('星闪 SLB 链路统计')
        Row({ space: 8 }) {
          this.statCell('平均下行 µs', this.summary.avgDlUs.toFixed(0))
          this.statCell('平均上行 µs', this.summary.avgUlUs.toFixed(0))
        }
        .width('100%')
        Row({ space: 8 }) {
          this.statCell('峰值下行 µs', this.summary.maxDlUs.toFixed(0))
          this.statCell('峰值上行 µs', this.summary.maxUlUs.toFixed(0))
        }
        .width('100%')
        Row({ space: 8 }) {
          this.statCell('总帧数', this.summary.totalFrames.toString())
          this.statCell('丢帧率', this.summary.lossRatePercent.toFixed(3) + '%')
        }
        .width('100%')
      }
      .padding(12)
      .backgroundColor(CARD_BG)
      .borderRadius(12)
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 6 }) {
        Row() {
          this.cardTitle('实时帧流')
          Blank()
          Text('DL=指令下发 UL=编码器回传')
            .fontSize(10)
            .fontColor(COLOR_DIM)
        }
        .width('100%')

        if (this.logs.length === 0) {
          Text('启动同步后开始记录星闪帧')
            .fontSize(11)
            .fontColor('#5A6478')
            .padding(12)
        } else {
          List({ space: 2 }) {
            ForEach(this.logs, (entry: FrameLogEntry) => {
              ListItem() {
                Row() {
                  Text(fmtTime(entry.timeMs))
                    .fontSize(10)
                    .fontColor('#5A6478')
                    .width(52)
                  Text(entry.dir)
                    .fontSize(10)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.dirColor(entry.dir))
                    .width(28)
                  Text('轴' + (entry.axisId + 1).toString())
                    .fontSize(10)
                    .fontColor(COLOR_SUB)
                    .width(36)
                  Text(entry.frameType)
                    .fontSize(10)
                    .fontColor(COLOR_DIM)
                    .layoutWeight(1)
                  Text(this.logLatencyText(entry))
                    .fontSize(10)
                    .fontColor(this.logLatencyColor(entry))
                    .width(76)
                    .textAlign(TextAlign.RIGHT)
                }
                .width('100%')
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor(CELL_BG)
                .borderRadius(6)
              }
            }, (entry: FrameLogEntry) => entry.timeMs.toString() + '_' + entry.dir + '_' + entry.axisId.toString())
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
        }
      }
      .padding(12)
      .backgroundColor(CARD_BG)
      .borderRadius(12)
      .width('100%')
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 12 })
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      // 标题栏
      Row() {
        Column() {
          Text('星闪无线伺服同步控制台')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_TEXT)
          Text('3轴 · SLB高速模式 · SimpleFOC功率级（模拟数据源）')
            .fontSize(11)
            .fontColor(COLOR_DIM)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 5 }) {
          this.statusDot(6, this.stateColor(), this.linkState === LinkState.ONLINE)
          Text(this.stateLabel())
            .fontSize(11)
            .fontColor(this.stateColor())
        }
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .backgroundColor('#1A2230')
        .borderRadius(12)
        .border({ width: 0.5, color: '#232C38' })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })

      Tabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
        TabContent() {
          this.consoleTab()
        }
        .tabBar(this.tabBuilder('控制台', 0))

        TabContent() {
          this.dataTab()
        }
        .tabBar(this.tabBuilder('数据', 1))

        TabContent() {
          this.commTab()
        }
        .tabBar(this.tabBuilder('通信日志', 2))
      }
      .layoutWeight(1)
      .width('100%')
      .barMode(BarMode.Fixed)
      .onChange((index: number) => {
        this.currentTab = index
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0E1218')
  }
}
