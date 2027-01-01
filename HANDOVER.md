# dsh-ohos 通用版 · 交接资料

> 本文档面向接手开发者：**现状、架构、构建签名、发布流程、升级兼容、设备实测方法、已知限制与待办**。
> 功能与使用看 [README.md](README.md)；版本记录看 [CHANGELOG.md](CHANGELOG.md)；
> 自调试与 0.3.0 升级看 [docs/SELF-DEBUG.md](docs/SELF-DEBUG.md)；插件体系看 [docs/PLUGINS.md](docs/PLUGINS.md)；权限看 [docs/PERMISSIONS.md](docs/PERMISSIONS.md)。
> 整理时间：2026-12-23；v0.2.5 发布更新：2026-12-24；v0.2.6 发布更新：2026-12-24；v0.2.7 发布更新：2026-12-24；v0.2.8 发布更新：2026-12-24；v0.2.9 发布更新：2026-12-24；v0.2.10 发布更新：2026-12-27；v0.2.11 发布更新：2026-12-29；v0.2.12 发布更新：2026-12-29；v0.2.13 发布更新：2026-12-31；v0.2.14 发布更新：2027-01-01（同日 MatePad Mini 真机复测）。

---

## 1. 一页速览

| 项目 | 值 |
|---|---|
| 定位 | 通用版（无内置 API Key / 无账号），可装到任意支持的 HarmonyOS 平板/手机；带应用内更新、设置面板、CUA、插件安装器 |
| 工程目录 | `~/harmony-dev/matepadshell-generic` |
| Git / 远端 | `origin https://github.com/dengxiangtian114-cloud/dsh-ohos`，分支 `main`，v0.2.7 发布提交 `5da5fcd`（`fix: migrate removed 0.4.0 workflow presets`），v0.2.8 发布提交 `4de668b`，v0.2.9 发布提交 `0a95f90`，v0.2.10 发布提交 `f68459e`，v0.2.11 发布提交 `41abefd`（清单修复 `03f7e4f`），v0.2.12 发布提交 `b1d7953`，v0.2.13 发布提交 `92b1249`，v0.2.14 发布提交 `901ce91`（真机复测文档更新提交见 `git log -1`） |
| 包名 | `com.xiang.matepadshell`（与定制版相同，同设备互相覆盖） |
| 应用版本 | **v0.2.14 / versionCode 1000016**（`AppScope/app.json5`；`build-profile.json5` 的 signingConfigs 为 `[]`） |
| 内置 DSH | `@deepseek-ai/dsh@0.4.1-alpha.2`（payload 为 Release 资产，git 忽略；alpha 预发布分支） |
| 目标系统 | HarmonyOS / OpenHarmony API 26，arm64；`compatibleSdkVersion` / `targetSdkVersion` `"6.0.0(20)"`；实测 DevEco Studio 26.0.1 + SDK 26.0.1 |
| 许可证 | MITNC-1.0（MIT + No Claude License，见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)） |
| 最新 Release | `https://github.com/dengxiangtian114-cloud/dsh-ohos/releases/tag/v0.2.14`（Latest） |

**Release v0.2.14 的 8 个资产**（含 `SHA256SUMS`，与 `~/harmony-dev/dist/dsh-ohos-v0.2.14/SHA256SUMS` 一致）：

| 资产 | 大小 / 说明 |
|---|---|
| `dsh-ohos-v0.2.14-signed-debug.hap` | 284,592,771 B；作者调试 Profile 签名，含 MatePad Mini / MatePad Air / 模拟器登记 UDID（versionCode 1000016，84 个 zip 条目）；sha256 `d71c5f715da17e1c8cab1f51c5d33cd54f4b5e178b797d97b3eeb53da0c0cc1f` |
| `dsh-ohos-v0.2.14-unsigned.hap.unsigned` | 282,809,520 B；**扩展名 `.hap.unsigned`**，避免旧更新器误选；sha256 `f06c31887f988369341b0506a56616c12feb44cdfbef0bfdb5132c976aa4980c` |
| `update-manifest.json` | 58,406 B；v0.2.13 → v0.2.14 增量清单：427 块（354 块带 `from`，73 个 Range），复用 165,822,464 B，网络 118,770,307 B（约 113.27 MiB，单次上限 4 MiB）；sha256 `926541f74366d6bb20f6c77038f17981dc5435ba250cf400718a640723f18613` |
| `dsh-payload-0.4.1-alpha.2-ohos-arm64.tar.gz` | 111,613,842 B；DSH 0.4.1-alpha.2 payload（解包 43,635 个文件，tar 条目 48,765）；sha256 `06725ee26bc894019648326bd44ff894b408090fe26cbc633dfc182c27616353` |
| `dsh-native-libs-v0.2.14-arm64.tar.gz` | 19,357,398 B；`entry/libs/arm64-v8a` 的 59 个原生库（内容同 v0.2.4–v0.2.13，按 v0.2.14 改名沿用）；sha256 `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d` |
| `dsh-user-seed-v0.2.14.tar.gz` | 4,659,715 B；空凭据最小种子（3 个随包插件；compatibility 含 `0.3.0-rc.4` / `0.4.0-alpha.1` / `0.4.0-rc.1` / `0.4.0-rc.2` / `0.4.1-alpha.1` / `0.4.1-alpha.2`）；sha256 `5f7299973ad3b5fbc52ebb7bc44e5275dfbddf735f6b332dbcbe7b5503ad4500` |
| `dsh-opencode-go-0.7.4-ohos-bundle.tgz` | 16,523,452 B；离线插件包含自带 node_modules（沿用）；sha256 `68b792377abe0d8bd1fbfa25bdd14476c8fde5e0b4315a4c992b65eacebd0b89` |
| `SHA256SUMS` | 704 B；上述 7 个资产（不含自身）的 SHA-256 清单；sha256 `20e463cc569a3f482472723603333b91e1cd1e764efd6018c85bb00ea1450929` |

> 说明：v0.2.14 将内置 DSH 升到 `@deepseek-ai/dsh@0.4.1-alpha.2`（payload 111,613,842 B / 解包 43,635 文件 / tar 条目 48,765，种子 compatibility 加 `0.4.1-alpha.2`），`versionCode 1000016`。在 HarmonyOS 7.0.1 模拟器上用真实模型验证搜索：图片搜索（`text_to_image`）返回缩略图与 3 个图片 URL；文本 `web_search` + `web_fetch` 读取官方页面成功；`image_to_image` 以直达静态图 URL 成功、跨源 301 URL 被 DSH web_fetch 拒绝（DeepSeek API 400）；多查询 `queries` 一次返回两组来源；重装最终 signed 包后再次图片搜索成功。搜索实现由 DSH 0.4.1-alpha.2 的 `dsh-tool-web` + DeepSeek Search API 提供，`web_search` 参数为 `queries` / `type`，没有 `maxResults`。PTC `worker_threads` 补丁在 alpha.2 上继续生效。MatePad Mini 真机（OpenHarmony 7.0.0.130 / API 26）以电脑 `hdc install -r` 覆盖安装正式 signed 包后，用真实模型复测图片搜索、文本搜索 + `web_fetch`、以图搜图与多查询 `web_search` 全部成功，旧会话、凭据与 14 个 bundle 保留（见 §2、§7）。

> 说明：v0.2.13 修复 DSH 0.4.1-alpha.1 默认「智能体模式」PTC 工具因 `process.execPath` 为 `/system/bin/appspawn` 而全部失败的问题：`bootstrap.js` 新增幂等 `patchPtcRuntimeOhos()`，以 `DSH_OHOS_PTC_WORKER=1` + `node:worker_threads` 托管 PTC `process.js`，使用 `parentPort`/`postMessage` 传输私有控制通道与输出，并在 worker 内本地化 cwd（绕过 worker_threads 不支持的 chdir）。host Node 26 真实 NodePtcRuntime 测试通过（inspect 输出 `hello-from-ohos-ptc 5`，stateOwner 保留 `retained 42`，binding 与 release 正常）；模拟器覆盖安装 v0.2.13 后日志两条 `ptc runtime ... patch applied`、core/dsh web/runCli 正常（`shot-20261231-142839.jpeg` 设置页 v0.2.13）。此版不重新打包 payload，不绕过应用沙箱 exec 限制。v0.2.12 将内置 DSH 升到 `@deepseek-ai/dsh@0.4.1-alpha.1`（payload 43,501 文件 / 111,180,768 B，种子 `compatibility.json` 加 `0.4.1-alpha.1`），`versionCode 1000014`；模拟器完成 v0.2.11 覆盖升级、全新数据启动与 8 个运行时补丁验证。v0.2.11 将内置 DSH 升到 `@deepseek-ai/dsh@0.4.0-rc.2`（payload 43,291 文件 / 110,755,968 B，种子 `compatibility.json` 加 `0.4.0-rc.2`），`versionCode 1000013`；模拟器完成 v0.2.10 覆盖升级、全新数据启动、设置/插件页/DSH 版本验证。v0.2.10 将内置 DSH 升到 `@deepseek-ai/dsh@0.4.0-rc.1`（payload 43,283 文件 / 110,753,200 B，种子 `compatibility.json` 加 `0.4.0-rc.1`），加入核心启动进度白屏与画中画核心三态/长文案自适应，`versionCode 1000012`（高于测试 mock 的 1000011，便于模拟器/真机正常覆盖）。v0.2.9 修复真机应用内更新的最终根因：`HdcClient.pushFile` 用 `fs.readSync(fd, buf, { offset: 0, length: n })` 在真机上每轮回读文件头，283 MB 上传全为首块副本（远端 SHA-256 `0dbf462e…`）；v0.2.8 的远端校验发现不符后回退 base64（约 85 KB/s），v0.2.6/v0.2.7 无校验则让 `bm install` 报 `9568320 no signature file`。改为 `fs.readSync(fd, buf)` 顺序读后，MatePad Mini 原生上传 283 MB 约 2.2 秒、远端摘要一致；并在真机完成 v0.2.9→mock v0.2.10 的应用内更新 E2E（2 秒写入 42.3 MB / 270.2 MB，123.0 MB/s，约 6 秒安装完成，旧会话/数据保留）。v0.2.8 的串行发帧、256 KiB 块、失败关闭通道、12 KiB base64 哨兵回退与 `bm install` 前远端 SHA-256 校验保留；v0.2.7 的 DSH 0.4.0 旧预设迁移与 `/debug?read=1` 保留。此前 v0.2.4 及更早的真机记录为历史快照。

