# dsh-ohos 在 MatePad 内部调试自己

平板上的 dsh 跑在一个**没有 exec 权限**的沙箱里（见下），所以「自己开 shell」这条路是死的。
本工程用两段自建通道把它补回来，模型可以在会话里直接调用：

```
dsh(设备内) ──web_fetch──▶ http://127.0.0.1:8787 ──▶ ArkTS RpcServer
                                                    └─▶ HdcClient ──▶ 127.0.0.1:8710 (hdc 服务)
Mac ──hdc fport 19087:8787──▶ 同一个 RpcServer（外面也能看）
```

## 1. 事实：为什么不能用 bash 工具

| 事实 | 证据 |
|---|---|
| App 沙箱内不能 `exec` 任何二进制 | `spawnSync('/system/bin/sh',['-c','id'])` → `EACCES` |
| `/data/local/tmp` 下 ELF 也不能执行 | `./elf → exit 126 Permission denied`（脚本可跑，`sh` 本身可以） |
| 没有 node / python / uv | `which node` 空；只有 `sh`、`toybox` 系 |
| dsh 自带 bash 工具仍会尝试 spawn | 报 `spawn /bin/bash EACCES`，属预期 |

结论：**设备侧的一切外部动作都必须走 hdc 服务**，而不是 fork/exec。

## 2. 两条本地通道

### 2.1 ArkTS 侧：RpcServer（`entry/src/main/ets/agent/RpcServer.ets`）

- 监听 `127.0.0.1:8787`，HTTP GET：
  - `/info` → `hdc=ok sessions=N shots=<目录>`
  - `/sh?cmd=<urlencoded>` → 一次性执行，返回 stdout+stderr（30 s 超时）
  - `/pty?cmd=...` → 常驻会话
  - `/shot` → 截屏并写进 App 沙箱的 `${filesDir}/tmp/shots/`，
    返回 JSON `{ok, path, rel, size, ms, msg}`。实测设备内 DSH 会话的 working directory 是
    `${filesDir}/tmp`（TMPDIR）：`rel` = `shots/shot-<时间>-<序号>.jpeg`，`path` 为绝对路径。
    设备内 DSH 优先 `read_image(path)`（任何 cwd 都可用，完全访问模式）；仅当会话 cwd 是
    `${filesDir}/tmp` 时 `read_image(rel)` 才解析得到（**不要**假设 cwd 是 `payload/dsh`）。
    截图先落到 `/data/local/tmp` 再经 hdc 拉回，原文件随即删除；shots 目录自动保留最近 50 张。
  - `/debug?cmd=<path>` → stat 该路径（in-app，仅 App 能访问的沙箱文件也看得到：size/mode/isDir，目录给 count+前 300 项）；v0.2.7 起 `&read=1` 对 ≤2 MiB 普通文件额外返回 `content`（如经 `hd.sh fport 18999 8787` 后 `curl --noproxy '*' "http://127.0.0.1:18999/debug?cmd=...cordis.patch.yml&read=1"` 读取 600 权限配置）
  - `/log?cmd=<lines>` → 读 `${filesDir}/payload/node.log` 末 N 行（默认 80，最多 4000）
  - `/agentstate` → 后台画中画浮窗的 agent 状态（`agent/PipNote.ets` 状态机）。
    不带参数：只读，返回 `{ok,mode,text,dot,spinning,running,pending,completed,done,enabled}`；
    带参数 `?running=0|1&pending=0|1&completed=N`：更新（缺省项保持原值）并立即重绘浮窗。
    设备内运行中的 dsh 插件 `dsh-pip-status` 每 500ms 把状态推到这里（见 §8）；
    手动 `curl 'http://127.0.0.1:8787/agentstate?running=1&pending=0&completed=0'` 可模拟测试。
    JSON-RPC 侧 `{"op":"agentstate"}` 只读（返回 `mode=… dot=… …`）。
- 内部用 `HdcClient`（`entry/src/main/ets/hdc/HdcClient.ets`）说 hdc 协议：连 `127.0.0.1:8710`，
  握手 + RSA3072/PSS 认证后发 `UNITY_EXECUTE`，输出经 `ECHO_RAW` 回传。
- 因为 dsh 与 RpcServer 在**同一个 App 进程**里，`127.0.0.1:8787` 对 dsh 天然可达，
  不需要任何端口转发。

### 2.2 断线自愈（2026-12-16 修复）

- `EntryAbility.bootSelfDebug()` 现在**无条件**启动 8787 的 RpcServer，不再等 `hdc.connect()` 成功；
  hdc 掉线时 `/info` 仍可达（显示 `hdc=down`），`/sh` 会触发重连。
- `HdcClient` 恢复自动重连（旧版 551 行逻辑）：`connect()` 并发复用、每次新建 socket 与随机 sid、
  `gen` 代次丢弃旧 socket 回调、8 s 认证超时、`exec()` 在未登录/掉线时先重连再执行。
