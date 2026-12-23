# dsh-ohos 项目约定

- 目标系统：HarmonyOS / OpenHarmony API 26；bundle `com.xiang.matepadshell`（可改 `AppScope/app.json5`）。
- App 沙箱内不可 `exec`：需要跑命令走设备内 `127.0.0.1:8787` → `hdc 127.0.0.1:8710`（`RpcServer.ets` / `HdcClient.ets`）。
- 平台补丁写在 `entry/src/main/resources/resfile/node/bootstrap.js`（flock、link、附件、ArkWeb resource URL、资源预览、会话标题缓存回退、DSH 0.3.0 旧配置/预设迁移），必须幂等。旧 `cordis.patch.yml` 的 `imageMaxBytes`、`dsh-opencode-go`、`tool-office`/`tool-executor-ptc` 由 `migrateLegacyProfileConfig()` 自动迁移，不要删除用户配置。`REMOVED_PLUGINS = []`：用户可按需安装 `dsh-opencode-go` 等模型插件，启动时不再清理。
- 负载：`resfile/dsh/dsh-payload.tar.gz` 解到 `files/payload/dsh`；native 运行依赖在 `entry/libs/arm64-v8a`。
- 用户态种子：`resfile/dsh-user.tar.gz` 必须保持最小化与无凭据（空 `.credentials.yaml`、仅随包插件与 `tablet-self` 技能）；
  不要提交个人 AGENTS.md、prompt-inject、API key、账号密码或个人插件。
- CUA：`plugins/dsh-cua-harmonyos` 接入 `@deepseek-ai/dsh-cua`；平台补丁 `patchCuaPlatform()` 与宿主桥 `tools/cua-host-bridge.mjs`。`CHANNEL_ROUTING` 同时进 provider guidance 和 systemPrompt section `dsh-ohos:channel-routing`：应用内用 `cua`，应用外用开发者调试（8787 `/sh`，不可用时回退 8790 `/run`）。
- 插件安装：`node/execa-ohos.js` 通过 `patchPluginManagerOhos()` 接入 plugin-manager（纯 JS，不依赖 pnpm/git）；包声明 npm 依赖时，依赖检查同时查找 profile `node_modules` 与 tarball 自带的 `node_modules`（允许离线打包直接/传递依赖，例如 `dsh-opencode-go@0.7.4`），都缺失才报错。种子 profile 的 bundles 启用了 `@deepseek-ai/dsh-experimental-plugin-market-bundle`，插件页有「发现」tab；模型可用 `plugin_manager` 工具自装。可重复测试夹具在 `tools/market-fixture/`，探针不放进种子。
- 应用内更新：左下角设置入口在 `entry/src/main/ets/pages/Shell.ets`（README 提及「浮窗 / 核心」上方），逻辑在 `UpdateManager.ets`；更新说明用 `MarkdownReader.ets` 独立面板渲染（源文本仍为 GitHub Release 的 Markdown 正文）；支持 GitHub 直连 / gh-proxy.com 镜像 / 自定义源，安装依赖宿主桥 `tools/cua-host-bridge.mjs` 的 `/install-hap`（模拟器）或设备内 8787 `bm install -r`（真机 hdc=ok）。`bootstrap.js` 用户种子用 v2 标记同步：保留 `.credentials.yaml`、用户 `cordis.patch.yml`，合并 profile bundles/dependencies；不要退回种子全量覆盖 `.dsh`。测试夹具在 `tools/update-fixture/`（支持 `NOTES_FILE` 富 Markdown notes），夹具构建的 mock HAP 不提交、不发布。
- 更新进度：`UpdateManager.ets` 的 `UpdateProgress`（step/detail/downloaded/total/speed/speedLabel/percent）经 `Shell.ets` 的 `updateProgressPanel()` 每 250ms 展示；模拟器宿主桥 `GET /install-progress` 返回 `activeJob`，设备内 hdc 在 `request.downloadFile` progress 与 `hdc.exec` 分块上传时上报。发布资产时未签名 HAP 命名为 `*.hap.unsigned`（避免旧版更新器选中），signed-debug HAP 必须由作者 Profile 签名。
- 签名：`build-profile.json5` 不应提交个人证书/密码（`.sign/` 已被 gitignore）；用 DevEco Studio 自动签名并把 UDID 加入调试 Profile。发布新版本时 `AppScope/app.json5` 的 versionCode 必须大于上一版（当前 0.2.4 / 1000005）。
- 文档：[README.md](README.md)、[docs/PLUGINS.md](docs/PLUGINS.md)、[docs/PERMISSIONS.md](docs/PERMISSIONS.md)、[docs/SELF-DEBUG.md](docs/SELF-DEBUG.md)。