---

## 2. 交接时点的设备实测状态

| 设备 | 状态 |
|---|---|
| MatePad Mini `6MFBB25A09200145`（MLR-AL00，OpenHarmony 7.0.0.130，API 26，2560×1600） | 2027-01-01 20:20 通过电脑 `hdc install -r` 覆盖安装正式 signed v0.2.14（versionCode 1000016）成功；`bm dump` 确认 versionCode 1000016 / versionName 0.2.14，旧会话、凭据与 14 个 bundle 保留（`user credentials preserved`、`user package merged bundles= 14 deps= 7`、`user cordis.patch.yml preserved`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 14`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`）。在新建会话中用真实模型实测图片搜索、文本搜索 + `web_fetch`、以图搜图与多查询 `web_search` 全部成功，见 §7。 |
| MatePad Air `5TZBB25901201240`（LRT-W20，API 26，OS `LRT-W20 7.0.0.130(SP8C00E130R2P3)`，UDID `0DF4ACA1214FD5A8A0AF0A7681EF9B74E089708E7B5C0114A5170DC5B8AB1900`） | 运行 v0.2.9 / 1000010（由 v0.2.4 经 USB 覆盖安装，旧会话与凭据保留）；从 v0.2.9 应用内升 v0.2.12 时因 manifest base 为 v0.2.11，增量基线不匹配（`base=0`），且回退多 Range 路径耗时较长，未完成升级。v0.2.12/v0.2.13 跨版本更新策略见 §8/§10。 |
| 模拟器 `127.0.0.1:5555`（旧脚本默认 `16555` 为历史地址） | HarmonyOS 7.0.1 / OpenHarmony 7.0.0.130 模拟器（API 26，arm64）；**当前安装 signed v0.2.14（284,592,771 B，versionCode 1000016，sha256 `d71c5f71…`）**。2027-01-01 覆盖安装正式包并启动：`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`runCli settled`；种子从测试标记同步回正式标记（`mark= v2-4659715-5f7299973ad3b5fb prev= v2-4659728-0a262848da3ae786`）。配置 DeepSeek API Key 后以真实模型完成图片搜索、文本搜索 + web_fetch、以图搜图、多查询 web_search，并在最终 signed 包上复测图片搜索（截图 `shot-20270101-190643/190757/190937/191035/191614.jpeg`）；详见 §7。模拟器 quickboot 可能损坏文件传输通道，需 `-bootMode coldboot`。 |

---

## 3. 仓库结构

```
~/harmony-dev/matepadshell-generic/
├── AppScope/app.json5                  # bundleName com.xiang.matepadshell；version 0.2.14/1000016
├── build-profile.json5                 # signingConfigs: []（保持干净；构建时临时注入 .sign/sign-config.json5）
├── entry/src/main/module.json5         # 权限（约 75 项，含 JIT ACL）+ debug=true + EntryAbility
├── entry/src/main/cpp/                 # NAPI：libpipdraw.so（画中画卡片）
├── entry/libs/arm64-v8a/               # 59 个原生库（gitignore；Release 的 native-libs 资产）
├── scripts/patch-libnode.py            # libnode DT_FLAGS_1 加 DF_1_GLOBAL（ohpm install 之后要重跑）
├── entry/src/main/ets/
│   ├── entryability/EntryAbility.ets   # 启动、后台 dataTransfer、PiP、唤醒
│   ├── pages/
│   │   ├── Shell.ets                   # 左栏三项 + 设置面板（更新源/检测更新/进度/模型设置/阅读更新说明/核心/浮窗 等）
│   │   ├── DshWeb.ets                  # 127.0.0.1:3081 WebView（AA 页为另一 WebView，手动登录）
│   │   ├── Terminal.ets                # 设备内控制台
│   │   └── MarkdownReader.ets          # 内置 Markdown 阅读器（H1-H3/列表/引用/代码块/表格/粗体/行内代码/链接）
│   ├── agent/
│   │   ├── UpdateManager.ets           # 检测/下载/校验/安装 + UpdateProgress
│   │   ├── CuaBridge.ets               # cua 通道：设备内 8787 /sh 或宿主桥 8790 /run
│   │   ├── RpcServer.ets / SelfDebug.ets / PipCard.ets / PipNote.ets
│   │   └── ...
│   ├── common/AaScripts.ets            # 仅主题（无账号/密码）
│   └── hdc/HdcClient.ets, HdcProto.ets
├── entry/src/main/resources/resfile/
│   ├── node/bootstrap.js               # 1185 行：补丁（含 v0.2.13 patchPtcRuntimeOhos）+ 种子合并 + 迁移 + ensurePlugins + 核心监督
│   ├── node/execa-ohos.js              # 纯 JS 插件安装器 shim（替代 pnpm/git/npm exec）
│   ├── dsh/dsh-payload.tar.gz          # dsh 0.4.1-alpha.2 payload（gitignore，Release 资产）
│   └── dsh-user.tar.gz                 # 最小用户种子（4.6 MB，gitignore，Release 资产）
├── entry/src/main/resources/base|en_US|zh_CN/element/strings.json
├── docs/                               # SELF-DEBUG.md / PLUGINS.md / PERMISSIONS.md
├── tools/
│   ├── cua-host-bridge.mjs             # Mac 侧 8790：/ping /run /install-hap /install-progress
│   ├── update-fixture/                 # 本地 release 夹具（PORT / HAP_PATH / MOCK_VERSION / THROTTLE_BPS / NOTES_FILE）
│   └── market-fixture/                 # 本地 npm registry + 插件索引（8801；probe 插件）
├── README.md / CHANGELOG.md / HANDOVER.md / LICENSE / THIRD_PARTY_NOTICES.md
└── .sign/sign-config.json5             # gitignore：DevEco 自动签名生成的签名配置（含 3 UDID profile）
```

`entry/libs/`、`entry/oh_modules/`、`oh_modules/`、`.sign/`、`*.hap`、payload、seed、`build-profile.json5.bak` 等均被 `.gitignore` 忽略。

---

## 4. 关键架构

### 4.1 启动（`bootstrap.js`，单入口 Node）

1. `EntryAbility` 启动 `@ohos/node_runtime`，执行 `resfile/node/bootstrap.js`；主线程为监督者，worker 跑 `dsh web`（3081），控制口 `127.0.0.1:3999/__core/{status,start,stop}`。
2. `main()` 顺序：`ensurePayload()`（解 payload 到 `files/payload/dsh`，`v2-<size>` 标记）→ 补丁 `patchPayloadForOhos / patchCuaPlatform / patchPluginManagerOhos / patchClientTitleFallback / patchResourceAddress / patchSessionLink / patchAttachmentOhos / patchPtcRuntimeOhos` → sharp 自检（`DSH_SHARP_NODE`、`libsharp_ohos.so`）→ `ensureUserFiles()` → `migrateLegacyProfileConfig()` → `ensurePlugins()` → 启动核心。
3. 补丁必须幂等；每个打补丁时打印 `… patch applied`（如 `client title cache patch applied`、`client title fallback patch applied`、`resource protocol patch applied`、`attachment patch applied`）。

### 4.2 用户种子同步（v2 合并，区别于定制版）

`ensureUserFiles()` 用 `v2-<压缩包字节数>-<sha256 前 16 位>` 作 `.synced` 标记（种子没变直接返回）。种子变了时：
- 先把压缩包解到 `files/.dsh`（覆盖种子内的文件，如 skills、cordis.patch.yml、plugins、profile-deps、package.json）；
- **保留设备旧 `.credentials.yaml`（仅首次用种子空文件）**，并强制 chmod 0600（DSH 要求 `readable beyond its owner` 检查）；
- `mergeUserPackage(seedPkg, oldPkg)` 合并 `dsh.profile.bundles` 与 `dependencies`（保留用户已装插件）；
- **保留设备旧 `profiles/web/cordis.patch.yml`**（用户/插件改动不被覆盖）；
- 写回新 mark。日志关键字：`user credentials preserved`、`user package merged bundles=… deps=…`、`user cordis.patch.yml preserved`、`user files synced N`。
- 写入种子 `.credentials.yaml` 版本（`version:1`）记录的是 DSH 新格式；空库也会写。

其它文件（skills/、plugins/ 种子插件等）会被种子覆盖；`ensurePlugins()` 接着把种子里的 3 个随包插件**强制覆盖**到 `profiles/web/node_modules`，`profile-deps` 仅补齐缺失依赖，并把 3 个包名补进 `bundles`。

### 4.3 DSH 0.3.0 旧配置/预设迁移（`bootstrap.js`，对设备已有 `cordis.patch.yml` 幂等）

`migrateLegacyProfileConfig()` 扫描 `files/.dsh/profiles/web/cordis.patch.yml`（只改目标字段，其余原样）：
- `llm-deepseek` 块：`imageMaxBytes:` → `imageTargetBytes:`（0.3.0 模型 schema 改名，旧字段会让 `llm-deepseek` 激活失败 → `agentAvailable:false`）
- `agent-default-model` 块：`provider: dsh-opencode-go` → `deepseek-official`；`model: deepseek-v4.1-flash` → `deepseek-flash`
- `migrateLegacyPresetOverrides()`：全局 `@deepseek-ai/dsh-tool-office` → `@deepseek-ai/dsh-tool-document`；`@deepseek-ai/dsh-tool-executor-ptc` → `@deepseek-ai/dsh-tool-registry-ptc`；在 `preset-standard` 的 `present` 前补 `@deepseek-ai/dsh-tool-cordis`（已存在则跳过）。
- 日志 `migrate llm-deepseek ...`、`legacy profile config migrated fields= N`；重复执行无改动。
- 旧 `dsh-opencode-go` 插件 0.5.4 与新 DSH 不兼容 → 用户需装 0.7.x（见 §5.3）；`REMOVED_PLUGINS` 已改为 0.4.0 移除清单，不再清理 `dsh-opencode-go`。
- **v0.2.7（DSH 0.4.0 workflow/Ralph 移除迁移）**：`stripRemovedLegacyPresetRows()`（由 `migrateLegacyPresetOverrides()` 调用）按插件 `name` 删除旧预设列表中的 `@deepseek-ai/dsh-workflow-ptc`、`dsh-tool-workflow`、`dsh-client-ui-workflow-run`、`dsh-tool-ralph`、`dsh-workflow-worker-thread`、`dsh-experimental-ralph-bundle` 行（兼容 id `workflow-ptc`/`model-workflow-ptc`），只删无 `name` 的顶层覆盖；清理 `workflowEngine` 配置及 `inject`/`isolate` 中的项、`toolOrder` 中的 `workflow`/`ralph` 项，删除变空的 `isolate`/`inject`/`toolOrder` 键。`REMOVED_PLUGINS` 同列 6 个包：`mergeUserPackage()` 过滤旧 bundle/deps，`ensurePlugins()` 从 profile `node_modules` 与插件源目录删除。日志 `migrate removed ...`、`legacy profile config migrated fields= N`；重复启动无改动。

### 4.4 标题缓存回退（v0.2.1）

`patchClientTitleFallback()` 在运行时修改两个已安装插件：
- `@deepseek-ai/dsh-api-session-controller/lib/client.js`：`this.list.set(...)` 后把 `byId` 的 `displayTitle` 写入 `globalThis.__dshOhosSessionTitles`（Map，id→标题）。
- `@deepseek-ai/dsh-client-ui-conversation/lib/client.js`：`deriveAncestry` 返回空链（会话被移除/不可用）时，从缓存恢复 `{id, displayTitle, subagent:false}`。
- 修复：打开「会话不可用」会话时顶部显示原始 UUID 的问题。校验：`node --check` + 用临时提取的 `deriveAncestry` 单测。启动日志两条 `client title cache patch applied` / `client title fallback patch applied`。

### 4.5 插件安装器 shim（`execa-ohos.js`）

- 通过 `patchPluginManagerOhos()` 替换插件管理器里的外部命令调用（`pnpm`/`git`/`npm`），纯 JS 完成：读 npm registry tarball → 校验 → 解包到 profile `node_modules` → 链接 bin → 更新 `package.json` 的 `bundles`/`dependencies`。
- `function missingNpmDependencies(manifest, cwd, bundledDir)`：依赖在 profile `node_modules` **或 tarball 自带 `node_modules`** 任一存在即满足（`dsh-opencode-go@0.7.4` 离线包靠此安装）；都缺才报错。
- 插件市场：种子启用 `@deepseek-ai/dsh-experimental-plugin-market-bundle`，设置→插件→发现，索引来源可填 npm / JSON / GitHub 索引；模型侧工具 `plugin_manager`（`install_bundle` 等）有「允许一次」审批。验证夹具 `tools/market-fixture/`（8801）。

### 4.6 CUA（`dsh-cua-harmonyos` + `CuaBridge.ets`）

- `plugins/dsh-cua-harmonyos`（0.1.0）实现 `@deepseek-ai/dsh-cua` 工具集（`getCapabilities / getApps / getState / click / invoke / typeText` 等），设备侧通过 `@ohos.accessibility`、`@ohos.screenshot`、无障碍/输入能力工作；要求运行中 App 的无障碍服务可用、设备解锁。
- `CHANNEL_ROUTING`（provider guidance + systemPrompt section `dsh-ohos:channel-routing`）：**应用内用 `cua`**；应用外用开发者调试（8787 `/sh`，不可用回退 8790 `/run`）。
- `CuaBridge.ets` transport `auto`：优先探测宿主桥 `127.0.0.1:8790/ping`（用 `/run?cmd=` 或 `/sh?cmd=` 走设备内 hdc），再回退 `rpcUrl` 8787。**`tools/cua-host-bridge.mjs` 只在 Mac 上跑**（开发期工具，不进 HAP）：`CUA_HDC_TARGET=<key> node tools/cua-host-bridge.mjs`，默认端口 8790；设备侧 `hdc -t <key> rport tcp:8790 tcp:8790`（模拟器/真机都需要把 8790 反向转发到设备，设备里的 App 才能访问 127.0.0.1:8790）。
- 宿主桥端点：`GET /ping`、`GET /run?cmd=`（30s 超时，hdc shell）、`POST /install-hap`（body=HAP 或 JSON url）、`GET /install-progress`（返回 `activeJob`：active/step/detail/downloaded/total/speed/percent/done/ok）。

### 4.7 设备内回环 8787（`RpcServer.ets`）

同定制版：`/info`、`/sh`、`/pty`、`/shot`、`/debug`、`/log`、`/agentstate`，底层 `HdcClient` → `127.0.0.1:8710`。`/debug?cmd=<path>` 返回 stat；v0.2.7 起加 `&read=1` 对 ≤2 MiB 普通文件返回 `content`（只读，排查 `cordis.patch.yml`/`cordis.yml` 等 600 文件用）。**设备内 hdcd TCP 需在线**：USB 下执行 `hdc -t <key> tmode port 8710`（设备会重启一下；之后 `/info` 显示 `hdc=ok`）；或设备开启无线调试。Mac 侧访问用 `hdc fport tcp:17899 tcp:8787`。

### 4.8 应用内更新（`UpdateManager.ets` + `Shell.ets` + `MarkdownReader.ets`）

- 来源：`github`（`https://api.github.com/repos/<REPO_PATH>/releases/latest`）、`gh-proxy.com` 镜像（`https://gh-proxy.com/` 前缀）、`custom`（用户填 `http://…/releases/latest` 或 `…/releases` 风格地址）。
- 选包：优先 signed（名称含 `signed` / 不含 `unsigned`）、否则 unsigned；比较 `versionName`（源码把 Release 的 `tag_name` 去掉前缀 `v`、按版本段比较）。同时查找 Release 中的 `update-manifest*.json` 资产作为可选增量清单。
- 资源比对与下载（v0.2.6 起）：
  - 若 Release 带 `update-manifest*.json`，先取回清单（`manifest.version` 必须等于 latestVersion、`manifest.target.name` 必须等于选中的 HAP 资产名），再把设备侧已安装的 `/data/storage/el1/bundle/entry.hap` 与清单逐块比对：`from` 块按偏移从本机 HAP 读取，`ref` 块用 HTTP Range 下载（要求 206，带重试 3 次），写入 `files/updates/<name>.part`；每次暂停/继续以块为断点，保留 `.part`。
  - 无清单时走 2 MiB Range 分块；后端不支持 Range（HTTP 200）回退整包下载。最终整包 SHA-256 需等于资产 `digest`（`sha256:…`）再原子改名。
  - 清单统计（v0.2.5→v0.2.6）：500 块，复用 280,051,712 B，网络 3,209,922 B，46 个 Range 请求；（v0.2.6→v0.2.7）：508 块，复用 280,215,552 B，网络 3,053,358 B，47 个 Range 请求；（v0.2.7→v0.2.8）：506 块，复用 280,117,248 B，网络 3,160,153 B，46 个 Range 请求；（v0.2.8→v0.2.9）：510 块（463 块复用），复用 280,199,168 B，网络 3,078,330 B，47 个 Range 请求；（v0.2.9→v0.2.10）：386 块（342 块带 `from`），复用 165,170,798 B，网络 118,553,541 B（约 113.06 MiB，44 个 Range 请求）；（v0.2.10→v0.2.11）：426 块（353 块带 `from`），复用 165,826,732 B，网络 117,901,688 B（约 112.44 MiB，73 个 Range 请求，单次上限 4 MiB）；（v0.2.11→v0.2.12）：428 块（355 块带 `from`），复用 165,817,764 B，网络 118,336,631 B（约 112.85 MiB，73 个 Range 请求，单次上限 4 MiB）——三次 payload 整体升级，复用率均显著降低；（v0.2.12→v0.2.13）：525 块（477 块带 `from`），复用 281,638,274 B，网络 2,520,279 B（约 2.40 MiB，48 个 Range 请求）——仅改 app 补丁，复用率高。（v0.2.13→v0.2.14）：427 块（354 块带 `from`），复用 165,822,464 B，网络 118,770,307 B（约 113.27 MiB，73 个 Range 请求）——payload 整体升级，需下载大部分 payload。初版清单（399 块/46 Range）把连续差异合并成 115.8 MB 单 Range，MatePad Mini 境内镜像更新在第 392/399 块 `Operation timeout`；生成器增加 `--max-range`（默认 4 MiB）后重生成并替换 Release 清单。生成器 `tools/make-update-manifest.py`（`--target/--base/--version/--base-version/--out`，可选 `--chunk-size/--min-chunk/--merge-gap/--max-range`），夹具 `MANIFEST_PATH`。
  - 下载控制（`UpdateControl`）：`pause()` / `resume()` / `cancel()`；设置面板进度卡片在下载阶段提供「停止下载」「继续更新」「删除下载项」。