- `EntryAbility.watchHdc()` 低频循环：连着每 5 s 巡检，断开每 3 s 重试 `connect()`。
- 自检：`{"op":"drop"}` 主动断开后，下一条 `exec` 应自动重连；`/info` 应在一轮巡检内回到 `hdc=ok`。
- **前提**：应用内回环依赖 hdcd 的 TCP 监听（`persist.hdc.mode.tcp=enable`，`hdc tmode port 8710` /
  设备上开无线调试）。纯 USB 调试模式下 hdcd 不监听 TCP，应用无法仅靠自身拿到 shell。

### 2.3 宿主侧：`hd.sh`

Mac 上 `~/.dsh/skills/harmony-dev-mode/scripts/hd.sh` 负责装包、日志、截图；
本机 8787 常被占用时用 `hd.sh fport 19087 8787`，再 `curl http://127.0.0.1:19087/info`。

## 3. 模型怎么用

技能 **`tablet-self`**（随 `dsh-user.tar.gz` 同步到平板 `~/.dsh/skills/`）写明了调用姿势：

```
web_fetch("http://127.0.0.1:8787/info")
web_fetch("http://127.0.0.1:8787/sh?cmd=" + encodeURIComponent("ls -l /data/local/tmp"))
web_fetch("http://127.0.0.1:8787/shot")   // → {"ok":true,"path":".../files/tmp/shots/shot-….jpeg","rel":"shots/shot-….jpeg",...}
```

模型在设备内读自己的截图：`web_fetch("/shot")` 拿 `path`（绝对路径），再 `read_image(path)`。
（2026-12-16 实测：设备内 DSH 会话的 working directory 是 `${filesDir}/tmp`，`rel` 只在 cwd 为该目录的会话有效；
`/shot` 现把截图落在此处。截图与 node 同 uid 同沙箱，不受 `/data/local/tmp` 落在 shell 侧、应用内读不到的影响。）

实测记录（2026-12-12）：会话里发
`use web_fetch on http://127.0.0.1:8787/info then paste the body`
→ 2 秒完成，回复代码块 `hdc=ok sessions=0`，面板显示 `2 轮 3 步 · 185 tok/s · 缓存命中 66%`。

## 4. 排障顺序

1. `hd.sh log -f JSAPP` 看 ArkTS；`payload/node.log` 看 node 侧（含 seccomp/SIGSYS 自检）。
2. `/info` 不通 → 先确认 App 在前台且核心开关为「开」（`/__core/status` 走 3999 控制口）。
3. `/sh` 返回空 → `hdc` 服务没起来：`hd.sh sh 'netstat -tlnp | grep 8710'`。
4. 端口转发失败（`TCP Port listen failed`）→ 本地端口被占，换 19087/29087。
5. 文件读不了（`Permission denied`）→ App 私有目录（`.../files/.dsh/...`）SELinux 不让 shell 读，
   只能从 App 内（node / RpcServer）或 UI 验证。

## 5. 已知平台补丁（`bootstrap.js` 里做，幂等）

| 补丁 | 原因 | 做法 |
|---|---|---|
| `flock` | `node-addon-system` 只认 linux/darwin，openharmony 直接抛 `ERR_FLOCK_UNSUPPORTED_PLATFORM` | 在 `lib/flock.js` 平台检查前插入 `tryLock: (_fd, cb) => cb(0)` 空锁 |
| `link` | 沙箱禁止 `link()`（EACCES），dsh 用它原子发布会话文件 | 把 `dsh-session-persistence-jsonl` 的 `link` 导入换成 `copyFile` 垫片，并自行抛 `EEXIST` |
| link/dirsync（附件） | `dsh-attachment-local` 也用 `link()` 发布对象，且 `ensureDurableDirectory` 会逐级 fsync 到 `/`（OHOS 上 `open('/data/storage/el2')` → EACCES） | `patchAttachmentOhos()`：同样把 `link` 换成 `copyFile` 垫片（EEXIST 预检）；`syncDirectory` 对 `openharmony` 直接 return（同 win32） |
| 会话标题回退 | 打开 provider/插件已移除的历史会话时 Host 会 dispose 会话并从客户端 summary 列表移除，顶部栏回退显示原始 `session-XX` | `patchClientTitleFallback()`：在 session-controller 的列表投影里缓存 `displayTitle` 到 `globalThis.__dshOhosSessionTitles`；conversation 的 `deriveAncestry()` 空链时用缓存标题 |

## 6. 设备内 read_image（sharp 原生链路）

dsh 的 read_image 走 `dsh-attachment-local` → `sharp`。OpenHarmony 上要三处配合：

1. **负载内 sharp JS**（`resfile/dsh/dsh-payload.tar.gz` 已打好补丁）：`node_modules/sharp/dist/sharp.cjs` /
   `sharp.mjs` 的 `case "openharmony-arm64"` 用 `process.dlopen` 依次尝试
   `DSH_SHARP_NODE`、`/data/storage/el1/bundle/libs/arm64/libsharp_ohos.so`、
   `/data/storage/el1/bundle/entry/libs/arm64/libsharp_ohos.so` 和 `/proc/self/maps` 里 libnode.so
   同目录的 `libsharp_ohos.so`。payload 不再带 `@ohos-ports/img-sharp-*` 包。
