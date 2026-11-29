# 鸿蒙星闪无线伺服电机同步控制 Demo

优雅草 2026 年十个开源鸿蒙工业软件之三。面向包装机、贴标机和多轴协同产线，用星闪把 3 轴伺服从脉冲线、CAN、EtherCAT 线缆里解出来，在鸿蒙网关侧观察同步误差、链路时延和丢帧。

本产品会持续升级，并按真实工位不断改进。后续版本提交工软中式平台。项目开源，欢迎电机、驱动、星闪模组、整线设备等上下游联系。

定位是打样验证级：不宣称工业可靠性认证，不重复造功率级。SimpleFOC 驱动板和带编码器的小型无刷电机可直接采购，精力放在星闪通信、同步策略、时延与同步精度实测上。

- 官方网站：<https://www.youyacao.com>
- 联系邮箱：422108995@qq.com
- 优雅草开源 QQ 交流群：929353806
- 卓伊凡抖音号：zhuoivan
- 参与组员：风雪一剑，卓伊凡
- 所属企业：成都市一颗优雅草科技有限公司
- AtomGit（GitCode）：<https://gitcode.com/youyacao/harmonyosdianjitongbu>
- GitHub：<https://github.com/youyacao/harmonyosdianjitongbu>



## 项目截图

![](https://qiniudoccun.youyacao.com//youyacaodoc_682e7e597788ae135e8e0d395a77d276.jpg)
![](https://qiniudoccun.youyacao.com//youyacaodoc_4e9a5e54a005c2e82fa1184c63c28289.jpg)
![](https://qiniudoccun.youyacao.com//youyacaodoc_d3cf4880320aaf56274c1733887461bc.jpg)
![](https://qiniudoccun.youyacao.com//youyacaodoc_8d538f55a57615ef9350e52bb7647657.jpg)
![](https://qiniudoccun.youyacao.com//youyacaodoc_b8d2d2db622d7c2007521877ca233380.jpg)
![](https://qiniudoccun.youyacao.com//youyacaodoc_406b3baa2ddc06ec34868a830fb4ab0c.jpg)


## 一、背景：多轴同步的线缆枷锁

包装机、贴标机、多轴协同产线里，3 到 5 轴伺服要保持位置同步。传统方案用脉冲方向信号或 EtherCAT/CAN 总线把各轴驱动器串起来，线缆从电柜一路拉到每个电机。产线重组时，这些线缆成为柔性瓶颈：轴要挪位置，线就得跟着走。

季华实验室在 2025 年星闪联盟产业峰会上已经展示了星闪无线电机同步控制方案，明确尝试用无线替代 CAN、EtherCAT 等工业现场总线，并取得了初步成效。这个方向已经被验证可行，但社区里缺少完整开源的硬件设计、固件代码和一手实测数据。本项目要把这条路径上的每一步公开出来。

## 二、系统逻辑

网关下发目标位置，轴端 WS63 把它转成 SimpleFOC 能执行的角度指令；编码器由 SimpleFOC 读取后回传 WS63，再经星闪回到网关。功率级直接用 SimpleFOC 成品模块，不画逆变器 PCB。

```text
鸿蒙网关（本仓库控制台）
        │  星闪 SLE：位置指令（带目标执行时刻）下行
        │            编码器位置、时延上行
        ▼
   WS63 节点 × 3
        │  UART 或 PWM
        ▼
 SimpleFOC 驱动板 × 3          闭环位置（angle）
        │                      底层力矩先用 voltage
        ▼
 带编码器的小型无刷电机 × 3     轴 1 送料 / 轴 2 贴标 / 轴 3 收料
```

打样阶段用星闪 SLE（低功耗接入），不用 SLB。SLE 标称时延比 SLB 略高，但 OpenHarmony 的 SLE 接口在 WS63 上更成熟，润和、小熊派都有现成例程。同步精度的瓶颈在调度策略，不在空口本身。SLE 约 250 μs 量级的空口时延，对毫秒级同步目标有余量。若实测抖动过大，再切 SLB 重测，这组对比数据本身也公开。

本仓库当前是鸿蒙网关控制台。界面副标题仍按「SLB 高速模式 · SimpleFOC 功率级」标注，数据来自内置模拟引擎，用来在没有台架时把控制台、统计口径和 CSV 跑通。实机打样按上面的 SLE 路径接 WS63；`SimEngine` 的对外接口保持不变，替换内部实现即可。

## 三、实现逻辑

### 3.1 同步策略：时间戳对齐，不是「同时发」

三个轴不可能在同一微秒收到指令。星闪空口调度、协议栈处理、各节点中断响应都有微秒到毫秒级差异。「同时下发」做不到，能做的是时间戳对齐。

网关在每条位置指令里携带目标执行时刻（基于网关本地时钟）。各轴收到指令后不立即执行，先把目标位置暂存，等到本地时钟到达目标时刻，再更新 SimpleFOC 的目标角度。指令到达有先后，各轴实际开始运动的时刻被对齐。

打样阶段的时钟同步做简化：网关周期发送时间同步帧，节点记录收到时刻与帧内网关时间戳的差值，建立粗略偏移。精度不需要到微秒，毫秒级对齐足够验证。

### 3.2 SimpleFOC 控制模式

WS63 经 UART 向 SimpleFOC 发送目标角度（弧度）。SimpleFOC 内部位置环 PID 算出所需力矩，再经 FOC 电流环或电压模式驱动电机。打样先用 `TorqueControlType::voltage`，少做电流采样；电机不够平滑时再加电流环。

| 模式 | 说明 | 本项目 |
| --- | --- | --- |
| `angle` | 闭环位置控制，依赖编码器 | 使用，每轴跑位置闭环 |
| `velocity` | 闭环速度控制 | 不用，同步目标是位置 |
| `angle_openloop` | 开环位置，无编码器反馈 | 不用，无法验证同步精度 |
| `torque`（`voltage`） | 电压模式力矩控制 | 作为底层力矩模式，由位置环输出驱动 |

### 3.3 同步误差怎么测

核心产出是实测同步误差，不用软件日志自报时延代替硬件时刻。

**方法一：编码器位置差分（主方法）。** 三轴机械上不耦合，各自独立转动。网关按固定周期（如 10 ms）下发位置指令（如从 0° 转到 90°）。三轴编码器经星闪回传，网关记录每个轴实际越过目标位置阈值的时刻。三轴到达时间的最大差值就是同步误差。测的是运动结果，不是指令到达时刻。

**方法二：GPIO 翻转 + 逻辑分析仪（辅助）。** 每个 WS63 留一个测试 GPIO，在「更新 SimpleFOC 目标角度」的瞬间翻转。逻辑分析仪同时抓三路 GPIO 和网关的指令发送信号，直接读三路翻转时刻的差值。这验证的是指令执行对齐，与编码器方法互相印证。

### 3.4 丢包与重连（打样简化）

打样阶段不做复杂容错。网关维护每个轴的最后通信时间，某轴超过 500 ms 无回传则标为离线，不再给该轴发新指令（安全默认：停止更新目标位置）。节点发现与网关断开后，SimpleFOC 进入 `angle_openloop` 或直接禁用输出，避免电机失控。重连用最简单的策略：网关周期扫描，节点持续广播，连接恢复后从当前位置重新开始同步，不做状态恢复。

## 四、打样目标与交付

| 指标 | 目标值 | 验证方式 |
| --- | --- | --- |
| 3 轴同步误差（位置触发时刻） | < 5 ms | 编码器位置差分统计 |
| 指令执行对齐精度 | < 3 ms | GPIO + 逻辑分析仪 |
| 位置指令周期 | 10 ms | 网关定时器 |
| 单轴位置跟随误差 | 由 SimpleFOC 参数决定，记录基线 | 编码器回传与目标值对比 |
| 连续运行 | 30 分钟无断连 | 稳定性验证 |

打样交付物：3 轴同步台架（SimpleFOC 驱动板 + 带编码器电机 + WS63 节点），星闪通信固件，同步误差统计 CSV，逻辑分析仪捕获截图，演示视频。

这些是台架打样指标。下面第五节的鸿蒙应用是网关控制台演示，用模拟数据把界面、统计和导出先跑起来，数值不等于上表的实测结果。

## 五、安装与使用（当前鸿蒙控制台）

应用入口名称为「星闪伺服同步」，界面标题为「星闪无线伺服同步控制台」，版本 1.0.0。三轴工位为送料、贴标、收料。控制台模拟网关下发位置指令（下行 DL）、回收编码器（上行 UL），并在手机上观察同步品质。

| 能力 | 当前演示行为 |
| --- | --- |
| 运动模式 | 连续同步运转；正弦电子凸轮（幅值约 π rad） |
| 速度给定 | 0.5～10 rps，步进 0.5，同时显示 rpm，默认 3 rps |
| 同步品质 | 轴间最大同步误差（mrad），超过 40 mrad 红色提示 |
| 单轴状态 | 指令角、编码器角、转速、跟随误差、上下行时延、丢帧率 |
| 曲线 | 各轴跟随误差、同步误差，约 6 秒窗口 |
| 统计 | 样本数、时长、最大 / 最小 / 平均 / 标准差 / P95 |
| 链路 | 平均与峰值上下行时延、总帧数、丢帧率、实时帧流 |
| 干扰注入 | 在线时注入约 800 ms 突发干扰 |
| 记录导出 | 约 500 Hz 原始样本导出 CSV，最多保留前 150000 行 |

仿真侧控制周期 1 ms，每 2 个周期记录一次，显示缓冲约 100 Hz。三轴带宽和时延故意做成不一致，用来产生可观察的同步误差。实机指令周期以打样目标 10 ms 为准，不以演示里的 1 ms 仿真节拍代替。

### 环境与安装

| 项目 | 要求 |
| --- | --- |
| 主机 | Windows / macOS（以 DevEco Studio 支持的系统为准） |
| IDE | 能打开 HarmonyOS Stage 工程的 DevEco Studio |
| 运行系统 | HarmonyOS |
| 兼容 SDK | 6.1.1（API 24），见 `build-profile.json5` 的 `compatibleSdkVersion` |
| 目标 SDK | 26.0.0 |
| 工程模型 | Stage 模型（`apiType` 为 `stageMode`） |
| 语言 | ArkTS |
| 设备 | 手机（`deviceTypes` 为 `phone`） |
| 构建 | hvigor，`modelVersion` 26.0.0 |
| 包管理 | ohpm。开发依赖 `@ohos/hypium` 1.0.25、`@ohos/hamock` 1.0.0 |

手机或模拟器系统不低于 HarmonyOS 6.1.1（API 24）。编译使用已安装目标 SDK 26.0.0 的 DevEco Studio。签名用本机自动调试签名；仓库里的签名材料路径属于本机配置，换机器后在 IDE 里重新配 Debug 签名。

1. 安装 DevEco Studio，在 SDK Manager 中安装兼容 SDK 6.1.1（API 24）和目标 SDK 26.0.0。
2. 打开本仓库根目录（含 `build-profile.json5`、`oh-package.json5`、`entry`）。
3. 等待 ohpm 同步。未自动同步时在工程上执行 Sync 或 `ohpm install`。
4. 连接已打开 USB 调试的 HarmonyOS 手机，或启动 API 不低于 24 的手机模拟器。
5. 配置本机 Debug 签名。
6. 选择 `entry` 模块、`default` 产品，点击 Run。桌面名称为「星闪伺服同步」。

已配置 `hvigorw` 与签名时，可在工程根目录执行：

```bash
hvigorw assembleHap
```

产物在 `entry/build` 下对应构建模式目录。日常开发用 DevEco Studio 运行即可。

### 控制台

打开后顶部为链路状态，首次是「链路未建立」。底部三个页签：控制台、数据、通信日志。

1. 选择 **连续运转** 或 **正弦凸轮**。
2. 拖动滑条设置目标速度。
3. 点击 **启动同步**。未建链时先显示「建立 SLB 链路…」，约 1.2 秒后变为「星闪 SLB 已连接」并开始运行。已在线但停止时，再次点击直接启动。运行中按钮变为 **停止**，只停运动，不拆链路。界面文案里的 SLB 是当前演示标注；台架打样先走 SLE，见第二节。
4. 看顶部同步误差和三张轴卡片。
5. 在线时可点 **注入干扰**。
6. **清除统计** 清空误差统计、CSV 缓存和链路累计，不改模式与目标速度。

### 数据

- 各轴跟随误差：编码器位置减指令位置，三色对应轴 1 / 轴 2 / 轴 3。
- 同步误差：轴间最大偏差。
- 统计：样本数、时长、最大、最小、平均、标准差、P95。演示界面上的「同步周期 1 kHz」是仿真记录节拍。
- CSV：有样本后点保存，用系统文件选择器导出。未运行时提示「启动同步运行后开始记录」。达到 150000 行后只保留前面的记录。

```text
t_ms,cmd1_rad,enc1_rad,cmd2_rad,enc2_rad,cmd3_rad,enc3_rad,sync_err_mrad,dl1_us,dl2_us,dl3_us,ul1_us,ul2_us,ul3_us
```

角度为弧度，同步误差为毫弧度，时延为微秒。台架阶段的同步误差统计 CSV 将按第四节的「位置触发时刻差」另记，不混用这一份演示表。

### 通信日志

展示平均 / 峰值下行与上行时延、总帧数、丢帧率。帧流里 DL 为指令下发（`POS_CMD`），UL 为编码器回传（`ENC_FB`），失败行显示「丢帧」。启动同步后才开始记帧。

## 六、代码说明

业务代码在 `entry/src/main/ets`。`EntryAbility` 加载 `pages/Index`。页面持有一台 `SimEngine`，50 ms 刷新快照与统计，400 ms 刷新帧日志。曲线组件约每 100 ms 读显示缓冲。

```text
entry/src/main/ets/
├── entryability/EntryAbility.ets    应用入口，加载 pages/Index
├── pages/Index.ets                  控制台、数据、通信日志
├── components/Charts.ets            跟随误差曲线、同步误差曲线
├── model/ServoModels.ets            模式、链路状态、快照与统计类型
└── service/SimEngine.ets            三轴仿真、CSV 与帧日志
```

`EntryAbility` 在 `onWindowStageCreate` 里调用 `windowStage.loadContent('pages/Index')`。`EntryBackupAbility` 是工程模板，不参与同步控制。

页面不自己做运动学，只把操作转成引擎调用：

- `setMode`：`RunMode.SYNC_SPIN` 或 `RunMode.SINE_CAM`
- `setTargetRps`：目标转速
- `start` / `stop`：建链或启停
- `injectBurst(800)`：突发干扰
- `resetStats`：清空统计与 CSV
- `buildCsv`：配合 `DocumentViewPicker` 写文件

展示来自 `snapshots`、`currentSyncErrMrad`、`stats`、`linkSummary`、`logSlice`。轴名固定为「轴1 · 送料」「轴2 · 贴标」「轴3 · 收料」。

| 类型 | 作用 |
| --- | --- |
| `RunMode` | 连续同步，正弦电子凸轮 |
| `LinkState` | `OFFLINE`、`CONNECTING`、`ONLINE` |
| `AxisSnapshot` | 指令角、编码器角、转速、跟随误差、上下行时延、丢帧率 |
| `SyncStats` | 样本数、时长、最大、最小、均值、标准差、P95 |
| `FrameLogEntry` | 时刻、DL/UL、轴号、帧类型、时延、是否成功 |
| `LinkSummary` | 平均 / 峰值时延、总帧数、丢帧数、丢帧率 |
| `wrapDeg` | 角度折返到 [-180, 180) |

`SimEngine` 是当前数据源。真实星闪接入后替换这个类的内部实现，页面调用方式保持不变。演示参数：3 轴，控制周期 1 ms，记录 500 Hz，显示缓冲最长约 600 点；加速度限制 30 rad/s²；三轴等效带宽约 190、152、168 1/s；下行基准时延约 180～195 μs，上行约 150～158 μs。误差均值和方差用 Welford 增量维护，P95 大约每秒重算一次。

```text
启动同步
  OFFLINE → CONNECTING（约 1.2 s）→ ONLINE 且 running
停止
  running = false，链路保持 ONLINE
UI 每 50 ms
  step(dt) 按真实流逝时间补齐 1 ms 周期
导出
  buildCsv() 拼表头与已记录行
```

`step` 把两次界面回调之间的时间积到 1 ms 节拍上，单次最多消化 200 ms，避免从后台返回时一次补太多周期。

`FollowErrChart` 读 `followSeries()`，以零轴为中线画三轴跟随误差。`SyncErrChart` 读 `syncSeries()`，自底部向上画同步误差。未连接时画布显示「未连接星闪链路」。两个组件都在 `aboutToDisappear` 里清除定时器。

时间戳对齐、SLE 收发、WS63 与 SimpleFOC 的 UART/PWM、GPIO 打点不在本仓库的 ArkTS 演示里，它们属于后续公开的节点固件和台架记录。

## 七、鸿蒙版本运行条件

以 [`build-profile.json5`](build-profile.json5) 和 [`entry/src/main/module.json5`](entry/src/main/module.json5) 为准：

- `runtimeOS`：`HarmonyOS`
- `compatibleSdkVersion`：`6.1.1(24)`。设备系统为 HarmonyOS 6.1.1（API 24）或更高
- `targetSdkVersion`：`26.0.0`
- `modelVersion`：`26.0.0`（与 `oh-package.json5`、`hvigor/hvigor-config.json5` 一致）
- 模块：`entry`，Stage 模型，`installationFree` 为 false，随安装包安装，不是元服务
- 设备：`phone`
- 界面：ArkUI，仅 `pages/Index` 一个页面
- 能力：导出 CSV 使用 `DocumentViewPicker` 和保存按钮。当前版本不连接真实星闪射频，不申请额外网络权限

低于 API 24 的系统不能按当前兼容 SDK 安装。升级兼容版本时要同时改 `compatibleSdkVersion`，并在对应 DevEco SDK 上重新编译。

节点侧 WS63 固件走 OpenHarmony 的星闪 SLE 接口，与这部手机应用的 API 24 不是同一个运行环境。手机应用是网关控制台，WS63 是轴端通信节点。

## 八、这个项目未来能长成什么

产品会按场景持续改进，并提交工软中式平台。路线按实测边界推进，不追求工业认证。

**近期。** 把时间戳对齐从粗略偏移升级为周期性时钟同步，同步精度从毫秒级推向百微秒级。轴数增加到 5 轴，验证星闪 SLE 多连接下的调度抖动。控制台侧把演示数据源换成实机回传，CSV 改为位置触发时刻统计。

**中期。** SLB 模式可用后，用同一套同步策略切到 SLB 重测，公开 SLE 与 SLB 的时延和抖动对比。这是社区最缺的一手工程参考。

**远期。** 与阀岛控制结合，做成「无线伺服 + 无线气动」的混合执行层演示，看产线上运动轴和气动执行器全部无线是否站得住。目标是把无线在真实运动控制里的边界摸清楚，把数据留给社区。

在这条主线旁边，控制台还可以长出包装整线的电子齿轮、追剪凸轮表、超限报警和更多轴的 CSV。轴数扩展从 `SimEngine` 与 `ServoModels` 改起。

## 开源与合作

本仓库开源，供学习、方案评估和二次开发。

- 官网：<https://www.youyacao.com>
- 邮箱：422108995@qq.com
- QQ 交流群：929353806
- 抖音：zhuoivan
- AtomGit（GitCode）：<https://gitcode.com/youyacao/harmonyosdianjitongbu>
- GitHub：<https://github.com/youyacao/harmonyosdianjitongbu>

接入实机协议、增加轴数或提供台架数据时，请联系成都市一颗优雅草科技有限公司。