- 校验与安装：
  - 优先宿主桥：`POST http://127.0.0.1:8790/install-hap`（`UpdateManager` 里 `BRIDGE_BASE`），宿主桥下载/接收 → 写 `/tmp/dsh-ohos-updates/<name>` → `hdc install -r`；进度转到 `GET /install-progress`。
  - 回退设备内 hdcd：`HdcClient.pushFile()` 走 hdc 原生文件协议—`WAKEUP_SLAVETASK(12)` → `FILE_CHECK(3001)` → `FILE_BEGIN(3002)` → `FILE_DATA(3003)`（64 B `TransferPayload` 前缀 + 数据帧）→ `FILE_FINISH(3004)`。**v0.2.8 加固**：`WAKEUP`/`CHECK` 严格串行等待 `tcp.send` 完成，BEGIN 等待 8 s；数据块上限 huge 256 KiB / stable 48 KiB；所有失败分支发送 `CHANNEL_CLOSE`。**v0.2.9 修复**：本地读取从 `fs.readSync(fd, buf, { offset: 0, length: n })` 改为顺序 `fs.readSync(fd, buf)`；此前真机每块都重读文件头（1081 块全为首块），导致远端 SHA-256 不符并回退 base64。失败回退 `pushFileFallback()`：12 KiB/块（约 16 KiB base64），截断与写入命令带 `&& echo __DSH_OK__ || echo __DSH_FAIL__` 哨兵；写入后用设备 `sha256sum` 核对 `/data/local/tmp/dsh-ohos-update.hap` 与本地期望 SHA-256 一致才执行 `bm install -r -p`，不一致或写入失败直接停止并报告远端/期望摘要。模拟器无 hdcd，已用本地 mock hdcd 验证原生成功、`--corrupt-native` 自动回退、`--reject-file` 直接回退；v0.2.9 已在 MatePad Mini 真机验证原生协议（283 MB 约 2.2 秒、SHA-256 一致）及应用内更新到 mock v0.2.10 成功。