2. **native 库进 HAP libs**：`entry/libs/arm64-v8a/` 放 `@ohos-ports/img-sharp-openharmony-arm64`
   的 59 个文件（libvips 8.18.7 full + 依赖），其中 `sharp-linux-arm64-0.35.5.node` 改名
   `libsharp_ohos.so`（hvigor 只打包 `*.so` / `*.so.N`，不认 `.node`；构建时会 strip 并去 `.codesign`）。
3. **libnode.so 的 `DT_FLAGS_1` 加 `DF_1_GLOBAL`**：OHOS musl 重定位只搜 is_global 库 + 当前
   dlopen 的 head 依赖；node-bridge `dlopen(RTLD_GLOBAL)` libnode 只进 syms_next（dlsym 可见），
   后续 dlopen 的 sharp 库重定位时找不到 libnode 的 `napi_*`（报
   `Error relocating ... libsharp_ohos.so: napi_fatal_error: symbol not found`）。
   改的是 `oh_modules/.ohpm/@fellow99+node-runtime@*/.../libs/arm64-v8a/libnode.so` ——
   **执行 `ohpm install` 覆盖 oh_modules 之后要重新跑一次 `python3 scripts/patch-libnode.py`**，再构建 HAP。

验证：App 启动日志（`/log`）里有 `sharp candidate ... exists=` → `[sharp-ohos] loaded native from ...`
→ `sharp probe loaded {"vips":"8.18.7","sharp":"0.35.5"}`、`sharp probe encode ok`；
设备内 DSH 里 `web_fetch("http://127.0.0.1:8787/shot")` 后 `read_image(path)` 能直接看到截图。
已踩坑：文件放 `files/payload` 的 .so 会被 dlopen 命名空间拒绝（`No error information`）；tar 解包要恢复
可执行位（`extractTar` 已 `chmodSync`，stamp 前缀 `v2-`）；路径要对（`tmp/shots/`，绝对 `path`）。

## 7. 后台（Home / 最近任务上划可见）保持执行能力（2026-12-17）

实测：应用一退到后台就会被系统冻结 —— 8787 / 3081 的 TCP 连接被内核接受但无人处理，
curl 全部超时；回到前台即恢复。因此 `EntryAbility` 需要申请**连续任务（continuous task）**：

- `onBackground()` → `backgroundTaskManager.startBackgroundRunning(context, ['dataTransfer'], wantAgent)`
  （`DATA_TRANSFER` 类型，`KEEP_BACKGROUND_RUNNING` 权限 + module.json5
  `backgroundModes: ["dataTransfer"]` 已经声明）；成功日志 `continuous task up id=… notificationId=…`。
- `onForeground()` / `onDestroy()` → `stopBackgroundRunning(context)`（日志 `continuous task stopped`）。
- DATA_TRANSFER 连续任务 10 分钟不更新进度会被系统取消：启动后立刻调用一次、之后每 4 分钟调用
  `backgroundTaskManager.updateDataTransferProgress(context, {continuousTaskId, progressInfo})`
  （`continuousTaskId` 取自 `startBackgroundRunning` 返回的 `ContinuousTaskNotification`）。

实测（2026-12-17 00:06–00:12，设备（旧平板））：
- Home 后 3 s / 15 s / 25 s：`/info` → `hdc=ok`（~0.06 s），`/sh?cmd=echo bg-ok` → `bg-ok`（~0.16 s），
  `GET /shot` 0.9–9 s 返回 200，`127.0.0.1:3081` 仍 accept（HTTP 401 是 DSH 自身的 token 校验）。
- `uitest uiInput fling 1280 1570 1280 1250 300` 进入**最近任务（DSH 卡片上划可见）**后同样全部可用：
  `/info` 9 ms、`/sh` 88 ms、`/shot` 1.0 s、3081 有响应；`/sh?cmd=sleep 5;echo done-after-5s` 5.07 s 返回。
- 在 DSH 会话发“用一句话回答：2+2 等于几？”后立刻按 Home，25 s 后回前台看到回复
  “2 + 2 等于 4。” —— **Agent 在后台确实继续执行完了这一轮**。
- 没有连续任务时（修复前）：Home 后 `curl 8787/info` 5 s 超时、`/sh` 超时、3081 3 s 超时，回前台即恢复。

## 8. 后台浮窗提示（画中画 PiP，2026-12-17；状态机自动驱动版 2026-12-18）

`FLOAT_VIEW` / `SYSTEM_FLOAT_WINDOW` 属 system_basic（ACL），debug 签名装不上（`9568289`）；
系统「画中画（PiP）」不需要任何权限，用来做“退出应用后屏幕上留一句提示”的浮窗。
**窗口大小由系统按比例算，API 不能直接指定**（`defaultWindowSizeType`: 1=小窗，本机 480×66 设备像素；
2=大窗 981×123；`contentWidth/Height` 只决定比例；`updateContentSize` 只改比例、不给宽度）。

