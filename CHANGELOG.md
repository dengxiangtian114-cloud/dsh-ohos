# Changelog

## v0.2.2（2026-12-23）

应用版本：`versionName: 0.2.2`，`versionCode: 1000003`（可从 `0.2.1 / 1000002`、`0.2.0 / 1000001` 或旧 `1.0.0 / 1000000` 覆盖升级）。

### 新增

- **更新下载进度显示**
  - 设置页点击「立即更新」后显示进度卡片：当前步骤、总下载量、已下载量（含百分比）、当前下载速度和进度条。
  - 模拟器宿主桥新增 `GET /install-progress`；`tools/cua-host-bridge.mjs` 在下载、字节数统计、SHA-256 校验和 `hdc install` 阶段持续上报步骤、已下载/总量、速度和百分比。
  - `UpdateManager.ets` 新增 `UpdateProgress` 与 `install(..., onProgress)`；`installViaBridge` 每 250ms 轮询 `/install-progress`，`installViaHdc` 在 `request.downloadFile` 的 `progress` 事件和 `hdc.exec` 写入分块中每 250ms 上报。`Shell.ets` 新增 `updateProgressPanel()`。

### 修复

- **应用内更新选包优先级**
  - 旧逻辑遍历 Release assets 时遇到 unsigned 就 `break`，当 signed-debug 在前、unsigned 在后时会误选未签名 HAP。v0.2.2 分别收集 signed / unsigned 候选，优先 `signed-debug.hap`，未签名包仅作回退。
  - v0.2.2 Release 的未签名应用包命名为 `dsh-ohos-v0.2.2-unsigned.hap.unsigned`，使 v0.2.0 / v0.2.1 旧更新器（只匹配 `.hap` 后缀）也会选择 signed-debug HAP；下载后需改回 `.hap` 再自行签名。
- **更新说明长度**
  - `UpdateManager.check()` 的 releaseNotes 截断上限由 1200 提升到 20000 字符，完整显示 v0.2.2 及后续 Markdown Release notes。

### 测试夹具

- `tools/update-fixture/server.mjs` 新增 `THROTTLE_BPS` 下载限速（字节/秒），用于验证进度卡片和速度显示。

### 验证

- 模拟器（HarmonyOS 7.0.1 / API 26，v0.2.2 / 1000003）：
  - 自定义源夹具返回 mock v0.2.3（280,600,380 B，`THROTTLE_BPS=12582912`）。
  - 检测更新显示 `发现新版本 v0.2.3（当前 v0.2.2）`；点击立即更新后，UI 依次显示「正在下载更新包」→「正在安装更新包」→ 完成。
  - 下载过程中界面读数为总下载量 267.6 MB，已下载量从 22.0 MB（8%）→ 46.8 MB（17%）→ … → 267.6 MB（100%），速度约 10.7–11.0 MB/s。
  - 宿主桥 `/install-progress` 最终返回 `ok: true, done: true, step: "安装完成"`；模拟器重启后版本变为 0.2.3，证明下载、校验、覆盖安装链路完整。
- 真机 MatePad Mini 本轮未安装，留给用户自行验证应用内升级；Release 的 signed-debug HAP 使用作者调试 Profile（包含已登记平板）。

### 说明

- 本轮未改动 payload 与用户种子内容；payload、native libs、seed 资产沿用 v0.2.0/v0.2.1 内容，并以 v0.2.2 名称重新发布以保持脚本一致。

## v0.2.1（2026-12-23）

应用版本：`versionName: 0.2.1`，`versionCode: 1000002`（可从 `0.2.0 / 1000001` 直接覆盖升级）。

### 新增

- **内置 Markdown 更新说明阅读器**
  - 设置页仍以 GitHub Release 的 Markdown 正文作为更新说明；默认显示 3 行摘要，点击「阅读更新说明」打开独立全屏面板。
  - 离线解析标题、段落、粗体、链接、行内代码、有序/无序列表、任务列表、引用、代码块、分隔线与表格；不依赖 WebView。
  - 新增 `entry/src/main/ets/pages/MarkdownReader.ets`；设置页（`Shell.ets`）增加 `notesReaderOpen` 状态与 `notesReaderOverlay()`，修复阅读器内容被 Scroll 垂直居中的问题。
- **更新夹具支持富 Markdown**
  - `tools/update-fixture/server.mjs` 新增可选 `NOTES_FILE` 环境变量，用于加载 Markdown 更新说明。

### 修复

- **历史会话顶部显示原始 UUID**
  - 打开模型 provider 或插件已不存在、Host 已 dispose 的历史会话时，客户端会移除其 summary，`ConversationSessionHeader` 的 `deriveAncestry()` 返回空并回退渲染 `session-XXXX`。
  - `bootstrap.js` 新增幂等的 `patchClientTitleFallback()`：在 `dsh-api-session-controller` 的列表投影中把 `displayTitle` 缓存到 `globalThis.__dshOhosSessionTitles`，并在 `dsh-client-ui-conversation` 的 `deriveAncestry()` 空链时从缓存回退。
  - 模拟器实测：缓存写入成功，打开会话顶部显示中文标题而不是 UUID；本地 patch 单测验证空链返回缓存标题。

### 验证

- 模拟器（HarmonyOS 7.0.1 / API 26）：
  - 全新安装 0.2.1 / 1000002，设置页显示 `dsh-ohos v0.2.1`。
  - 自定义源夹具返回 v0.2.2 与富 Markdown 说明：检测成功，阅读面板正确渲染标题、粗体、有序/无序列表、引用、代码块、表格与链接。
