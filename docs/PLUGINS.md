# 随包插件、用户态种子与插件安装

`entry/src/main/resources/resfile/dsh-user.tar.gz` 是通用版的干净用户态种子，解压到设备
`files/.dsh/`（`DSH_HOME`）。它只保留让应用开箱可用的最小内容，不含 API key、账号或会话凭据。

| 内容 | 说明 |
|---|---|
| `profiles/web/cordis.patch.yml` | 仅保留 `ui-chat.transcriptView: verbose`。DSH 0.3.0 已默认提供 DeepSeek 官方 provider / 模型目录与 `agent-default-model: deepseek-official / deepseek-flash`；`dsh-tool-fs` 默认 `applyPatch = edit = true` |
| `profiles/web/package.json` | 声明 profile bundles：`@deepseek-ai/dsh-base`、`@deepseek-ai/dsh-web-app`、`dsh-pip-status`、`@agents-anywhere/dsh-bridge-next`、`dsh-cua-harmonyos`、`@deepseek-ai/dsh-experimental-plugin-market-bundle` |
| `profiles/web/compatibility.json` | 允许 `@agents-anywhere/dsh-bridge-next@2.1.0` 运行在 `0.3.0-rc.4`（上游 peer 范围截止 0.2.x，实际验证可用） |
| `.credentials.yaml` | 空凭据库（`version: 1`、`records: {}`、`refs: {}`），不含任何 API key 或会话密钥；首次使用请在 DSH 界面填入自己的 DeepSeek API Key |
| `plugins/dsh-pip-status` | 后台浮窗状态插件（PiP 状态机，轮询 `agents`/`typertGateway`，推送到 `127.0.0.1:8787/agentstate`） |
| `plugins/@agents-anywhere/dsh-bridge-next` | Agents Anywhere 桥接插件 2.1.0；不内置账号密码，登录在应用内 Agents 页面手动完成 |
| `plugins/dsh-cua-harmonyos` | HarmonyOS 原生 computer-use provider（见下文） |
| `profile-deps/` | 第三方依赖闭包（约 40 个包，含 `meshcall`、`qrcode` 及其依赖；客户端 bundle 自带 React 相关代码） |
| `skills/tablet-self/SKILL.md` | 设备内自调试技能说明（`127.0.0.1:8787`：`/sh` `/shot` `/debug` `/info` `/agentstate` 等） |

不随通用版携带的内容：个人 `AGENTS.md` / `prompt-inject.md`、`router`、`redteam`、`netlink`、
`bin`、个人 `skills` / `.agent-presets`、模型插件（例如用户自行安装的 `dsh-opencode-go`），以及以旧版本同步过的其他个人插件。

## 启动时的安装逻辑

`entry/src/main/resources/resfile/node/bootstrap.js` 的 `ensurePlugins()`：

1. 把种子 `profile-deps/*` 复制到 `profiles/web/node_modules`（已存在的包跳过）；
2. 按 `PLUGIN_PKGS = ['dsh-pip-status', '@agents-anywhere/dsh-bridge-next', 'dsh-cua-harmonyos']`
   复制插件；这三个随包插件每次启动都覆盖 profile 中的旧副本，保证升级后插件代码同步；
3. 修改 `profiles/web/package.json` 的 `dsh.profile.bundles`，补齐这些插件；`REMOVED_PLUGINS = []`，不再自动移除模型插件。

旧版安装升级时，种子按 tar 大小变化重新解包，但不会删除设备上已有的个人文件或自行安装的插件；
新装设备得到的就是上表的干净种子。

## 原生 computeruse：`dsh-cua-harmonyos`

0.3.0 的 `@deepseek-ai/dsh-web-app/cua.patch.yml` 在非 macOS/Windows 上禁用 `ui-cua`，并且
`@deepseek-ai/dsh-cua` 的权限状态 schema 只接受 `darwin` / `windows`。随包插件与启动补丁解决这两点：

- `bootstrap.js` 的 `patchCuaPlatform()` 在 payload 的 `node_modules/@deepseek-ai/dsh-cua/lib/index.js`
  中给 `systemPermissions` 增加 `harmonyos` 分支（幂等标记 `OHOS_CUA_HARMONYOS`），日志
  `cua platform patch applied`；
- 插件 `cordis.patch.yml` 启用 `ui-cua`（`blockSystemInput: false`），插入
  `cua-harmonyos` provider，默认 `agentPreset: standard`、`requireSystemInputApproval: false`；