- `EntryAbility.initPip(windowStage)`（`loadContent` 回调里）：`PiPWindow.create(cfg, node)`，
  `typeNode.createNode(uiCtx, 'XComponent', {type: XComponentType.SURFACE, controller: xc})`，
  `contentWidth=1088 (PIP_W), contentHeight=150 (PIP_H), defaultWindowSizeType: 1, templateType: VIDEO_PLAY`（全自绘）。
- 自动出现：`ctl.setAutoStartEnabled(开关值)` —— Home/切走时系统自己拉起（`pip state=1 → 2` reason `autoStart`）；
  `onForeground()` 若仍在 STARTED/ABOUT_TO_START 则 `stopPiP()`（reason `requestDelete`）。不声明 `FLOAT_VIEW`。
- 画面（`agent/PipCard.ets`，OffscreenCanvas 1088×150 vp，白色 `fillRect` 铺满）：
  - 最左四瓣菱形图标（`STATUS_CX=94, CY=75, STATUS_R=46`）：45° 倾斜正方形被白色十字（线宽 `STATUS_CROSS_GAP=10`）
    切成 左上/右上/右下/左下 四块等腰直角三角形；`spinning`（有 agent 运行）时 `step=floor(Date.now()/1000)%4`
    按顺时针只点亮一块深灰 `#808086`，其余 `#D4D4D9`；不转时四瓣全浅灰。
    `EntryAbility` 在 running 时按 `schedulePipDraw(1000 - (Date.now()%1000) + 30)` 对齐整秒重绘（1Hz）；状态变化时 30ms 内重绘。
  - 文字（x=176, y=动态=`h/2`，maxW=`DOT_CX-DOT_R-12-TEXT_X`=796，`228px sans-serif`，**不加粗**；小窗下字高 ~34px
    ≈ 桌面应用名称；超宽 `fitText()` 截断加 …）。
  - 末尾单点（`DOT_R=28`，2026-12-18 按用户要求直径加倍；圆心 `DOT_CX=PIP_W-48-28=1012, DOT_CY=75`）：
    黄 `#F7B500`（待审批）/ 绿 `#34C759`（有新完成）/ 浅灰 `#C7C7CC`（无）。点颜色优先级：黄 > 绿 > 灰
    （待审批时即使有新完成也显示黄）。
  - 小点闪动：`EntryAbility.drawPipCard()` 检测到 `mode|dot` 变化时置 `pipBlinkLeft=6`，之后每帧
    `showDot = (pipBlinkLeft%2)===1`（6 隐 5 显 4 隐 3 显 2 隐 1 显 → 闪 3 次），每次画完 `--` 并 140ms 后重绘；
    闪完回到正常调度（running 对齐整秒 1Hz，否则等下次状态变化）。`PipCard.draw(surfaceId,text,dot,spinning,showDot,canvasH)`。
  - **坑 1（Canvas 单位）**：`OffscreenCanvas` 坐标按 vp，但 `font` 的 px 是画布**设备像素**（×2.375）：
    大窗里 `64px` 只有 ~20px 字高；小窗画布 228px ≈ 窗口里 34px。`getImageData(0,0,1088,150)` 回读的
    `img.width/height` 是设备像素（~2584×356）；必须把 `img.width, img.height` 传给 blit。
    （2026-12-17 的鲸鱼图标版本已按用户要求删除。）
- 状态机 `agent/PipNote.ets`（单例：plugin 推送 → 视图）：
  - 状态量：`gRunning`（任意 agent 运行中）、`gPending`（有 agent 等待回答或审批）、
    `gCompleted`（累计“运行结束”次数，插件推）、`gDoneBase`（回前台查看时的 completed 基准）、`gForeground`、`gEnabled`。
  - 档位优先级：`pending > done(gCompleted>gDoneBase) > running > idle`；
    文字：`DSH任务等待审批` / `DSH新完成了任务` / `DSH正在后台运行` / `DSH处于空闲状态`；
    `dot`：pending 黄 > done 绿 > 灰；`spinning = gRunning`。
  - `setAgentState(running|null, pending|null, completed|null)`（HTTP 更新用；JSON-RPC 只读）；
    前台时（`gForeground`）把 `gDoneBase = gCompleted`（前台看到的不算“新完成”）；
    `setPipForeground(true)` 对齐基准，`onBackground()` 里 `setPipForeground(false)`。
  - listener 以 `mode|dot|spinning|enabled` 去键，变化才通知 `EntryAbility`（STARTED 时 `schedulePipDraw(30)`）。
  - 开关：`Shell.ets` 左侧栏核心开关上方「浮窗 开/关」（▣ + 标签 + 状态点，96 高）；持久化 `${filesDir}/.pip_enabled`
    （`loadPipEnabled/savePipEnabled`）。关掉 → `applyPipEnabled(false)`：`setAutoStartEnabled(false)`，
    若 STARTED/ABOUT_TO_START 立即 `stopPiP()`；之后 Home 不再拉起 PiP。