- `UpdateProgress`：`{step, detail, downloaded, total, speed, speedLabel, percent, reused, network, stoppable}`，由 `Shell.ets` 的 `updateProgressPanel()` 每 250ms 刷新；步骤文案：`正在检测更新…` → `正在下载更新包/正在接收安装包数据/正在下载分块 …` → `已暂停` → `正在安装更新包` → `安装完成`。
- Release notes：Release 正文（Markdown）> 3 行摘要 + 「阅读更新说明」→ `MarkdownReader` 独立面板（支持标题/粗体/行内代码/链接/列表/引用/代码块/表格；表格分隔行跳过，引用竖条用 border-left 渲染）。超 20,000 字符截断加 `…`（v0.2.1 是 1200）。
- 更新后保留数据依赖 `hdc install -r` + bootstrap 的 v2 合并逻辑。

### 4.9 后台与 PiP、AA、Terminal

- 后台：`dataTransfer` 连续任务每 4 分钟 `updateDataTransferProgress`；`onForeground()` 停止。
- 核心启动进度白屏：`bootstrap.js` 的 `progress(step, detail)` 写 `filesDir/.core-progress.json`（含解包文件计数、用户种子同步、插件复制、Node Worker、DSH 模块/服务等阶段）；`Shell.ets` 仅在 `coreOn && pane===0 && pageState!=='ready'` 时每 250ms 读进度并显示白底页面（标题「DSH 核心正在启动」+ 步骤 + 当前动作 + 耗时），结束/关闭/失败隐藏；切到 Agents 或 Terminal 时遮罩不覆盖其他 pane。
- PiP：`PipNote.ets` 状态机 + `PipCard.ets` + `libpipdraw.so`；状态由 `dsh-pip-status` 插件推送经 `/agentstate` 更新（等待审批/新完成/运行中/空闲），并新增核心三态 `core: starting|running|stopped`：优先级「已关闭 > 正在启动 > 已启动（启动完成后从未回前台）> 任务等待审批 > 新完成任务 > 运行中 > 空闲」；后台启动显示「DSH核心正在启动」（灰点旋转），启动就绪且未回前台显示「DSH核心已经启动」（绿点静止），关闭核心显示「DSH核心已经关闭」；回前台清除已启动未读标记。`PipCard.fitText()` 按可用宽度把 228px 字号缩到最小 96px，避免长文案截断（如「DSH处于空闲状态」）。左栏「浮窗」按钮切换（`/agentstate` 的 `enabled`）。
- AA：`DshWeb.ets` 加载 `https://web.agents-anywhere.com/`，`AaScripts.ets` 仅主题，**账号/密码由用户在页面里手动输入**；设备 WebView 的登录状态持久化在 WebView 存储中，`hdc install -r` 保留。
- Terminal：设备内控制台（EXEC / 常驻 shell / 快捷命令 / 状态与日志），走 8787 SelfDebug。


### 4.10 PTC 运行时补丁（v0.2.13，`bootstrap.js`）

- 背景：DSH 0.4.1-alpha.1 的默认「智能体模式」走 `ptc` preset；`@deepseek-ai/dsh-ptc-runtime-node` 启动私有 Node worker 时默认用 `process.execPath`，在鸿蒙 app 沙箱中该值为 `/system/bin/appspawn`（不可执行，且沙箱禁止 exec）。
- 实现：`patchPtcRuntimeOhos()`（幂等，写标记 `OHOS_PTC_WORKER_PATCH`）修改 payload 内 `node_modules/@deepseek-ai/dsh-ptc-runtime-node/lib/index.js` 与 `lib/process.js`。`runCore()` 设置 `DSH_OHOS_PTC_WORKER=1`。父侧在 `ProgramWorker.start(cwd)` 中用 `new Worker(new URL('./process.js', import.meta.url), {workerData:{cwd,maxMessageBytes}, stdout:true, stderr:true, resourceLimits:{maxOldGenerationSizeMb}})` 代替 subprocess spawn，构造 `__ohosCreatePtcWorkerHandle`：以 postMessage 消息 `{__ohosPtc:1,kind:'data'|'close',data}` 桥接控制 stream 的 data/end/close，stdout/stderr/done/waitForExit/terminate 接口保持一致。worker 侧用 `parentPort` 实现 `__ohosOpenWorkerControl`，在 worker 内以 `__ohosCwd` 覆盖 `process.chdir`/`process.cwd`，再执行原 `runNodeMain(...)`。
- 验证：host Node 26.8.1 上以真实 NodePtcRuntime 执行 inspect/stateOwner/binding/release 测试通过（见 README v0.2.13 与 CHANGELOG）；v0.2.13 模拟器日志确认两条 patch applied 且 core 就绪（`/tmp/emu-node-v0213.json`）。v0.2.14（alpha.2）在模拟器与 MatePad Mini 真机上均用真实模型验证 `run_code` 与智能体模式工具可用，并完成图片搜索、文本搜索 + web_fetch、以图搜图和多查询 web_search（Mini 真机结果见 §2、§7）。`bash` 等外部子进程工具仍不可用（见 §8 第 13 条）。
- 适用限制：只解决 PTC worker 托管，不改变应用沙箱不能 `exec` 的事实；直接子进程工具仍不可用。

---

## 5. 构建 / 签名 / 发布

### 5.1 构建（unsigned）

```bash
export DEVECO=/Applications/DevEco-Studio.app/Contents
export DEVECO_SDK_HOME=$DEVECO/sdk
export PATH="$DEVECO/tools/node/bin:$DEVECO/tools/ohpm/bin:$DEVECO/tools/hvigor/bin:$DEVECO/sdk/default/openharmony/toolchains:$PATH"
cd ~/harmony-dev/matepadshell-generic
# 若刚 npm/ohpm install 过（oh_modules 被重装）：
#   python3 scripts/patch-libnode.py
hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon
# 产物：entry/build/default/outputs/default/entry-default-unsigned.hap（约 280 MB）
```

### 5.2 构建 signed（本机/任意新设备）

- `build-profile.json5` 里 `signingConfigs` 始终留空提交；用 `.sign/sign-config.json5` 临时注入构建，构建后还原：

```bash
cd ~/harmony-dev/matepadshell-generic
cp build-profile.json5 /tmp/build-profile.orig.json5
python3 - <<'PY'
import json
bp=json.load(open('build-profile.json5'))
sc=json.load(open('.sign/sign-config.json5'))
bp['app']['signingConfigs']=sc['app']['signingConfigs']
bp['app']['products'][0]['signingConfig']='default'
json.dump(bp,open('build-profile.json5','w'),ensure_ascii=False,indent=2)
PY
# 构建同上；产物：entry-default-signed.hap（约 282 MB）
cp /tmp/build-profile.orig.json5 build-profile.json5   # 还原，保持 git clean
```

- **签名 Profile 与 UDID**：`.sign/sign-config.json5`（由 DevEco 自动签名生成）里指向 `~/.ohos/config/default_matepadshell-generic_r8Iht0TwRE5GHe7bv9rP7NIhJLCt2pVB2tW3l1c4yAI=.p7b`，含 3 个 UDID：MatePad Air `0DF4ACA1…`、MatePad Mini `6977A6A9…`、模拟器 `D66E9372…`。**给新设备装 signed HAP 前必须在 DevEco 里自动签名把新 UDID 加进 profile**（否则 `hdc install` 报 `9568423 … unauthorized … UDID`）。
- 自动签名操作：连接目标设备 → DevEco Studio 打开 `~/harmony-dev/matepadshell-generic` → 文件 → 项目结构 → 签名配置 → 勾选「自动生成签名文件」（团队 邓翔天）→ 弹「注意」ACL 列表点「继续」→ 生成新 p7b 并写 `.sign/sign-config.json5`（IDE 同时可能改 `build-profile.json5`，记得最后还原/检查 git）。DevEco 可脚本化：菜单用 AppleScript/System Events，弹窗坐标用 Swift CGEvent 点击（截图 3456×2234 px = 逻辑 1728×1117，逻辑坐标 = 截图归一化坐标 × 1.357 / 2；主屏 `0,0,1728,1117`）。
- **修改 `module.json5` 权限后，先重启 DevEco 再自动签名**，保证 p7b 的 allowed-acls 含 `ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY`（V8 JIT 必需，缺了 SIGTRAP）。`module.json5` 目前已有。

### 5.3 发布新版流程

1. 改 `AppScope/app.json5` 的 `versionName` / `versionCode`（必须递增；当前 0.2.14 / 1000016）。
2. 更新 `CHANGELOG.md`、`README.md`（badge / 版本 / Release 资产表 / 更新内容 / 文档）与 `HANDOVER.md`。
3. 按 5.2 构建 signed + 5.1 构建 unsigned；**把 unsigned 重命名为 `dsh-ohos-vX.Y.Z-unsigned.hap.unsigned`**（防止旧更新器把它当 HAP 选中）。
4. 组装 `~/harmony-dev/dist/dsh-ohos-vX.Y.Z/`：两个 HAP、`dsh-payload-0.4.1-alpha.1-ohos-arm64.tar.gz`（v0.2.12 起随 payload 升级更新，当前 111,613,842 B，sha 06725ee2…；旧版本可从对应 Release 复用）、`dsh-native-libs-vX.Y.Z-arm64.tar.gz`（从 `entry/libs/arm64-v8a` 打包，v0.2.1 起内容未变，只是改名；注意 `COPYFILE_DISABLE=1 tar --format ustar -czf` 避免 `._*`）、`dsh-user-seed-vX.Y.Z.tar.gz`（从 `entry/src/main/resources/resfile/dsh-user.tar.gz` 复制）、`dsh-opencode-go-0.7.4-ohos-bundle.tgz`（如需）、`update-manifest.json`（**target 必须是本版 signed HAP 文件名**：`python3 tools/make-update-manifest.py --version X.Y.Z --target dist/…/dsh-ohos-vX.Y.Z-signed-debug.hap --base 上版-signed.hap --base-version 上版 --out dist/…/update-manifest.json --chunk-size 1048576 --min-chunk 16384 --merge-gap 65536`）、`SHA256SUMS`（`shasum -a 256 *`）。
5. 提交并 push（`git diff --check`、secret 扫描、确认 `build-profile.json5` 已还原）。
6. `gh release create vX.Y.Z --repo dengxiangtian114-cloud/dsh-ohos --title "dsh-ohos vX.Y.Z" --notes-file /tmp/release-notes-vX.Y.Z.md --latest dist/... 资产`。
   - **在 dist 目录执行不带 `--repo` 会报 not a git repository**；加 `--repo` 或 cd 仓库。
   - **上传 280 MB 的 HAP 时 `gh` 偶发 `HTTP 408: Upload body timed out due to inactivity` 并清理 draft EOF**：资产会部分上传，需 `gh release upload vX.Y.Z <missing asset>` 补齐，或删掉 draft 重建。发布后逐个核对 asset digest 与 `SHA256SUMS`；用 `gh api repos/.../releases/latest` 确认资产齐全。