- provider 通过 `@deepseek-ai/dsh-cua` 的 `installCua(ctx, config, backend)` 注册，提供内存
  `PassThrough` 双工 JSONL channel（不 spawn helper），模型可获得裸 `cua`（standard preset）
  或 `cua_run_code`（其他 preset）工具；
- 动作经 `RpcServer` 的 `cua` 操作调用 `CuaBridge.ets`；其中 `screenshot` 用应用内
  `@ohos.screenshot.capture` 生成 PNG。UI 树和输入优先经 **宿主桥**（见下）调用
  `uitest dumpLayout` / `uitest uiInput` / `uinput`；若设备内 `/sh` 通道可用（设备内 hdc 已连通
  127.0.0.1:8710），也可直接走 `rpcUrl`。

### 通道路由规则

`dsh-cua-harmonyos/index.js` 定义 `CHANNEL_ROUTING`，同时由 `getGuidance()` 返回并注册为独立
system prompt section `dsh-ohos:channel-routing`（`order = getSectionOrder('TOOL_COMPUTER_USE') - 1`）。
核心规则：

- **应用内**（dsh-ohos 自身页面、聊天、插件页等）使用 `cua`：`getCapabilities` →
  `getApp {"selector":"device"}` → `getState` → `click`/`invoke`/`typeText` → 再 `getState` 验证。
- **应用外**（设备 shell、文件、进程、日志、系统信息、包管理、启动或操作其他应用、系统界面点击、
  开发者调试）使用开发者调试通道：先 `web_fetch http://127.0.0.1:8787/info`；`hdc=ok` 时用
  `web_fetch http://127.0.0.1:8787/sh?cmd=<encodeURIComponent(cmd)>`（`tablet-self` 技能有完整说明）；
  8787 `hdc=down` 但存在宿主桥时，先 `http://127.0.0.1:8790/ping`，确认后
  `http://127.0.0.1:8790/run?cmd=<encodeURIComponent(cmd)>`。
- 按操作发生在应用内还是应用外选择，不因为某个工具更方便就混用；开发者通道暂不可用时如实报告，
  不把它伪装成 `cua` 操作。

模拟器实测（2026-12-23，最终种子 HAP）：模型引用系统提示中的规则，先加载 `computer-use` 与
`tablet-self`；`cua.getCapabilities()` 返回 `platform: harmonyos`；`8787 /info` 返回 `hdc=down`
后回退到 8790 宿主桥，`/ping` 返回 `pong`，`/run?cmd=echo%20ROUTE2_OK` 返回 `ROUTE2_OK`，模型回复
`ROUTE2_DONE`。截图：`~/harmony-dev/artifacts/20261223-routing-model-test.png`。

### 宿主桥（模拟器 / USB 真机）

模拟器里 App 沙箱的 `@ohos.UiTest Driver` 与 `inputEventClient` 不可用，且 App 内 hdc 客户端
连不到 8710。开发机侧运行随仓库的桥：

```bash
cd ~/harmony-dev/matepadshell-generic
node tools/cua-host-bridge.mjs &          # 默认 127.0.0.1:8790，hdc 目标 127.0.0.1:16555
hdc -t 127.0.0.1:16555 rport tcp:8790 tcp:8790
```

桥的 `/run?cmd=...` 用 `hdc shell` 执行命令并返回退出码/输出；provider 默认 `transport: auto`
（先探测宿主桥，再回退 `rpcUrl` 的 `/sh`）。真机 USB 调试时设置 `CUA_HDC_TARGET=<key>` 或改
插件配置中的 `hostBridgeUrl`。

### 已验证行为（HarmonyOS 7.0.1 模拟器，2026-12-23）

- 插件 `dsh-cua-harmonyos` 的 fiber 为 `active`；模型调用 `cua.getCapabilities()` 返回
  `platform: harmonyos` 与支持方法列表，`cua.getApp()` 选择设备屏幕，`cua.getState()` 返回
  `uitest dumpLayout` 解析出的 UI 树（示例前 3 行：`Window: HarmonyOS screen`、root、Column）。
- provider 自检 `getState` 约 0.8s，树长约 6.8KB；应用内截图 2880×1920 PNG 约 327KB。
- 插件安装：内置界面「插件 → 添加插件 → 本地目录路径」安装成功，`dsh-ohos-install-probe`
  的安装详情显示版本并可直接启用；`pluginManager.installBundle`/`removeBundle` 也通过 RPC
  验证成功。