- 状态来源（设备内 dsh 插件 `dsh-pip-status`，在 `dsh-user.tar.gz` 的 `plugins/dsh-pip-status/`；`cordis.patch.yml`
  insert `id: pip-status, name: dsh-pip-status`；`bootstrap.js` 的 `PLUGIN_PKGS` 已含它）：
  - 每 `pollMs=500`（加 `agent/status` 事件即时触发）计算：
    - `running` = `ctx.get('agents').list()` 里任意 `agent.status === 'running'`（按 `agent.session.id` 记集合）；
    - `pending` = `ctx.get('typertGateway').getPendingRemoteEvents()` 里存在 `approval/request` 或 `user-questions/request`；
    - `completed` = 上次 running 的 id 本次消失（idle/被释放）的次数累计（插件内存）。
  - 变化时 `fetch('http://127.0.0.1:8787/agentstate?running=…&pending=…&completed=…')`（1.5s 超时；失败保 key 重试）。
  - 注：插件 `ctx.logger` 走 logger service，不一定打到 stdout（查 `/log` 看不到 `[pip-status]` 属正常）。
- 实测（2026-12-18）：
  - 手动 `curl '…/agentstate?running=1'` → Home 后 PiP 显示转圈菱形 + `DSH正在后台运行`；
    `pending=1` → `DSH任务等待审批` 黄点；`completed=1` → `DSH新完成了任务` 绿点；回前台 → idle `DSH处于空闲状态` 灰点。
    裁剪图 `pip-state-running/pending/done/idle.png`；全屏 `shot-20261218-010248/010310/010332/010350.jpeg`。
  - 端到端（真插件）：`uitest uiInput inputText` 在 DSH 输入框输入 `请只回复：好。不要调用任何工具。` → Enter 发送 →
    1s 后 `/agentstate` 变 `running=true spinning=true text=DSH正在后台运行`（插件主动推）；按 Home → 截图
    `shot-20261218-010557.jpeg` 显示左上 `◈ DSH新完成了任务 •`（绿点；`completed=1 done=true`）；回前台后
    `/agentstate` 变 `mode=idle done=false completed=1`。
  - 小窗实测：截图量得卡片约 480×66 px（PIP 1088×150 之比 7.25；日志 scale=0.489214），
    转圈/状态图标与文字同高（~34px）。`defaultWindowSizeType: 1` 生效。
- 窗口尺寸研读（wm 源码 `/tmp/wm-src` 稀疏克隆）：`SceneSession::UpdatePiPRect` 只把 `contentWidth/Height` 比例
  设成 session request rect（`PIP_START`），真实窗口尺寸由系统算；`PiPController.updateContentSize(w,h)` 只改比例
  （`UpdatePiPRect(…, PIP_RATIO_CHANGE)`）；大窗宽度恒 981.166667px，高度随比例并夹 ≥114px
  （w=1600→981×123、w=900→981×218、w=2400/3200→981×114）→ 无法按字数自适应变宽。
- **比例异常（息屏→亮屏）与自动修复（2026-12-18）**：
  - 复现：Home 后 PiP 正常 981×135 px（截图 473×64），`power-shell suspend` 约 3 分钟后 `wakeup` 解锁，
    系统把窗口悄悄改成 **981×233**（截图 480×113，内容被纵向拉伸 ~1.7×），**既不触发 `pipWindowSizeChange`
    事件也不改 state**；4s / 30s 的短息屏不会触发。
  - 修复：`EntryAbility.startPipSizePoll()` 在 STARTED 时每 1500ms `ctl.getPiPWindowInfo()`（并订阅
    `pipWindowSizeChange`、STARTED 时先查一次）；`onPipSizeChange(w,h)` 比较 `w/h` 与 1088/150，偏差 >3% 时
    `ctl.updateContentSize(PIP_W, PIP_H)` 最多 3 次；实测日志：
    `09:07:26.264 pip size poll 981x233 (was 981x135)` → `26.265 pip ratio fix try=1 981x233` →
    `27.764 pip size poll 981x135 (was 981x233)` → 截图 473×64 恢复原样。仍不对则 `pipAdaptH=round(PIP_W*h/w)`
    并把 `canvasH` 传给 `PipCard.draw()`（画布按实际比例、内容垂直居中，不拉伸）。
  - 注意：hilog 的 `%{public}f` 打不出来（显示成 `=}f`），浮点要 `%{public}s` + `String(x)`。
- 证据（截图文件）：`shot-20261218-010557.jpeg`（端到端 done 绿点）、`pip-state-*.png`、
  `pip-tri-loader-montage.png`（1Hz 轮转 5 帧）、`shot-20261217-232238.jpeg`（开关关后无 PiP）、
  `shot-20261217-232258.jpeg`（开关重开恢复 PiP）、`shot-20261218-090209.jpeg`（息屏 3 分钟后的比例异常态
  480×113）、`shot-20261218-090727.jpeg`（poll + updateContentSize 后恢复 473×64）、
  `shot-20261218-090830/090831.jpeg`（状态变化闪点期间抓拍）。