7. 不把 mock/夹具 HAP 提交或发布；测试构建只用 `/tmp`。

### 5.4 更新夹具（本地验证）

`tools/update-fixture/server.mjs` 环境变量：`PORT`（默认 8800）、`HAP_PATH`、`MOCK_VERSION`、`THROTTLE_BPS`（限速）、`NOTES_FILE`（富 Markdown notes）、`MANIFEST_PATH`（增量清单路径，可选；带 Range 支持）。用法（如模拟器 `127.0.0.1:16555`，本机当前模拟器为 `127.0.0.1:5555`）：

```bash
cd ~/harmony-dev/matepadshell-generic
PORT=8800 MOCK_VERSION=0.2.10 HAP_PATH=/tmp/dsh-ohos-v0.2.10-signed-debug.hap MANIFEST_PATH=/tmp/update-manifest-0210.json THROTTLE_BPS=300000 NOTES_FILE=/tmp/update-notes-rich.md node tools/update-fixture/server.mjs &
hdc -t 127.0.0.1:5555 rport tcp:8800 tcp:8800
# 构建 mock HAP：临时改 AppScope/app.json5 版本（如 0.2.10/1000011）→ 注入签名构建 → 备份复制到 /tmp → 恢复 app.json5 & build-profile
# 清单：python3 tools/make-update-manifest.py --version 0.2.10 --target <mock.hap> --base <当前设备已装 signed.hap> --base-version 0.2.9 --out /tmp/update-manifest-0210.json
```
Mock 构建完记得把 AppScope 改回正式版本并重新构建正式 HAP，避免把 mock 版本装进设备。设备内设置 → 自定义源填 `http://127.0.0.1:8800` → 检测更新；下载中可点停止/继续/删除，观察 `files/updates/<name>.part` 与进度卡片的复用/网络字节。设备内 hdcd 不可用时（模拟器无 hdcd），该路径会在下载校验完成后提示 `设备内 hdc 不可用`，属预期；要在模拟器验证写入/安装，用 `/tmp/hdc-mock-server.py` 起 mock hdcd 并 `hd.sh rport 8710 18711`（测试后恢复 SelfDebug 端口与 Shell 默认自定义源 8800，再构建正式包）。

---

## 6. 真机 / 模拟器操作与调试

```bash
HDC=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc
$HDC list targets
$HDC -t <key> install -r <hap>
$HDC -t <key> install -d -r <hap>          # 允许降级（版本号变小时用）
$HDC -t <key> uninstall com.xiang.matepadshell
$HDC -t <key> shell 'aa start -a EntryAbility -b com.xiang.matepadshell'
$HDC -t <key> shell 'aa force-stop com.xiang.matepadshell'
$HDC -t <key> shell 'bm dump -n com.xiang.matepadshell | grep -A2 version'   # versionCode/versionName
$HDC -t <key> shell 'hdc tmode port 8710'  # 打开设备内 hdcd TCP（USB 下回环调试必需；设备会重启）
$HDC -t <key> fport tcp:17899 tcp:8787    # Mac → 设备 8787
$HDC -t <key> fport tcp:18003 tcp:3081    # Mac → 设备 DSH Web
$HDC -t <key> rport tcp:8790 tcp:8790     # 设备 → Mac 8790（宿主桥 / 更新安装）
$HDC -t <key> rport tcp:8800 tcp:8800     # 设备 → Mac 8800（更新夹具）
$HDC -t <key> rport tcp:8801 tcp:8801     # 设备 → Mac 8801（市场夹具）
```

- 回环自检：`curl http://127.0.0.1:17899/info`（应含 `hdc=ok`）、`/sh?cmd=echo%20LOOP_OK`、`/shot`、`/debug?cmd=<path>`、`/log?cmd=300`。
- 核心日志：`$HDC -t <key> shell 'hilog -r'` 清空后看 App JS 日志（`hd.sh log -f JSAPP`）；启动关键行：`bootstrap start v…`、`user files synced N`、`plugins installed N bundles added N total N`、`dsh web: …?token=`、`runCli settled`、`legacy profile config migrated fields= N`、`client title cache patch applied`。
- Web token：从 `/log` 提取 `?token=`（每次核心重启可能变化）；无头 Chrome（CDP 9222）可直接以 `http://127.0.0.1:18003/?token=<token>` 打开，或设备 WebView 正常使用。
- `hd.sh`（封装）：`hd.sh ls|info|check|sh|log|shot|install|start|stop|push|pull|fport|wireless|bm|aa|uitest`，多设备用 `HARMONY_TARGET=<key>`；模拟器截图：`/Applications/DevEco-Studio.app/Contents/tools/emulator/Emulator -instance "<name>" -screenshot -screenshotPath <dir>`（文件落盘有延迟，看新时间戳）。
- `uitest` 自动点按：`$HDC -t <key> shell uitest dumpLayout -p /data/local/tmp/ui.json` 后 `hdc file recv` 解析 bounds；`uinput -T -c x y 1` 点击的是**设备物理像素**（平板 2800×1840，预览截图 2526 宽 → 约 ×1.1085）。系统 MAY 弹出输入法同意/权限弹窗，可先 `aa force-stop com.huawei.hmos.inputmethod`；权限可 `bm grant` 预授。
- Chrome 无头（Mac 9222）操作设备 Web UI：`/tmp/cdp-newdev.mjs ev|shot|nav|type|key` 等自写小脚本思路可复用（CDP `Target.getTargets` → `Runtime.evaluate`）。
- 设备侧设置入口在 Shell 左栏「设置」（rail 底部）。

### 6.1 设备内 RPC 的常用接口（经 Web 端口 `/api/<method>` + cookie 鉴权）

Web token 从日志取得后，以 `token` 换 cookie（`dsh-auth-…`），然后 POST `/api/<method>`，body 形如 `{type:"client-request", rpcId, method, payload:{args}}`，`args` 直接是**命名参数**（不要套 `request` 层），例如：
- `session/list` args `{"_request":{}}`；`session/create` args `{"request":{"cwd": ".../files/tmp","agentPreset":"standard"}}`；`session/selectModel` args `{"request":{"sessionId","provider","model","reasoningEffort"}}`；
- `settings/describe` args `{}`；`settings/mutate` args `{ns, ops:[{op:"set"|"unset", path:[...]}], expectedRevision}`（数组索引用字符串 `"0"`）；`settings/replace` args `{ns, section, expectedRevision}`（非 volatile 字段如 `autoSwitch` 会报错，去掉后可写）；
- `credentials/describe` args `{refs:[...]}`；`credentials/set` args `{ref, value}`；`credentials/unset` args `{ref}`；
- `models/catalog` args `{}`；
- `pluginManager/listPlugins` args `{}`；`pluginManager/installBundle` args `{spec, options:{enabled:true}}`（能装 npm / URL / 本地 tarball；离线包用 `http://127.0.0.1:8820/<tgz>` + `hdc rport` 临时服务）。
- `session/disposed` 是 host 内部生命周期事件，无直接 RPC；会话失效后 UI 用标题缓存回退。

---

## 7. 关键验证记录（2026-12 交接前）