### 限制

- 当前 provider 只控制**当前屏幕/前景应用**；`getApp`/`listWindows` 为单一虚拟设备屏幕，
  不提供后台应用多窗口独立控制。
- 需要 UI 树和输入动作时依赖 `uitest`/`uinput` 所在的设备调试环境（宿主桥或 8787 `/sh`）；
  仅截图不依赖。面向普通未开调试设备的产品化需要额外 ArkTS 无障碍能力支持。
- 宿主桥是开发期工具，不在 HAP 内自动启动；见 `tools/cua-host-bridge.mjs` 源码。

## 在应用内安装插件（无 pnpm 方案）

应用沙箱不能 `exec`，设备内也没有 `pnpm`/`git`。`dsh-plugin-manager` 默认通过 `execa("pnpm", ...)`
查询 registry、安装/卸载 bundle，并调用 `git ls-remote`，因此原版在 dsh-ohos 上必然失败。

`bootstrap.js` 的 `patchPluginManagerOhos()` 每次启动时把 `resfile/node/execa-ohos.js` 安装到
`@deepseek-ai/dsh-plugin-manager/lib/execa-ohos.js`，并把 `lib/index.js` 的
`import { execa } from "execa";` 替换为 shim；日志会显示 `plugin manager shim installed` 与
`plugin manager patch applied`。

`execa-ohos.js` 是纯 JS 的兼容层，模拟 execa 的 thenable child（`nodeChildProcess` exit 事件、
`stdout`/`stderr` 异步流、`pid`/`kill`）；支持：

- `pnpm config get registry`：profile `.npmrc` / 环境变量 / 默认 npmjs；
- `pnpm view <spec> <fields...> --json [--registry=...]`：用 `fetch` 读取 registry packument，
  选择精确版本或 semver tag，返回 plugin-manager 需要的 JSON；不访问 GitHub API；
- `pnpm add/install <specs>`：本地目录（`file:`/绝对/相对）、本地或远程 `.tgz`、registry 包；
  解包用自带的 tar.gz 解析器，写入 `node_modules/<name>` 和 `package.json` 的 dependencies；
- `pnpm remove`：移除依赖与目录；`pnpm install --frozen-lockfile` / 无 spec 时按 dependencies
  修剪 shim 安装的包；
- `pnpm` 的进度/错误码（`ERR_PNPM_FETCH_404`、`ERR_PNPM_NO_MATCHING_VERSION` 等）以及
  `plugin-manager` 所需的日志输出文件都能正常对接。

**限制**：shim 不递归解析 npm 依赖；直接依赖若已在 profile `node_modules` 中（例如 dshmarket 需要的 undici、js-yaml），或已随 tarball 放在包内 `node_modules/`（例如 `dsh-opencode-go@0.7.4` 离线包），就可直接安装；都缺失时返回错误。不处理 build scripts，不支持 `git` 依赖；带未预装 npm 依赖的插件请先打包为自含 bundle，或在构建机预装其依赖后随种子/数据目录提供。

### 已验证的插件安装

- 本地插件目录：界面安装 `dsh-ohos-install-probe`（0.0.1）成功，安装完成后界面显示
  「已安装 / 立即启用」；`pluginManager.removeBundle("dsh-pip-status")` 与
  `pluginManager.installBundle("<应用沙箱内路径>/.dsh/plugins/dsh-pip-status")` 均返回
  `ok: true`，`application: restart-required` 后重启 fiber 为 active（0.2–0.4s/次）。
- 本机 0.3.0 本地实例通过真实 `pluginManager.installBundle("/tmp/dsh-ohos-install-probe")`
  安装成功，`packageResult.exitCode = 0`，日志写入 profile `.plugin-manager/logs/`。
- 直接调用 shim 的测试：`view is-number@7.0.0 ... --json`、`view left-pad ... --json`、
  `add is-number@7.0.0`、`remove`、本地目录 add/remove、`install --config.lockfile=false` 修剪
  均通过。

## 插件市场（发现 tab）与模型自装