## 9. Agent 文件删除能力（preset 覆写开启 apply_patch）

- 根因：`@deepseek-ai/dsh-tool-fs` 的文件删除只走内置 `apply_patch` 工具（`*** Delete File: <path>` / `Move to`），
  而 `dsh-web-app/presets/{standard,ptc,cordis}.patch.yml` 里 `tool-fs` 配置 `applyPatch: false`（`minimal` 更是
  `write:false/edit:false` 只读），所以 agent 没有删除工具；`/sh rm` 走 shell uid=2000，删不了 uid=2020270 的
  App 数据目录（Permission denied）。`dsh-tools` 的 `register`/`restrict` 只能在注册表侧裁剪，不能把现有工具打开。
- 修复：在 `profiles/web/cordis.patch.yml` 末尾追加三个 preset 行的覆写（id 必须与 bundle 里一致，且整段替换
  `config`，不能只写一个嵌套的 `tool-fs` 行）；从设备 `dsh-payload.tar.gz` 解出 0.2.2-rc.5 的 preset 原文整份照抄，
  只把 `- id: tool-fs` 的 `config.applyPatch: false` 改 `true`（保留其中的 `!!js` 表达式），每块加
  `name: '@deepseek-ai/dsh-agent-preset'`。`preset-minimal` 不动。
- 校验：`DSH_HOME=/tmp/dsh-home-test dsh --profile web --dump-config` 应能看到 `preset-standard` / `preset-ptc` /
  `preset-cordis` 各一条且 `applyPatch: true`；打包后设备 `/debug` 查 `files/.dsh/profiles/web/cordis.patch.yml` 为
  新大小（21,330 B），重启日志 `user files synced` 后生效。
- 端到端验证（2026-12-18 16:20，新设备（手机），`shot-20261218-162125.jpeg`）：新会话发
  「用 write 工具…创建 del_probe.txt…之后用 apply_patch 工具删除它（*** Delete File: del_probe.txt）。不要用 bash。」
  → 会话记录 `write` 创建成功 → `apply_patch` 入参 `*** Begin Patch\n*** Delete File: del_probe.txt\n*** End Patch`
  → 返回 `Success. Updated the following files: D …/payload/del_probe.txt` → 回复 `DELETED`；`/debug` 列
  `files/payload` 只剩 `node.log,dsh,dsh.stamp`。会话 markdown 存于 `/tmp/md-delprobe.md`
  （`/api/session.markdown?sessionId=<会话 id>`）。
- 与 bash 无关：App 沙箱不能 exec（`bootstrap.js` 的 `spawnSync('/system/bin/sh')` 探针 EACCES），`dsh-bash-local`
  硬编码 `spawn bash`，本次未改；命令类操作仍走 `/sh?cmd=` / 8787。

## 10. 启动闪退：Node/V8 JIT 需要 `ALLOW_WRITABLE_CODE_MEMORY`（2026-12-19）

- 现象：桌面点 DSH 图标，应用一闪后退出前台，上划最近任务仍可见卡片（用户复现 3–4 次）；不是普通生命周期
  问题，进程被 `SIGTRAP(TRAP_BRKPT)` 杀死。
- 证据链：从 `/data/log/hilog`（1000 个 gzip 归档，按 mtime 选时间段）`gzip -dc hilog.NNN | strings | grep`。
  失败启动的 node 日志：`Fatal error in , line 0`、`Check failed: 12 == (*__errno_location()).`；faultlogger
  `cppcrash-com.xiang.matepadshell-*.log`：`Timestamp 2026-12-19 11:14:37.158`、`PID 61321`、`Reason
  Signal:SIGTRAP(TRAP_BRKPT)@0x0000005d70901ff8`、`Tid 26924 node-MainThread`，栈：
  `#00 libnode.so v8::base::OS::Abort()+60` → `#01 V8_Fatal(char const*, ...)+496` →
  `#02 v8::base::OS::SetPermissions(void*, unsigned long, v8::base::OS::MemoryPermission)+144` →
  `#08 v8::Isolate::Initialize(...)+548` → `#09 node::NewIsolate(...)+468` → `#11 node::Start(int, char**)+888`
  → `#12 libnode_bridge.so+0x6644`。即 V8 Isolate 初始化对 JIT 内存 `mprotect` 失败，errno 非 ENOMEM 时
  `CHECK_EQ(ENOMEM, errno)` abort。
- 根因：`module.json5` 缺 `ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY`（API 14+ system_basic ACL）。
  缺权限时 mprotect 部分情况被拒 → 间歇崩溃（旧包历史启动中 11 次 SIGTRAP）。`--jitless` 能绕过但会让
  Node 失去 JIT/WebAssembly，未采用。