- **v0.2.14 验证（2027-01-01，DSH 0.4.1-alpha.2）**：① **覆盖安装**：模拟器 `127.0.0.1:5555` 覆盖安装 signed v0.2.14（284,592,771 B，sha256 `d71c5f71…`，versionCode 1000016）；`node.log` 记录 `extracting payload ... mark= v2-111613842 prev= v2-111180768`（alpha.2，解包 43,635 文件，19,058 ms）、`ptc runtime parent patch applied`、`ptc runtime worker patch applied`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`；无 `skipping profile bundle`。② **真实模型搜索回归**（DeepSeek-V4.1-Flash High，智能体模式）：图片搜索（type image，查询 red panda）返回 3 张图片缩略图与 URL（`shot-20270101-190643.jpeg`）；文本 `web_search`（查询 DeepSeek V4.1 release notes）+ `web_fetch` 读取官方页面并返回标题（`shot-20270101-190757.jpeg`）；以图搜图（`image.source`）用直达静态图 URL 成功返回 2 个图片 URL（`shot-20270101-190937.jpeg`），跨源 301 的 WordPress 图床 URL 失败并触发 DSH/DeepSeek API 报错；多查询 `queries` 一次返回两条官方来源（`shot-20270101-191035.jpeg`）。③ **最终包复测**：重装正式 signed v0.2.14 后做图片搜索（snowy owl），界面显示缩略图组并回复 “Final build image search works.”（`shot-20270101-191614.jpeg`）；搜索期间日志仅有 GL shader / Skia 警告。④ **MatePad Mini 真机复测（OpenHarmony 7.0.0.130 / API 26，20:20）**：电脑 `hdc install -r` 覆盖安装正式 signed v0.2.14（1000016）成功；`bm dump` 为 1000016 / 0.2.14。保留旧会话「屏幕贴膜后不平的填胶方法」、凭据和 14 个 bundle；`node.log` 记录 `user credentials preserved`、`user package merged bundles= 14 deps= 7`、`user cordis.patch.yml preserved`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 14`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`（`ptc runtime` 补丁在更早一次启动已 apply，payload 最新时跳过解包，当前运行仍由 `run_code` 代理搜索工具）。新建会话「Test image search with red panda」（智能体模式、DeepSeek-V4.1-Flash-1214 Max）中：图片搜索（`type: image`，`red panda`）返回 3 张图片链接（`shot-20270101-202346.jpeg`）；文本 `web_search` + `web_fetch` 读取 `https://api-docs.deepseek.com/` 返回 HTTP 200，标题 “Your First API Call | DeepSeek API Docs”（`shot-20270101-202505.jpeg`）；以图搜图（`image.source` 传 `toiimg.com` 直达图片 URL）成功，首个匹配为该图所属报道页（`shot-20270101-202751.jpeg`）；一次 `web_search` 传两条 `queries` 返回合并去重后的 10 条结果（`shot-20270101-202936.jpeg`）。⑤ `web_search` schema 为 `queries` / `type`，无 `maxResults`；`image` 需可直接访问的图片 URL 或对话内图片。
- **v0.2.13 验证（2026-12-31，DSH 0.4.1-alpha.1，PTC 补丁）**：① **根因与修复**：MatePad Mini v0.2.12 默认「智能体模式」工具报 `worker-exit: subprocess-local: command "/system/bin/appspawn" is not an executable file`；`process.execPath` 在 libnode 中为 `/system/bin/appspawn`，应用沙箱不可执行，PTC worker 无法启动。`bootstrap.js` 新增 `patchPtcRuntimeOhos()` 改走 `node:worker_threads`。② **host 验证**：Node 26（`/tmp/node26131/dist/bin/node`）真实 NodePtcRuntime + `DSH_OHOS_PTC_WORKER=1`：`inspect("hello-from-ohos-ptc", 2 + 3)` → `hello-from-ohos-ptc 5`；`stateOwner` 两次执行保留 `globalThis.keep` → `retained 42`；binding 路径可调用，`release` 正常。③ **模拟器（127.0.0.1:5555，API 26）**：覆盖安装 signed v0.2.13（284,158,553 B，sha256 `2494c461…`，versionCode 1000015）成功；`node.log` 记录 `ptc runtime parent patch applied`、`ptc runtime worker patch applied`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`；`bm dump` applicationInfo versionCode 1000015/versionName 0.2.13；设置页 `shot-20261231-142839.jpeg` 显示 `dsh-ohos v0.2.13` / 当前版本 `v0.2.13`。模拟器为干净数据且无 API Key，停在「开始使用」，未做模型调用。④ **MatePad Mini**：13:32 安装 v0.2.13 测试构建后日志确认两条 patch applied，13:35 通过界面发消息测试时设备断开，工具执行结果未收回；待设备复连后用正式 v0.2.13 重测 run_code 再关闭待办。
- **模拟器 v0.2.12（2026-12-29，DSH 0.4.1-alpha.1）**：`Emulator -start "MatePad Pro 13" -bootMode coldboot` 冷启后模拟器在线（127.0.0.1:5555）。① **覆盖升级**：从 v0.2.11/1000013 覆盖安装 signed v0.2.12（284,154,395 B，versionCode 1000014），启动日志 `extracting payload ... mark= v2-111180768 prev= v2-110755968`、`extracted files 43501 in 6363 ms`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`；flock/cua/plugin-manager/title cache/title fallback/resource protocol/link/attachment 8 个运行时补丁全部 `applied`；Web UI 正常打开，插件页正常（`shot-20261229-222337.jpeg`），设置页显示 `dsh-ohos v0.2.12` / 当前版本 `v0.2.12`（`shot-20261229-222341.jpeg`）。② **全新数据**：`bm clean -n com.xiang.matepadshell -d` 后启动，`extracting payload ... prev= `、`extracted files 43501 in 6722 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无插件 skip（`shot-20261229-222419.jpeg`）。③ `bm dump` 确认 applicationInfo `versionCode 1000014` / `versionName 0.2.12`；payload 内 `@deepseek-ai/dsh/package.json` 为 `0.4.1-alpha.1`；`/info` 返回 hdc=down 属模拟器无 hdcd 预期。
- **模拟器 v0.2.11（2026-12-29，DSH 0.4.0-rc.2）**：`Emulator -start "MatePad Pro 13" -bootMode coldboot` 冷启后模拟器在线（127.0.0.1:5555）。① **覆盖升级**：从已装 v0.2.10（含用户插件 dsh-research-preset 1.5.0、dsh-opencode-go 0.7.12、dsh-purge-community 1.9.2）安装 signed v0.2.11（versionCode 1000013），启动日志 `extracting payload ... mark= v2-110755968 prev= v2-110753200`、`extracted files 43291 in 7724 ms`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 9`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`；用户 `.dsh/profiles/web/compatibility.json` 已同步含 `0.4.0-rc.2`，Web UI 正常；插件页显示三个用户插件（`shot-20261229-205530.jpeg`），设置页显示 `dsh-ohos v0.2.11` / 当前版本 `v0.2.11`（`shot-20261229-205757.jpeg`）；Purge 页确认 DSH `0.4.0-rc.2`（1.9.2 标「未验证版本」，提示可更新至 1.9.7，但已加载可用；`shot-20261229-205551.jpeg`）。`bm dump` 确认 versionCode `1000013` / versionName `0.2.11`。② **全新数据**：`bm clean -n com.xiang.matepadshell -d` 后启动，`extracting payload ... prev= `、`extracted files 43291 in 6536 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无插件 skip；文件/截屏/麦克风/位置/运动权限与预览版说明流程通过，主界面正常（`shot-20261229-210100.jpeg`）。③ `/info` 返回 hdc=down 属模拟器无 hdcd 预期；signed 包覆盖安装成功。
- **模拟器 v0.2.10（2026-12-27，DSH 0.4.0-rc.1 + 白屏进度 + PiP）**：`Emulator -start "MatePad Pro 13"` 冷启后模拟器在线（127.0.0.1:5555）。① **旧数据覆盖升级**：从 mock v0.2.10/1000011（数据内为 DSH 0.4.0-alpha.1、dshmarket 1.88.11 等 14 bundle）覆盖安装 signed v0.2.10，AppScope 1000012；启动自动同步新种子并解包 payload 43,283 文件（`7,056 ms`），日志 `core worker thread 1 up v26.13.0`、`runCli settled`，Web UI 正常（预览版说明→开始使用；插件页「我的/发现」可开，截图 `shot-20261227-020646.jpeg`）。② **全新数据**：`bm clean -n com.xiang.matepadshell -d` 重装授权后首次启动解包 43,283 文件 `7,423 ms`（`bootstrap progress` 日志从 读取并校验本地数据→解包 43,283 个文件→初始化→启动核心→加载模块→就绪），随后约 1.6 秒内 WebView 加载会话；`payload` 日志显示 2,000/4,000…/末尾递增计数。③ **白屏进度**：截到启动阶段页面 `shot-20261227-020136.jpeg`（标题「DSH 核心正在启动」、步骤「启动 DSH 核心进程」、详情「创建 Node Worker」）与 `shot-20261227-020137.jpeg`（步骤「初始化 DSH 插件与服务」、详情「等待 DSH 插件树与服务就绪」）；进入 Agents（pane=1）时 `shot-20261227-020409.jpeg` 仅看到 AA 的 Loading，无核心白屏遮罩。④ **PiP**：后台启动时 hilog `pipCard` 先绘「DSH核心正在启动」灰点 spin=true，约 2 秒后切「DSH核心已经启动」绿点 spin=false；截图 `shot-20261227-015700.jpeg` 与 `015704.jpeg` 文案完整无截断；回前台后退出再后台显示「DSH处于空闲状态」完整（`015738.jpeg`）。⑤ **核心关闭**：点侧栏核心开关后前台显示白底「核心已关闭」（`015807.jpeg`），退后台 PiP 显示「DSH核心已经关闭」（`015810.jpeg`），hilog 同步出现该文案；重开核心恢复进度与启动。⑥ 最终 signed 包（含 AppScope 1000012）`verify-app success`，覆盖安装并启动成功，设置页 `shot-20261227-021010.jpeg` 显示 v0.2.10 / 当前 v0.2.10；`/info` 返回 hdc=down 属模拟器无 hdcd 的预期。
- **MatePad Mini v0.2.9（2026-12-24，真机回归）**：Mini 原装 v0.2.6/1000007 → 用电脑 `hdc install -r` 覆盖 v0.2.8/1000009（数据保留，旧会话「手机照片识别答题」、14 个 bundle、凭据仍在；启动日志 `legacy profile config migrated fields= 12`、`plugins installed 3 bundles added 0 total 14`、`runCli settled`、cua provider loaded；跳过不兼容 dshmarket 1.88.8 / dsh-research-preset 1.4.0 / dsh-opencode-go 0.7.4）。设备内 8787 hdc=ok；mock v0.2.9 应用内更新时 UI 写入仅约 85 KB/s（写入 3.3 MB 后 force-stop），日志显示 native `pushFile 283277437B ch=1 huge=true chunk=262144` 约 2.3 秒结束后 `远端 SHA-256 不符（0dbf462e…）` 并回退 base64；拉回 `/data/local/tmp/dsh-ohos-update.hap` 对比发现 1081 个 256 KiB 块全等于第 0 块。根因 `HdcClient.pushFile` 的 `fs.readSync(fd, buf, { offset: 0, length: n })`；改为 `fs.readSync(fd, buf)` 后探针 `/hdcpush` native 约 2.2 秒完成，远端 SHA-256 与本地一致（`9b19f64a…`）。随后用修复版 v0.2.9 在 Mini 上连接 Mac fixture（`PORT=8800 MOCK_VERSION=0.2.10`，mock HAP 283,277,498 B sha `53629df9…`/versionCode 1000011）：开始更新约 2 秒显示 42.3 MB / 270.2 MB（15%，**123.0 MB/s**），约 6 秒后 `bm dump` 为 1000011/0.2.10，应用退出后重启 mock 包，旧会话和数据正常；全程未回退 base64。测完 `hdc install -d -r` 装回正式 v0.2.9/1000010 成功，启动后旧会话仍正常。证据截图：`shot-20261224-125601.jpeg`、`125616`、`125643`（v0.2.8 设置）、`125807`、`125849`、`125908`（慢速写入）、`131809`、`131952`（发现 v0.2.10）、`132021`（123 MB/s 写入）、`132125`（mock v0.2.10 会话）、`132721`（装回 v0.2.9 后会话）。
- **模拟器**：v0.2.1（标题缓存、Markdown 阅读器：首次富文本测试发现表格分隔行误跳过、引用 `height('100%')` 大空白，均已修）；v0.2.2 更新进度卡片（总下载量/已下载/速度/步骤，限速夹具实测 10.7–11 MB/s）；0.2.3 mock→0.2.4 mock 第二次更新后模拟器内核 panic（模拟器自身问题，已放弃）。
- **模拟器 v0.2.8（2026-12-24）**：`Emulator -start "MatePad Pro 13" -bootMode coldboot` 重启后 hdc 文件传输恢复（quickboot 快照会保留失效的 hdcd 任务）；mock hdcd（`/tmp/hdc-mock-server.py --port 18711 --out /tmp/hdc-mock-uploaded.hap`）+ 8,192 B signed 假目标 `v0.2.9`（sha `7a3b04c7…`，fixture `PORT=8800 MOCK_VERSION=0.2.9`）实测三条链路：原生成功（mock 日志 file check 8192→native upload complete 8192/8192→exec `sha256sum` 一致→exec `bm install -r -p`→UI「更新已安装完成」）；`--corrupt-native 64`（截断到 8128 B，sha 不符→自动 fallback，1 条 10,924 字符 base64 写回后 sha 一致→`bm install`→成功）；`--reject-file`（FILE_CHECK 被拒→直接 fallback→sha 一致→`bm install`→成功）。证据截图 `shot-20261224-121832.jpeg` / `121915` / `121953`；最终 signed v0.2.8（283,277,401 B sha `abdb3be7…`，versionCode 1000009）覆盖安装成功并启动，设置页显示 `dsh-ohos v0.2.8` / 当前版本 `v0.2.8`（`shot-20261224-122132.jpeg`）。真机原报错（v0.2.6 应用内更新 v0.2.7，`code:9568320 error: no signature file`）已用 `hap-sign-tool` 排除本地资产签名问题，修复点定为远端写入可能截断/未核验；真机复测见本节顶部 v0.2.9 条目。
- **模拟器 v0.2.7（2026-12-24）**：用旧 0.3.0 标准预设生成坏数据（`model-workflow-ptc`、`tool-workflow`、`workflowEngine: true`、旧 toolOrder），在 v0.2.6 稳定复现 `agent-preset/invalid` 与占位反复闪动；覆盖安装 v0.2.7（signed 283,268,910 B sha `5010d9ad…`，versionCode 1000008）后启动日志移除 workflowEngine / 两行 workflow / 空 isolate，迁移字段=4，设备 `cordis.patch.yml` 无 workflow 残留，新建会话成功且占位稳定（5 秒截图差异 <0.1/255 仅光标），无 `never started`/`agent-preset` 错误；重新启动迁移幂等。证据截图 `shot-20261224-104119.jpeg`（错误）与 `shot-20261224-104353.jpeg`（修复后）。
- **模拟器 v0.2.6（2026-12-24）**：覆盖安装 signed HAP（`versionCode 1000007`）成功；设置页 X 图标在下载/更新期间可关闭、左下角三按钮蓝色选中态、核心图标居中、浮窗小点移除均正常；增量更新用 mock v0.2.7 + 限速夹具实测：500 块复用 267.7 MiB、网络 2.4 MiB、48 个 Range，停止/继续/删除完整流转，`.part` 断点续传后整包 SHA-256 一致；原生 `pushFile` 与 `base64` 回退经 mock hdcd 协议级验证（2048 B 假目标上传 SHA-256 一致、`bm install` 应答正常）。模拟器无 hdcd，真机原生文件协议待回归。
- **模拟器 v0.2.5（2026-12-24）**：覆盖安装 signed HAP（`versionCode 1000006`）成功；DSH 0.4.0-alpha.1 冷启动解包 42,889 文件、`sharp` 探测 `{"vips":"8.18.7","sharp":"0.35.5"}`、插件 `3 bundles added 0 total 6`、`runCli settled`；设置「启动默认」两项关闭 → 重启后侧栏「浮窗 关 / 核心 关」、页面「核心已关闭」且 `node.log` 无新核心启动；会话内手动开核心/浮窗正常；再次重启恢复默认关闭；设置改回开启 → 重启后「浮窗 开 / 核心 开」且核心自动启动加载 DSH UI；扁平设置图标正常。
- **MatePad Mini**：v0.2.0 → 应用内更新到 v0.2.2（宿主桥，5.5 分钟）→ 修复标题（旧 UUID 会话显示「回答照片上的问题」）；v0.2.3 升级 DSH 0.3.0 迁移（`tool-office never started` → 修预设、llm-deepseek schema、默认模型）后新建会话成功，旧会话 21/23 迁移 provider 成功（2 个 research 会话等 research preset 升级后恢复）；v0.2.4 装 `dsh-opencode-go@0.7.4` 离线包、改官方模型名、删提供者，均真机验证。
- **MatePad Air（新设备）**：v0.2.4 通用版全新安装（自签 profile）→ 写 `DEEPSEEK_API_KEY` → 回环 `/sh`、`/shot`、`/debug`、`/log`、`/agentstate` 全过 → Terminal 面板执行 `id`（uid=2000）、`echo` 正常 → DSH Web 选 tmp 工作区发送「请只回复 OK」→ `OK`、自动标题 Greeting → CUA `getCapabilities/getState/click（点开设置）/typeText` 通过（走 8790 宿主桥）→ 插件市场 UI 安装/启用夹具探针、模型经 `plugin_manager install_bundle` 装探针成功 → PiP 开关、核心启停 → 设置里 GitHub 直连/境内镜像均判定 v0.2.4 最新，自定义源指向夹具发现 v0.2.5 → 真实更新（限速 16MB/s）显示进度、安装完成、重启为 mock 0.2.5、数据保留 → 测完 `hdc install -d -r` 降回 v0.2.4（1000005），会话/凭据仍在。**注意：设备当前装着的是真实 v0.2.4，不是 mock。**
- **无线调试**：MatePad Air 的 Wi-Fi 地址 `10.180.7.181` 从 Mac 不可达（AP 隔离），未建立 tconn；用 `hdc tmode port 8710` 让设备内回环满意。

