# dsh-ohos 项目约定

- 目标系统：HarmonyOS / OpenHarmony API 26；bundle `com.xiang.matepadshell`（可改 `AppScope/app.json5`）。
- App 沙箱内不可 `exec`：需要跑命令走设备内 `127.0.0.1:8787` → `hdc 127.0.0.1:8710`（`RpcServer.ets` / `HdcClient.ets`）。
- 平台补丁写在 `entry/src/main/resources/resfile/node/bootstrap.js`（flock、link、附件、ArkWeb resource URL、资源预览），必须幂等。
- 负载：`resfile/dsh/dsh-payload.tar.gz` 解到 `files/payload/dsh`；native 运行依赖在 `entry/libs/arm64-v8a`。
- 用户态种子：`resfile/dsh-user.tar.gz` 必须保持最小化与无凭据（空 `.credentials.yaml`、仅 2 个插件、`tablet-self` 技能）；
  不要提交个人 AGENTS.md、prompt-inject、API key、账号密码或个人插件。
- 签名：`build-profile.json5` 不应提交个人证书/密码（`.sign/` 已被 gitignore）；用 DevEco Studio 自动签名并把 UDID 加入调试 Profile。
- 文档：[README.md](README.md)、[docs/PLUGINS.md](docs/PLUGINS.md)、[docs/PERMISSIONS.md](docs/PERMISSIONS.md)、[docs/SELF-DEBUG.md](docs/SELF-DEBUG.md)。