- 修复：
  1. `entry/src/main/module.json5` 的 `requestPermissions` 加
     `{"name":"ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY","reason":"$string:perm_reason","usedScene":{"abilities":["EntryAbility"],"when":"inuse"}}`。
  2. **重启 DevEco（重要）**：它缓存旧 manifest；不重启时「自动生成签名文件」出的 p7b `allowed-acls` 缺这一条
     （实测 20:47 的 p7b 只有旧 3 项目录 ACL，重启后 20:49 的 p7b 才含 4 项）。
  3. DevEco：文件→项目结构→签名配置→勾「自动生成签名文件」→ 限权提示列出 4 项（含 kernel.ALLOW_WRITABLE_CODE_MEMORY）
     → 继续/确定。生成 `~/.ohos/config/default_matepadshell_R7wT3q7Ei4LNbtg8bmtBXU-AaJwcQQZcXp1V3rOM0pE=.{cer,csr,p12,p7b}`，
     `allowed-acls` = ALLOW_WRITABLE_CODE_MEMORY + READ_WRITE_DOCUMENTS_DIRECTORY + FILE_ACCESS_PERSIST +
     READ_WRITE_DOWNLOAD_DIRECTORY；`device-ids` 仍同时含旧平板与新设备（UDID 已脱敏）。
  4. hvigorw 构建（20:50 `BUILD SUCCESSFUL 6s800ms` → HAP 331,395,365 B）→ `hd.sh stop` → `install -r` → `start`。
- 验证：`bm dump -n com.xiang.matepadshell | grep ALLOW_WRITABLE` 有声明（2 处）；`/agentstate` idle；启动
  `/log` 有 `runCli settled`；`/data/log/hilog` 无新 SIGTRAP。自动化连续 36 轮 `hd.sh stop` → 0.35 s →
  `hd.sh start` → 2.1 s 后 curl `127.0.0.1:8787/agentstate`：**36/36 OK**（20:53–20:55；`/log` 里 12-19 的
  11 次 `Check failed` 全部止于修复前 19:03:54，修复后 20:51:22、20:53:02…20:55:07 共 37 次 boot 无失败）。
  真实入口复核：21:00:37 `hd.sh stop` → Home → `uitest uiInput click 2256 800` 点桌面 DSH 图标 →
  21:00:38 新 `argv[0]=node` boot、21:00:45 `runCli settled`、`/agentstate` idle；截图
  `shot-20261219-210129.jpeg`（完整载入）；`shot-20261219-210221.jpeg`（Back 退到桌面后 PiP 空闲态）。
- 排障：`hilog -x` 环形缓冲仅约 20 s；历史在 `/data/log/hilog/hilog.NNN`，`hdc file recv` 或设备上
  `gzip -dc | strings`（文件里是 NUL 分隔的二进制文本，`grep -a` 可但慢）。本机 `ps` 的 STIME 在时钟跳变后
  不可靠；`/proc/<pid>/maps` 对 shell uid 不可读。命令行点 DevEco 对话框可用自写 `/tmp/click.swift`
  （CGEvent，屏幕点坐标 = 截图像素/2）与 `key code 36`（osascript click at 无辅助权限）。


## 11. 升级 dsh 0.3.0-rc.4（2026-12-22）

- 版本：`@deepseek-ai/dsh@0.3.0-rc.4`（npm `latest`；要求 Node `^24.22.3 || >=26.13.1`，本应用 libnode 为 26.13.0，可运行）。
- 负载裁剪：移除 macOS/Windows 专用大包（`libreoffice-kit-darwin-arm64`、`sherpa-onnx-darwin-arm64`、`@img/sharp-*`、`node-addon-require-builtin-darwin-arm64` 等），保留 `@img/colour`（sharp 0.35.5 依赖的纯 JS 包）与 `entry/libs/arm64-v8a/libsharp_ohos.so` 的 `openharmony-arm64` dlopen 补丁。压缩后 payload `dsh-payload.tar.gz` 109,556,024 B（解包约 42,620 文件）。
- 新增/修复的启动项：
  - `node-addon-require-builtin` 无 OHOS 预编译 binding；0.3.0 的 `dsh-app-boot` 会直接 `requireBuiltin('internal/modules/...')`。负载中 `node-addon-require-builtin/lib/index.js` 增加 JS fallback：native `createEntryApi` 失败时用 `node:module.createRequire(__filename)` 加载 `internal/*`；应用启动参数已含 `--expose-internals`，本地实测与模拟器均通过。日志：`[require-builtin] native binding unavailable ...; using --expose-internals JS fallback`。
  - `.credentials.yaml` 必须只属主可读写（`0600`），否则 0.3.0 的 `credentials-local` 报 `readable beyond its owner (mode 644)` 并保持 entry pending。种子中该文件已设为 600，`bootstrap.js` 的 `ensureUserFiles()` 每次启动会再 `chmodSync(..., 0o600)`。
  - 旧种子里的 `llm-deepseek.imageMaxBytes` 被 0.3.0 schema 拒绝（`replace model imageMaxBytes with imageTargetBytes`）。新种子只保留 `ui-chat.transcriptView: verbose`：默认模型和官方模型目录由 `@deepseek-ai/dsh-base` 提供（`agent-default-model: deepseek-official / deepseek-flash`，模型名 `DeepSeek-V4.1-Flash`、`DeepSeek-V4-Pro`）。
  - `dsh-tool-fs` 0.3.0 的 `applyPatch` 默认取 `edit`（默认 true），旧 0.2.2 的 `preset-standard` / `preset-ptc` / `preset-cordis` 整段覆写已移除；`minimal` 仍只读。0.3.0 新增 `chat` 预设（无 tool-fs）。
  - `@agents-anywhere/dsh-bridge-next@2.1.0` 的 peer 范围截止 0.2.x；在 `profiles/web/compatibility.json` 中声明兼容 `0.3.0-rc.4` 后可由 `dsh plugin` 加载。