---

## 8. 已知限制与坑

1. **应用内更新的设备内写入（v0.2.8 加固 + v0.2.9 根因修复）**：`HdcClient.pushFile()` 走 WAKEUP→CHECK→BEGIN→DATA→FINISH（串行发帧，huge 块 ≤256 KiB / stable 48 KiB），v0.2.9 将本地读取改为顺序 `fs.readSync(fd, buf)`（原 `{offset:0}` 在真机每块重读文件头，283 MB 全为首块副本，远端 SHA-256 不符）；失败自动回退 base64（12 KiB/块 + `__DSH_OK__/__DSH_FAIL__` 哨兵）；`UpdateManager.installLocalFile` 写入后用设备 `sha256sum` 核对远端 SHA-256 一致才 `bm install`。MatePad Mini 真机已验证（原生 283 MB 约 2.2s、应用内更新 mock v0.2.10 以 123 MB/s 写入约 6s 安装完成，数据保留）；模拟器无 hdcd，三条 mock hdcd 链路仍见 §7。v0.2.6/v0.2.7 旧客户端无远端校验，遇 `error: no signature file`（9568320）需用电脑 hdc/宿主桥安装一次最新版后再用应用内更新；v0.2.8/v0.2.9 能核对远端 SHA-256，但会因旧版上传损坏回退到约 85 KB/s 的 base64（50 多分钟），也建议电脑安装一次。宿主桥（8790）流程仍优先。
2. **发布 HAP 只签名了作者登记的设备**：新设备要装 signed 需先 DevEco 自动签名登记 UDID（见 §5.2）；通用分发给他人时应给对方构建自签的指引，或让其用 unsigned（自行签名）。
3. **旧 DSH 0.2.x/0.3.0 配置升级**：`migrateLegacyProfileConfig` 处理已知的 `imageMaxBytes`/默认模型/tool-office/tool-executor-ptc 及 v0.2.7 的 workflow/Ralph 插件行、`workflowEngine`、`toolOrder` 清理（按旧预设中保存的整份列表）；若用户 `cordis.patch.yml` 还有其他版本不认的字段仍会报错，需要看启动日志的 `Error name`/`Stacktrace` 再扩展迁移。设备上遇到“新建会话失败 … never started + 输入框在默认占位/会话不可用间闪动”先查 `cordis.patch.yml` 是否残留旧插件行。
4. **插件兼容**（截至 2026-12-29）：种子 `compatibility.json` 现允许 `@agents-anywhere/dsh-bridge-next@2.1.0` 运行在 `0.3.0-rc.4` / `0.4.0-alpha.1` / `0.4.0-rc.1` / `0.4.0-rc.2` / `0.4.1-alpha.1` / `0.4.1-alpha.2`（其 npm peer 仍要求 `<0.3.0-0`，跟进上游新版）。模拟器 v0.2.11+rc.2 下用户插件 `dsh-research-preset 1.5.0`、`dsh-opencode-go 0.7.12`、`dsh-purge-community 1.9.2` 均可加载；Purge 1.9.2 将 rc.2 标为「未验证版本」并提示可更新 1.9.7。v0.2.12 本轮模拟器为干净数据（仅 3 个随包插件）；v0.2.14 模拟器同样仅 3 个随包插件，尚未验证上述用户插件在 0.4.1-alpha.2 下的兼容性。此前的 1.4.0/0.7.4/1.8.22 适配与 PR 见对应上游（research PR #1、purge PR #638、opencode PR #226）。
5. **dsh-opencode-go 最新版（npm 0.7.12）的 engines 要求 Node `^24.22.3 || >=26.13.1`，而 libnode 是 v26.13.0**：DSH 只检查插件 `engines.dsh`（不校验 node engines），0.7.12 已在 DSH 0.4.0-rc.1/rc.2 的实际运行中加载并完成模型聊天；0.7.4（旧）只声明到 DSH `<0.4.0-0`，应改用 0.7.12 自包含 bundle。OpenHarmony 离线包必须自带 `node_modules`（0.7.12 打包后 71 个生产包、约 16 MB、无原生 `.node`），生成脚本见上游 `Dsh-opencode-go` PR #226 的 `scripts/build-ohos-bundle.mjs`。
6. **`dsh-opencode-go` 插件只有配置了账号/凭据才 ready**；空账号时 `models/catalog` 不出现其分组（设置 → OpenCode Go → 添加账号：名称 + API Key，或 `credentials/set` + `settings/mutate` 复制账号）。模型名显示名在 `llm-deepseek.models[0].name`（用户要求 `DeepSeek-V4.1-Flash-1214`）。
7. **DSH Web 与 release notes**：`UpdateManager.check` 截断 20,000 字符；`MarkdownReader` 是自研轻量解析（等宽表格、无嵌套列表渲染），遇到 Release notes 用新语法别指望全渲染；`notesReaderOverlay` Scroll 已加 `.align(Alignment.TopStart)`（v0.2.1 修）。
8. **模拟器生命周期（2026-12-24 补充）**：Emulator 默认 quickboot（snapshot）重启后会恢复旧 hdcd 进程/监听，表现为 host `hdc file recv` 返回 0 但不落盘、`hd.sh install -r` 5 分钟不返回、`rport` 占用 `[Fail]TCP Port listen failed`；此时 `Emulator -stop` + `hdc kill/start` + `Emulator -start "MatePad Pro 13" -bootMode coldboot` 重建全部转发/操作（并清理测试 `/data/local/tmp/*.hap`）。多次更新后 kernel panic（Emulate Freeze），不是 App 代码问题；模拟器默认 target `127.0.0.1:16555`，宿主桥默认 `CUA_HDC_TARGET=127.0.0.1:16555`。本轮验证用的模拟器实际 target 是 `127.0.0.1:5555`（每次用 `hd.sh ls` 确认为准）；rport 列表可能留下本机测试的 `tcp:8710 tcp:18711` 反向映射，不影响使用。
9. **模拟器无 hdcd / `hdc tmode port 8710` 不支持模拟器**（例：`[Fail][E001300] Not support tmode for Emulator`），设备内 8787 自调试在模拟器上不可用，需走宿主桥 / 8787 或 hd.sh；真机执行 `hdc -t <key> tmode port 8710` 后 `/info` 才是 `hdc=ok`。`/data/storage/el1/bundle/entry.hap` 对应用自身可读（增量更新的比对基准）；`/data/app/el2/100/base/com.xiang.matepadshell/haps/entry/files/updates` 可从主机用 `hdc shell rm` 清理测试遗留。
10. **`user seed` 的 `cordis.patch.yml` 只含 `ui-chat transcriptView: verbose`**，别把设备上的用户配置反向提交进种子；种子必须保持空凭据。
11. **dispatch/工具注意**：`node` 不在 PATH，必须用 DevEco 目录里的完整路径或导出 PATH；`hvigorw` 构建要 `DEVECO_SDK_HOME`。`hdc fport rm` 的 taskstr 带 `connectKey|方向|` 前缀，直接填 `"tcp:a tcp:b"` 删不掉（会报 `Remove forward ruler failed`）；不影响转发功能。
12. **DSH 0.4.1-alpha.1 / alpha.2 的 Node engines 声明为 `^24.22.3 || >=26.13.1`，而平板 libnode 为 26.13.0**：v0.2.10（rc.1）、v0.2.11（rc.2）、v0.2.12、v0.2.13（alpha.1）与 v0.2.14（alpha.2）模拟器验证启动/插件树/搜索工具调用正常；如后续 DSH 版本强制 gate 或出现 Node API 缺失，需同步升级 libnode 并重做 sharp/libnode 补丁。