种子 `profiles/web/package.json` 的 `dsh.profile.bundles` 已包含官方
`@deepseek-ai/dsh-experimental-plugin-market-bundle`。启动时 DSH 加载它的 patch，挂载
`plugin-market`（`@deepseek-ai/dsh-plugin-market`）与 `ui-plugin-market`
（`@deepseek-ai/dsh-client-ui-plugin-market`），插件页出现「发现」tab；默认索引为空。

使用步骤：

1. 在「插件 → 发现 → 添加索引源」填写 JSON 或 Git 索引 URL（测试夹具为
   `http://127.0.0.1:8801/index.json`）。
2. 在卡片上点「安装」→ 确认对话框中的包名与 registry → 安装完成后点「立即启用」。
3. 模型路径：标准 preset 在 `profileContext` 下启用 `plugin_manager` 工具，模型可调用
   `install_bundle`，target 为 `name@version`、可选 `registry`。默认「工作区内修改」权限模式下
   每次 `plugin_manager` 调用都会请求 danger-full-access 审批（界面点「允许一次」即可）；
   会话切到「完全权限」后自动放行。

限制：索引条目只声明安装来源，bundle 的实际校验仍由 plugin-manager 完成；无 pnpm shim 只支持
自包含 bundle，因此市场安装与模型自装都不支持 npm 递归依赖、build scripts 或 git 依赖。

### 测试夹具

`tools/market-fixture/` 提供本地 npm registry + 索引服务与两个探针 bundle：

```bash
node tools/market-fixture/server.mjs &   # 127.0.0.1:8801，日志 /tmp/dsh-test-registry.log
hdc -t 127.0.0.1:16555 rport tcp:8801 tcp:8801
```

- `dsh-ohos-market-probe`：在插件页「发现」通过市场 UI 安装；
- `dsh-ohos-model-probe`：在会话中让模型用 `plugin_manager install_bundle` 自行安装。

两个探针的 `apply()` 会把 `[market-probe] ACTIVE ...` / `[model-probe] ACTIVE ...` 追加到
`$DSH_HOME/payload/node.log`；可用宿主桥或 8787 `/log` 查看。夹具不会被放进随包种子。

### 已验证的最终结果（HarmonyOS 7.0.1 模拟器，2026-12-23）

- 市场 UI：`Ohos Market Probe`（`dsh-ohos-market-probe@0.1.0`）安装成功并点「立即启用」；
  `pluginManager.listBundles` 显示 `enabled=true, installed=true`，
  `include:market-probe` 的 `fiberPhase=active`；设备日志出现
  `[market-probe] ACTIVE version=0.1.0 pid=14481`。
- 模型自装：模型通过 `plugin_manager install_bundle` 安装 `dsh-ohos-model-probe@0.1.0`
  （registry `http://127.0.0.1:8801/`），返回 `stage=enable, enabled=true, application=applied`，
  `include:model-probe` 为 active；日志出现 `[model-probe] ACTIVE version=0.1.0 pid=14481`。
- 两个索引卡在「发现」页均显示「已安装」：`~/harmony-dev/artifacts/20261223-final-market-two-probes.png`；
  模型路由实测截图：`~/harmony-dev/artifacts/20261223-routing-model-test.png`。
- 宿主桥 `8787` 在模拟器下 `hdc=down`（无 8710 监听），开发者调试自动回退 8790；真机 USB
  调试走 `tablet-self` 的 8787 `/sh` 路径。

## 设备上的硬限制

| 限制 | 影响 | 说明 |
|---|---|---|
| 应用沙箱不允许 `exec` | DSH 自带 `bash` 工具与外部子进程不可用 | 需要执行命令时走 `tablet-self` 的 `8787 → hdc 8710` 通道或宿主桥 |
| 没有 python / uv | Agents Anywhere 的 uv 相关能力不可用 | 其余桥接与聊天功能可用 |
| 文件系统权限受限 | shell（uid 2000）不能写 App 数据目录 | 文件读改走 DSH 工具或 8787 调试端点 |
| 没有 pnpm / git | 原版插件安装器失败 | 由 `execa-ohos.js` shim 处理纯 JS 插件安装，见上 |
| 调试签名受 UDID 限制 | 预签名 HAP 只能装到 profile 中登记的调试设备 | 自行用 DevEco Studio 自动签名并在设备上确认调试信任 |
| JIT 权限 | 需要 `ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY`（受限 ACL）并写入调试签名 profile | 否则 V8 初始化可能 `SIGTRAP`；新设备自动签名前请确认该权限已在 profile 的 allowed-acls 中 |