- 模拟器验证（DevEco Studio 自带，`hdc -t 127.0.0.1:16555`；模拟器可安装未签名 HAP；端口映射 `本机 8788→模拟器 8787`、`本机 3082→模拟器 3081`）：
  - 干净卸载重装 v0.1.0 后启动日志依次出现：`extracted files 42620`、`flock patch applied`、`resource protocol patch applied`、`link patch applied`、`attachment patch applied`、`sharp probe loaded {"vips":"8.18.7","sharp":"0.35.5"}`、`[require-builtin] ... JS fallback`、`dsh web: http://127.0.0.1:3081/?token=...`、`runCli settled`；无 credentials / llm-deepseek 错误。
  - 外部 Chrome 经 `http://127.0.0.1:3082` 打开界面，选择工作区 `tmp`、填入临时测试 key 后：`deepseek-flash` 回答“OK”；文件工具测试创建 `emu_probe.txt` 并经 `apply_patch`（UI 显示“编辑 +0 -1”）删除，回复 `DONE`，`/agentstate` completed=2。
  - 测试环境：HarmonyOS 7.0.1 API 26 模拟器（arm64）；此前真机测试见 §10。所有测试凭据仅存在于模拟器临时数据中，发布种子与仓库不含任何 API key。
- 调试工具：启动时 `hdc fport tcp:3088 tcp:8787`、`hdc fport tcp:3082 tcp:3081`；若要读 WebView console，可临时在 `Shell.ets` 的 `aboutToAppear` 调 `webview.WebviewController.setWebDebuggingAccess(true)`（交付构建已移除），再转发 `localabstract:webview_devtools_remote_<pid>`。


## 12. DSH 0.4.0 旧 workflow/Ralph 预设迁移（v0.2.7）

- 症状：升级到内置 DSH 0.4.0 的应用后，从旧 0.3.0 版本保留下来的完整预设覆写（`files/.dsh/profiles/web/cordis.patch.yml` 里的 `preset-standard` 等）仍含 `model-workflow-ptc` / `workflow-ptc`（`@deepseek-ai/dsh-workflow-ptc`）、`tool-workflow`（`@deepseek-ai/dsh-tool-workflow`）插件行与 `workflowEngine` 隔离。新建会话失败：`新建会话失败: agent-preset/invalid: model-workflow-ptc (...): never started / tool-workflow (...): never started`；预设挂载失败还会让输入框占位在默认提示与「会话不可用」之间反复切换（看起来像闪动）。
- 修复：`entry/src/main/resources/resfile/node/bootstrap.js` 的 `migrateLegacyProfileConfig()` 每次启动扫描 `cordis.patch.yml`；`migrateLegacyPresetOverrides()` 调用 `stripRemovedLegacyPresetRows()` 按包名删除 workflow/Ralph 旧插件行（兼容旧 id）、去掉 `workflowEngine` 配置/`inject`/`isolate` 项与 `toolOrder` 中的 `workflow`/`ralph`、删除空键；`REMOVED_PLUGINS` 同时从 profile `package.json` 的 bundles/deps 与 `node_modules` 清理 6 个已移除包。幂等。
- 日志：`migrate removed workflowEngine config`、`migrate removed legacy preset row <id> <name> lines= N`、`migrate removed empty isolate key`、`legacy profile config migrated fields= N`；再次启动不再出现迁移日志。
- 设备侧检查：`GET /debug?cmd=/data/storage/el2/base/haps/entry/files/.dsh/profiles/web/cordis.patch.yml&read=1`（或 `filesDir` 对应路径）；预期无 `workflow`/`workflowEngine` 残留。端口转发：`hd.sh fport 18999 8787`，设备 `curl` 请求带 `--noproxy '*'`。
- 模拟器回归（v0.2.7，API 26）：用旧 0.3.0 预设生成坏数据可在 v0.2.6 复现上述错误；覆盖安装 v0.2.7 后迁移日志出现 4 项变更，新建会话成功，5 秒间隔截图输入框区域差异仅光标（均值 <0.1/255），日志无 `never started`/`agent-preset`。截图见 `~/harmony-dev/artifacts/shot-20261224-104119.jpeg`（修复前）与 `shot-20261224-104353.jpeg`（修复后）。