13. **PTC `worker_threads` 补丁的边界（v0.2.13）**：该补丁只替换 PTC 运行时 worker 的启动与 stdio 通道，不改变沙箱禁止 `exec` 的事实；`bash` 等子进程工具仍不可用。PTC worker 中的 cwd 是进程内的本地状态（`process.cwd()` 被覆盖），不会真正操作系统 cwd；需要真实文件操作的工具要用绝对路径。补丁通过 `DSH_OHOS_PTC_WORKER=1` 生效，若上游修改 `dsh-ptc-runtime-node/lib/{index,process}.js` 的内部结构，`patchPtcRuntimeOhos()` 可能不再匹配，需更新锚点并用 host NodePtcRuntime 单测回归。

---

14. **搜索 API 与图片 URL 限制（v0.2.14 实测）**：`web_search` 的参数为 `queries: string[]`、`type: "web"|"image"`、可选 `image.source`；没有 `maxResults` 参数，结果上限由 profile 的 `searchMaxResults` 控制。`image_to_image` 的 `image.source`（或 `image.url`）必须是可匿名访问且不跨源重定向的图片 URL（或对话内图片）；DSH `web_fetch` 不跟随跨源重定向，DeepSeek API 会报 `HTTP 400: unable to fetch image from 'image.url'`。文本和图片搜索均依赖可用的 DeepSeek Search API 凭据，不依赖子进程。

## 9. 与定制版（`../matepadshell`）差异对照

| 维度 | 通用版（本工程） | 定制版（../matepadshell） |
|---|---|---|
| Git / 发布 | GitHub `dengxiangtian114-cloud/dsh-ohos`，Release v0.2.14 | 本地无 git、无 Release |
| 应用版本 | 0.2.14 / 1000016 | 1.0.0 / 1000000 |
| 内置 DSH | 0.4.1-alpha.2 | 0.2.2-rc.5 |
| 种子 | 4.6 MB 最小化（空凭据、3 随包插件、tablet-self、~40 profile-deps、compatibility.json） | 23.7 MB 全量（真实 key、10 旧插件、个人 skills/presets、cordis.patch.yml 初版） |
| 种子同步 | v2 合并（保留旧凭据/cordis.patch，合并 package.json）+ 0.3.0 迁移 | 覆盖式（tar 大小标记，无保留逻辑） |
| 随包插件 | dsh-pip-status / AA bridge / dsh-cua-harmonyos | 10 个 0.2.2 时代插件（含 dsh-opencode-go 0.5.4 等） |
| 插件安装器 | execa-ohos shim（支持 tarball 自带 node_modules） | 无 |
| CUA | 有（CuaBridge + harmonyos + 宿主桥） | 无 |
| 设置/更新/Markdown 阅读器 | 有 | 无 |
| 标题缓存回退 | 有 | 无 |
| AA | 手动登录（无凭据） | 固定账号自动登录（源码明文） |
| 签名 | build-profile 不含签名（构建时临时注入 .sign/sign-config.json5） | build-profile 内嵌个人签名 |
| 包名 | 相同 `com.xiang.matepadshell` | 同左 |

---

## 10. 待办 / 接手建议

1. **数据与发布**：v0.2.14 已发布（DSH `0.4.1-alpha.2`；真实模型搜索/搜图已在模拟器与 MatePad Mini 真机验证；payload `06725ee2…`；manifest 58,406 B / 427 块 / 网络 113.27 MiB）；v0.2.13（PTC `worker_threads` 修复，DSH 0.4.1-alpha.1）和更早版本记录见 CHANGELOG。下个 patch release 按 §5.3 走。
2. **真机复测 v0.2.14（已完成，2027-01-01 20:20）**：MatePad Mini 已完成覆盖安装与真实模型搜索回归（图片搜索、文本 `web_search`/`web_fetch`、以图搜图、多查询 `web_search` 均通过，旧会话/凭据/用户插件保留），结果见 §2、§7；无需重复安装。若需再验证全新空凭据首次启动，可另用 `bm clean` 并重新填 Key；若后续系统 hdcd 行为变化，按 §7 的 `/hdcpush` 探针与 mock hdcd 方法复测。
3. **CUA 依赖宿主桥**：真机侧若不开宿主桥回退 8787 `/sh`（需设备内 hdcd TCP 在线）仍可用；后续可考虑把 8790 桥能力内置到 app 的 8787 服务里（减少一步 rport）。
4. **无线调试**：文档已写 `tconn`，但本机 AP 隔离未验；给用户的教程需说明设备与电脑同网段且允许 mDNS/端口。
5. **插件兼容矩阵**持续跟踪（见 §8.4）；尤其 `@agents-anywhere/dsh-bridge-next` 的 peer 范围、DSH 0.3.0 后续 rc 的字段迁移。
6. **签名与发布**：发布 HAP 只含作者登记设备；若面向公众，README 已说明构建方式，可考虑在 Release 里只放 unsigned 和说明。
7. **凭据与安全**：交接给他人前，清理本机 `.sign/`、DevEco profile 口令、`/tmp` 临时文件；Mini 上已写入的两个 opencode-go 账号在设置里可自行删。
8. **模拟器/夹具进程**：交接时已停；`tools/update-fixture`、`tools/market-fixture` 只在本地使用，脚本与探针不发布。

---

## 11. 交接核对清单

- [ ] 用本机 `hdc list targets` 确认设备在线；`hdc -t <key> shell 'bm dump -n com.xiang.matepadshell'` 核对版本
- [ ] 读 README 的「首次运行与配置」「已知限制」和 `docs/SELF-DEBUG.md §11`
- [ ] `git status` 干净、`build-profile.json5` 的 `signingConfigs` 为 `[]`
- [ ] 本地跑通一次 unsigned + signed 构建（5.1 / 5.2），并还原 build-profile
- [ ] 确认 `.sign/sign-config.json5` 的 profile 含目标设备 UDID（否则自动签名）
- [ ] 在设备上 `hdc tmode port 8710` 验证 `/info` `hdc=ok`；启动宿主桥（`CUA_HDC_TARGET=<key> node tools/cua-host-bridge.mjs`）并 `rport 8790`
- [ ] 打开设置 → 检测更新（GitHub 直连）确认最新版本判断；自定义源 + update-fixture 让进度卡片显示（可选用 mock HAP）
- [ ] 检查设备 `.dsh/.credentials.yaml` 权限 600；不要把凭据抄进仓库/Issue
- [ ] 需要发版时按 5.3，发布后核对 8 个资产 + SHA256SUMS + latest
- [ ] 复核 README/CHANGELOG 与本 HANDOVER 的版本号一致

---

## 12. 关键文档索引

- [README.md](README.md)：总说明、Release 资产表、构建、兼容性要点、限制、致谢
- [CHANGELOG.md](CHANGELOG.md)：v0.2.0–v0.2.14 记录
- [docs/SELF-DEBUG.md](docs/SELF-DEBUG.md)：8787 回环、各种端点、DSH 0.3.0/0.4.0 升级检查表与迁移排障
- [docs/PLUGINS.md](docs/PLUGINS.md)：种子与 profile 结构、execa-ohos shim 细节、dsh-cua-harmonyos、插件市场夹具、已验证矩阵
- [docs/PERMISSIONS.md](docs/PERMISSIONS.md)：权限判断与 ACL 墙
- [tools/update-fixture/README.md](tools/update-fixture/README.md)、[tools/market-fixture/README.md](tools/market-fixture/README.md)
- 定制版：[../matepadshell/README.md](../matepadshell/README.md)、[../matepadshell/HANDOVER.md](../matepadshell/HANDOVER.md)
- 技能：`~/.dsh/skills/harmony-dev-mode/SKILL.md`、`matepad-console`、`tablet-self`