- 真机 MatePad Mini 本轮未安装；由用户自行测试应用内升级（Release 同时提供 signed-debug 与 unsigned HAP）。

### 说明

- `dsh-ohos-v0.2.1-signed-debug.hap` 使用作者调试 Profile，仅适用于已登记设备；其他设备请使用未签名 HAP 自行签名。
- 本轮未改动直达负载与用户种子；payload、native libs、seed 资产与 v0.2.0 内容一致，仅以 v0.2.1 资产名重新发布以便脚本保持一致。

## v0.2.0（2026-12-23）

应用版本：`versionName: 0.2.0`，`versionCode: 1000001`（可从旧 `1.0.0 / 1000000` 直接覆盖升级）。

### 新增

- **HarmonyOS computer use（CUA）**
  - 新的 `dsh-cua-harmonyos` 随包插件通过 `installCua(ctx, config, backend)` 接入 DSH 0.3.0 原生 computeruse，使用内存双工 channel，无需 spawn helper。
  - 支持 `getCapabilities`、`getApp`、`getState`、`listWindows`、`screenshot`、`click` / `invoke`（elementId 或坐标）、`typeText`、`pressKey`、`drag`、`scroll` 等方法。
  - `bootstrap.js` 新增幂等的 `patchCuaPlatform()`；应用内启用 `ui-cua`、provider 与 computer-use skill。
- **通道路由规则**
  - 在 `dsh-cua-harmonyos` 的 provider guidance 及独立 system prompt section `dsh-ohos:channel-routing` 中明确：**应用内使用 `cua`，应用外使用开发者调试**。
  - 开发者调试优先使用设备内 `127.0.0.1:8787/info`、`/sh?cmd=`；不可达时回退宿主桥 `127.0.0.1:8790/run?cmd=`。
- **插件市场**
  - 种子 profile 启用 `@deepseek-ai/dsh-experimental-plugin-market-bundle`，插件页新增「发现」tab；默认索引为空，可通过「添加索引源」配置 JSON/Git 索引。
  - 模型可通过内置 `plugin_manager` 工具的 `install_bundle` 自行安装插件。
- **应用内插件安装**
  - 新增纯 JS pnpm/execa 兼容层 `execa-ohos.js`，经 `patchPluginManagerOhos()` 注入插件管理器，支持本地目录、tarball、registry 自包含 bundle 的查询、安装与卸载；不依赖 pnpm/git。
  - 不递归安装 npm 依赖，不执行 build scripts，不支持 git 依赖。
- **设置页与应用内更新**
  - 左下角「浮窗 / 核心」上方新增「设置」入口，显示当前版本、更新源、手动检测、立即更新、仓库地址与 MIT 项目清单。
  - 更新源支持 **GitHub 直连 / 境内镜像（gh-proxy.com）/ 自定义源**。
  - 新增 `UpdateManager.ets`：查询 Release、选择 `.hap` 资产（优先已签名包，回退未签名包）、下载与 SHA-256 校验；模拟器经宿主桥 `/install-hap`，真机经设备内 hdc `bm install -r` 覆盖安装。
  - 用户种子同步升级为 v2 标记：更新时保留 `.dsh/.credentials.yaml` 与用户 `cordis.patch.yml`，合并 profile 的 `bundles` / `dependencies`，保留已安装插件；`.dsh` 之外的目录不触碰。
- **测试夹具**
  - `tools/market-fixture/`：市场与模型自助安装测试（本地 registry、`dsh-ohos-market-probe`、`dsh-ohos-model-probe`）。
  - `tools/update-fixture/`：应用内更新测试（构建 v0.2.1 mock HAP、启动本地 Release API）。

### 验证

- 模拟器（HarmonyOS 7.0.1 / API 26）：
  - CUA `getCapabilities` 返回 `platform: harmonyos`，模型通过 `cua` 读取 UI 树并正常回复。
  - 通道路由：模型引用规则，应用内 CUA 与宿主桥开发者调试均成功。
  - 插件市场 UI 安装 `dsh-ohos-market-probe`、模型自装 `dsh-ohos-model-probe` 均启用并 active。
  - 设置页 GitHub 直连、境内镜像检测正常；自定义源 v0.2.1 从检测、下载、安装到重启后显示 v0.2.1，已装插件与 `.credentials.yaml` 保留。
- 真机 MatePad Mini（OpenHarmony 7.0.0.130 / API 26）：
  - 从 `1.0.0 / 1000000` 覆盖安装到 `0.2.0 / 1000001`，原有会话与配置保留，设置页显示 `dsh-ohos v0.2.0`。

### 说明

- `dsh-ohos-v0.2.0-signed-debug.hap` 使用作者调试 Profile，仅适用于已登记设备及对应模拟器；其他设备请使用未签名 HAP 自行签名。
- 应用内更新在真机安装阶段依赖设备内 8787 `hdc=ok`（`bm install -r`）；模拟器依赖宿主桥 `/install-hap`。
- 本轮真机测试范围为 MatePad Mini 的覆盖升级与设置页；真机应用内更新安装阶段尚未单独回归。

## v0.1.0（2026-12-22）

首个公开版本：把 DeepSeek Harness 0.3.0-rc.4 装入 HarmonyOS / OpenHarmony ArkTS 外壳，内置 libnode 26.13.0 与 ArkWeb，带 Agents Anywhere、终端、8787 设备内自调试与后台画中画状态浮窗。

- 模拟器全新安装验证：`sharp` 探测成功、`dsh web` 监听 3081、DeepSeek 对话与文件工具正常。
- 种子不含 API Key、模型服务账号或 Agents Anywhere 账号密码。
