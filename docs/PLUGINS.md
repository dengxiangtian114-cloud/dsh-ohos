# 随包插件与用户态种子

`entry/src/main/resources/resfile/dsh-user.tar.gz` 是通用版的干净用户态种子，解压到设备
`files/.dsh/`（`DSH_HOME`）。它只保留让应用开箱可用的最小内容：

| 内容 | 说明 |
|---|---|
| `profiles/web/cordis.patch.yml` | 仅保留 `ui-chat.transcriptView: verbose`。DSH 0.3.0 已默认提供 DeepSeek 官方 provider / 模型目录与 `agent-default-model: deepseek-official / deepseek-flash`；`dsh-tool-fs` 默认 `applyPatch = edit = true`，`apply_patch` 删除工具开箱可用，无需旧版 preset 覆写 |
| `profiles/web/package.json` | 声明 profile bundles：`@deepseek-ai/dsh-base`、`@deepseek-ai/dsh-web-app`、`dsh-pip-status`、`@agents-anywhere/dsh-bridge-next` |
| `profiles/web/compatibility.json` | 允许 `@agents-anywhere/dsh-bridge-next@2.1.0` 运行在 `0.3.0-rc.4`（上游 peer 范围截止 0.2.x，实际验证可用） |
| `.credentials.yaml` | 空凭据库（`version: 1`、`records: {}`、`refs: {}`），不含任何 API key 或会话密钥；首次使用请在 DSH 界面填入自己的 DeepSeek API Key |
| `plugins/dsh-pip-status` | 后台浮窗状态插件（PiP 状态机，轮询 `agents`/`typertGateway`，推送到 `127.0.0.1:8787/agentstate`） |
| `plugins/@agents-anywhere/dsh-bridge-next` | Agents Anywhere 桥接插件 2.1.0；不内置账号密码，登录在应用内 Agents 页面手动完成 |
| `profile-deps/` | 上面两个插件运行所需的第三方依赖闭包（约 40 个包，含 `meshcall`、`qrcode` 及其依赖；客户端 bundle 自带 React 相关代码） |
| `skills/tablet-self/SKILL.md` | 设备内自调试技能说明（`127.0.0.1:8787`：`/sh` `/shot` `/debug` `/info` `/agentstate` 等） |

不随通用版携带的内容：个人 `AGENTS.md` / `prompt-inject.md`、`router`、`redteam`、`netlink`、
`bin`、个人 `skills` / `.agent-presets`、`dsh-opencode-go`，以及以旧版本同步过的其他个人插件。

## 启动时的安装逻辑

`entry/src/main/resources/resfile/node/bootstrap.js` 的 `ensurePlugins()`：

1. 把种子 `profile-deps/*` 复制到 `profiles/web/node_modules`（已存在的包跳过）；
2. 按 `PLUGIN_PKGS = ['dsh-pip-status', '@agents-anywhere/dsh-bridge-next']` 复制插件；
3. 修改 `profiles/web/package.json` 的 `dsh.profile.bundles`，补齐这两个插件并移除
   `REMOVED_PLUGINS = ['dsh-opencode-go']`。

旧版安装升级时，种子按 tar 大小变化重新解包，但不会删除设备上已有的个人文件或旧插件；
新装设备得到的就是上表的干净种子。要让用户自行安装其他插件，可修改 `PLUGIN_PKGS` 或在
DSH 界面中使用插件管理功能（视设备沙箱限制而定）。

## 设备上的硬限制

| 限制 | 影响 | 说明 |
|---|---|---|
| 应用沙箱不允许 `exec` | 自带 `bash` 工具、插件市场里的 pnpm 等不可用 | 需要执行命令时走 `tablet-self` 的 `8787 → hdc 8710` 通道 |
| 没有 python / uv | Agents Anywhere 的 uv 相关能力不可用 | 其余桥接与聊天功能可用 |
| 文件系统权限受限 | shell（uid 2000）不能写 App 数据目录 | 文件读改走 DSH 工具或 8787 调试端点 |
| 调试签名受 UDID 限制 | 预签名 HAP 只能装到 profile 中登记的调试设备 | 自行用 DevEco Studio 自动签名并在设备上确认调试信任 |
| JIT 权限 | 需要 `ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY`（受限 ACL）并写入调试签名 profile | 否则 V8 初始化可能 `SIGTRAP`；新设备自动签名前请确认该权限已在 profile 的 allowed-acls 中 |
