# Changelog

## v0.2.14（2027-01-01）

应用版本：`versionName: 0.2.14`，`versionCode: 1000016`（可从 `0.2.13 / 1000015` 及更早版本覆盖升级；内置 DSH 升级到 `@deepseek-ai/dsh@0.4.1-alpha.2`）。

### 更新

- **内置 DSH 升级到 `@deepseek-ai/dsh@0.4.1-alpha.2`**
  - npm `dist-tags` 的 `alpha` 指向 `0.4.1-alpha.2`；重新生成 OHOS payload `dsh-payload-0.4.1-alpha.2-ohos-arm64.tar.gz`（111,613,842 字节，解包 43,635 个文件，tar 条目 48,765，sha256 `06725ee26bc894019648326bd44ff894b408090fe26cbc633dfc182c27616353`）。裁剪规则与 OHOS dlopen/JS fallback 等运行时补丁沿用；alpha.2 新增 `@deepseek-ai/dsh-file-lock` 等包。用户种子 `profiles/web/compatibility.json` 增加 `0.4.1-alpha.2` 并同步 `cordis.patch.yml` 注释；空 `.credentials.yaml` 与 v2 合并逻辑保持不变。
  - 上游 Node engines 仍为 `^24.22.3 || >=26.13.1`，外壳继续使用 libnode 26.13.0。
- **搜索功能实测（HarmonyOS 7.0.1 模拟器，API 26，DeepSeek-V4.1-Flash High，智能体模式）**
  - 图片搜索（`web_search` `type: image` / DeepSeek `text_to_image`）：查询 `red panda`，界面显示网页搜索缩略图并返回 3 个图片 URL（`shot-20270101-190643.jpeg`）。
  - 文本搜索 + 网页读取：`web_search` 查 DeepSeek V4.1 release notes，再 `web_fetch` 读取返回的官方 URL，正确回复文档标题（`shot-20270101-190757.jpeg`）。
  - 以图搜图（`image.source` / `image_to_image`）：使用无重定向的直达图片 URL（`static.toiimg.com`）成功返回 2 个图片 URL（`shot-20270101-190937.jpeg`）；首次使用跨源 301 的 WordPress 图床 URL 失败，DSH `web_fetch` 不跟随跨源重定向，DeepSeek API 报 `HTTP 400: unable to fetch image from 'image.url'`。需使用可直接访问的图片 URL 或对话内图片。
  - 多查询搜索：一次 `web_search` 传入 `queries` 两条查询（DeepSeek V4.1 release notes、DeepSeek API pricing），成功返回两组官方来源标题（`shot-20270101-191035.jpeg`）。
  - 最终 signed v0.2.14 包覆盖安装后再次测试图片搜索（`snowy owl`），回复 “Final build image search works.”（`shot-20270101-191614.jpeg`）；运行日志仅 GL shader / Skia 警告，无搜索异常。
- **MatePad Mini 真机复测（OpenHarmony 7.0.0.130 / API 26，2027-01-01）**：通过电脑 `hdc install -r` 覆盖安装正式 signed v0.2.14（versionCode 1000016）成功，旧会话、凭据与 14 个 bundle 保留；在新建会话（默认「智能体模式」、DeepSeek-V4.1-Flash-1214 Max）中实测图片搜索（`red panda`，3 个图片 URL）、文本搜索 + `web_fetch`（`https://api-docs.deepseek.com/` HTTP 200）、以图搜图（直达 `toiimg.com` 图片 URL 返回所属报道页）与多查询 `web_search`（两条 `queries` 合并去重返回 10 条）全部成功（`shot-20270101-202346/202505/202751/202936.jpeg`）；`node.log` 记录 `user credentials preserved`、`user package merged bundles= 14 deps= 7`、`plugins installed 3 bundles added 0 total 14`、`core worker thread 1 up v26.13.0`、`runCli settled`。
- **构建与清单**
  - signed `dsh-ohos-v0.2.14-signed-debug.hap` 284,592,771 字节，sha256 `d71c5f715da17e1c8cab1f51c5d33cd54f4b5e178b797d97b3eeb53da0c0cc1f`；unsigned 282,809,520 字节，sha256 `f06c31887f988369341b0506a56616c12feb44cdfbef0bfdb5132c976aa4980c`。
  - `update-manifest.json`（v0.2.13 → v0.2.14）：58,406 字节，427 块（354 块带 `from`），复用 165,822,464 字节，网络下载 118,770,307 字节（约 113.27 MiB，73 个 Range，单次上限 4 MiB），sha256 `926541f74366d6bb20f6c77038f17981dc5435ba250cf400718a640723f18613`。payload 整体升级导致需重新下载大部分 payload。
  - 种子 `dsh-user-seed-v0.2.14.tar.gz` 4,659,715 字节，sha256 `5f7299973ad3b5fbc52ebb7bc44e5275dfbddf735f6b332dbcbe7b5503ad4500`；native-libs 沿用 `342975e2…`；SHA256SUMS 704 字节，sha256 `20e463cc569a3f482472723603333b91e1cd1e764efd6018c85bb00ea1450929`。
- **模拟器升级日志**：`extracting payload ... mark= v2-111613842 prev= v2-111180768`、`extracted files 43635 in 19058 ms`、`user files synced 4006`、`ptc runtime parent patch applied`、`ptc runtime worker patch applied`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`。

## v0.2.13（2026-12-31）

应用版本：`versionName: 0.2.13`，`versionCode: 1000015`（可从 `0.2.12 / 1000014` 及更早版本覆盖升级；内置 DSH 仍为 `@deepseek-ai/dsh@0.4.1-alpha.1`，payload 与种子沿用 v0.2.12）。

### 修复

- **修复 DSH 0.4.1-alpha.1 默认「智能体模式」PTC 工具全部不可用**
  - 现象：MatePad Mini 升级 v0.2.12 后，所有会话工具报 `worker-exit: subprocess-local: command "/system/bin/appspawn" is not an executable file`；默认「智能体模式」的 `run_code` 以及挂在其内的 web search、web fetch、bash 等工具全部失败。
  - 根因：默认「智能体模式」映射到 `ptc` preset，`@deepseek-ai/dsh-ptc-runtime-node` 启动私有 Node worker 时默认取 `process.execPath`。鸿蒙 libnode 的 `process.execPath` 是 `/system/bin/appspawn`，应用沙箱不能执行它（`spawnSync('/system/bin/sh')` 同样长期报 EACCES），因此 PTC worker 无法启动。
  - 修复：`entry/src/main/resources/resfile/node/bootstrap.js` 新增幂等 `patchPtcRuntimeOhos()`：启动核心前对 payload 内的 `@deepseek-ai/dsh-ptc-runtime-node/lib/{index,process}.js` 打标替换。在 `DSH_OHOS_PTC_WORKER=1` 时，父进程改用 `node:worker_threads` 的 `Worker` 拉起 PTC `process.js`，控制流、stdout/stderr 与退出状态改走 `parentPort`/`postMessage`；worker 内用本地目录状态覆盖 `process.chdir`/`process.cwd`（worker_threads 不支持原生 chdir）。`runCore()` 设置 `DSH_OHOS_PTC_WORKER=1`，此后 PTC 不再派生外部子进程，payload 本身无需重新打包。
  - 验证：host Node 26 上用真实 `NodePtcRuntime` + `DSH_OHOS_PTC_WORKER=1` 执行 `inspect("hello-from-ohos-ptc", 2 + 3)`，输出 `hello-from-ohos-ptc 5`；用 `stateOwner` 连续两次运行验证 `globalThis.keep` 保留（`retained 42`），binding 调用与 `release` 正常。
  - 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）：覆盖安装 v0.2.13/1000015 后，`node.log` 记录 `ptc runtime parent patch applied`、`ptc runtime worker patch applied`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`；设置页显示 `dsh-ohos v0.2.13` / 当前版本 `v0.2.13`（`shot-20261231-142839.jpeg`），`bm dump` applicationInfo `versionCode 1000015` / `versionName 0.2.13`。模拟器数据为空凭据，停在「开始使用」，未能在模拟器内驱动真实模型调用 `run_code`；MatePad Mini 已安装同一测试构建并确认补丁日志，模型调用回归受设备离线中断，需复连后补测。
  - 说明：此补丁只解决 PTC 的 `worker_threads` 托管执行；不绕过应用沙箱对 `exec` 的限制，直接子进程工具（如 `bash`）仍不可用。

### 说明

- signed `dsh-ohos-v0.2.13-signed-debug.hap` 284,158,553 字节（sha256 `2494c4617ca6701ee16e0ea9ca19ed5db91fc29f3e3646ad1622e7a7ad7cbdfc`）；unsigned 282,376,507 字节（sha256 `3adab156459833840b2d55bf65a98476eaafdc3679c5e229bd7cb807d0d61ea7`）。
- `update-manifest.json`（v0.2.12 → v0.2.13）：72,878 字节，525 块（477 块带 `from`），复用 281,638,274 字节，网络 2,520,279 字节（约 2.40 MiB，48 个 Range 请求，单次上限 4 MiB），manifest sha256 `e52e1b8b5b1d8c1d34e5f0117844620e8819dfcee2c2f2b1e173393538ea7635`。
- 资产沿用 v0.2.12 的 payload `dsh-payload-0.4.1-alpha.1-ohos-arm64.tar.gz`（111,180,768 字节，sha256 `1d6f989de8529422d6ff924f850eaef1e296aa7ba8209c0de61e641d45b779d2`）；native-libs 改名重打包（19,357,398 字节，sha256 `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d`）；种子 `dsh-user-seed-v0.2.13.tar.gz`（4,659,776 字节，sha256 `b8b4994c3ece5af83cc18b8a4bbda7a56cb9c70ad7e777a91552bd065f469585`）；opencode 包沿用 0.7.4（sha256 `68b792377abe0d8bd1fbfa25bdd14476c8fde5e0b4315a4c992b65eacebd0b89`）。Release 8 资产含 `SHA256SUMS`（704 字节，sha256 `7ba87951d42e41191b62d884f7cfc79e8db8dd660cce2312bb023ef162a0fb57`）。

## v0.2.12（2026-12-29）

应用版本：`versionName: 0.2.12`，`versionCode: 1000014`（可从 `0.2.11 / 1000013` 及更早版本覆盖升级）。

### 变更

- **升级内置 DSH 至 `@deepseek-ai/dsh@0.4.1-alpha.1`**
  - 2026-12-29 核对 npm `@deepseek-ai/dsh`：`latest=0.4.0-rc.2`、`next=0.4.0-rc.2`、`alpha=0.4.1-alpha.1`；按用户指定采用 0.4.1 的 alpha 预发布版本 `0.4.1-alpha.1`。`engines.node` 仍为 `^24.22.3 || >=26.13.1`，本外壳沿用 libnode 26.13.0 并在模拟器实测通过。
  - 新 payload 为 43,501 个文件、48,614 个 tar 条目、111,180,768 字节：从 npm 安装（671 包 / 约 749 MB）裁剪 `@deepseek-ai/dsh` 自身包层、`@deepseek-ai/libreoffice-kit-darwin-arm64`、`@img/sharp-darwin-arm64`、`@img/sharp-libvips-darwin-arm64` 与 `sherpa-onnx-darwin-arm64`；所有 `@deepseek-ai/*` 核心包升级到 0.4.1-alpha.1（cordis 4.3.1-alpha.1、schemastery 3.21.1-alpha.1 等），新增 `dsh-deepseek-account-notifications`、`dsh-shell-local`、`dsh-tool-cua` 等包。`sharp` 0.35.5 与 `node-addon-require-builtin` 0.1.10 未变，继续沿用 OHOS `openharmony-arm64` dlopen 补丁与 `--expose-internals` JS fallback。
  - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.1-alpha.1`（保留既有版本），`cordis.patch.yml` 注释同步；v2 种子合并继续保留 `.credentials.yaml`、会话与用户插件。8 个运行时补丁（flock、cua、plugin-manager、title cache/fallback、resource protocol、link、attachment）锚点在 alpha.1 payload 上全部命中。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- 覆盖升级：在已装 v0.2.11/1000013 的模拟器安装 v0.2.12 signed 包成功；`node.log` 显示 `extracting payload ... mark= v2-111180768 prev= v2-110755968`、`extracted files 43501 in 6363 ms`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`；8 个运行时补丁 applied；Web UI 正常打开，插件页正常（`shot-20261229-222337.jpeg`），设置页显示 `dsh-ohos v0.2.12` / 当前版本 `v0.2.12`（`shot-20261229-222341.jpeg`）。
- 全新数据：`bm clean -n com.xiang.matepadshell -d` 后启动，`extracting payload ... prev= `、`extracted files 43501 in 6722 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无插件 skip（`shot-20261229-222419.jpeg`）。
- `bm dump` 确认 applicationInfo `versionCode 1000014` / `versionName 0.2.12`；`payload/dsh/package.json` 版本 `0.4.1-alpha.1`。

### 说明

- signed `dsh-ohos-v0.2.12-signed-debug.hap` 284,154,395 字节（sha256 `62cfbcbbff56b79fec4a45a7dd5a38749ec7b9211d908c56b5bdd64389b7eff9`）；unsigned 282,370,010 字节（sha256 `e4e33e429d2f34f8dfb981c4427d5355e9921649c8a82b2edb7cee0a15a1f8f2`）。
- `update-manifest.json`（v0.2.11 → v0.2.12）：58,580 字节，428 块（355 块复用），复用 165,817,764 字节，网络 118,336,631 字节（约 112.85 MiB，73 个 Range 请求，单次上限 4 MiB），manifest sha256 `e6c1a91fb9782e56b9bb5b190677f0ac266bdddf7f5576dabf2cedee7f1adb07`。
- 新 payload 资产 `dsh-payload-0.4.1-alpha.1-ohos-arm64.tar.gz` 111,180,768 字节（sha256 `1d6f989de8529422d6ff924f850eaef1e296aa7ba8209c0de61e641d45b779d2`）；新种子 `dsh-user-seed-v0.2.12.tar.gz` 4,659,776 字节（sha256 `b8b4994c3ece5af83cc18b8a4bbda7a56cb9c70ad7e777a91552bd065f469585`）；native-libs 重打包 19,357,398 字节（sha256 `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d`）；opencode 包沿用 0.7.4（sha256 `68b792377abe0d8bd1fbfa25bdd14476c8fde5e0b4315a4c992b65eacebd0b89`）。
- Release 为 8 个资产（含 SHA256SUMS 704 字节，sha256 `d7d8774ae7b974f85741e0a671ab0167e95da7fec82caed7810585a12452ff20`）。

## v0.2.11（2026-12-29）

应用版本：`versionName: 0.2.11`，`versionCode: 1000013`（可从 `0.2.10 / 1000012` 及更早版本覆盖升级）。

### 变更

- **升级内置 DSH 至 `@deepseek-ai/dsh@0.4.0-rc.2`**
  - 2026-12-29 核对 npm `@deepseek-ai/dsh`：`latest=0.4.0-rc.1`、`next=0.4.0-rc.2`、`alpha=0.4.0-alpha.3`；采用 0.4 系列最新预发布 `0.4.0-rc.2`。`engines.node` 仍为 `^24.22.3 || >=26.13.1`，本外壳沿用 libnode 26.13.0 并在模拟器实测通过。
  - 新 payload 为 43,291 个文件、48,370 个 tar 条目、110,755,968 字节：从 npm 安装（668 包）裁剪 `@deepseek-ai/dsh` 自身包层、`@deepseek-ai/libreoffice-kit-darwin-arm64`、`@img/sharp-darwin-arm64`、`@img/sharp-libvips-darwin-arm64` 与 `sherpa-onnx-darwin-arm64`；所有 `@deepseek-ai/*` 核心包更新到 0.4.0-rc.2，并带入若干传递依赖补丁版本（aws-sdk、smithy、ajv、eventsource-parser、form-data-encoder、shell-quote 等）。`sharp` 0.35.5 与 `node-addon-require-builtin` 0.1.10 未变，继续复用 OHOS `openharmony-arm64` dlopen 补丁与 `--expose-internals` JS fallback。
  - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.0-rc.2`（保留 `0.3.0-rc.4`、`0.4.0-alpha.1`、`0.4.0-rc.1`），`cordis.patch.yml` 注释同步；`ensureUserFiles()` 的 v2 合并继续保留 `.credentials.yaml`、用户会话与用户插件。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- 覆盖升级：在已装 v0.2.10/1000012（含用户插件 dsh-research-preset 1.5.0、dsh-opencode-go 0.7.12、dsh-purge-community 1.9.2）的模拟器上安装 v0.2.11 signed 包成功；`node.log` 显示 `extracting payload ... mark= v2-110755968 prev= v2-110753200`、`extracted files 43291 in 7724 ms`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 9`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`。Web UI 正常，插件页显示三个用户插件（`shot-20261229-205530.jpeg`），设置页显示 `dsh-ohos v0.2.11` / 当前版本 `v0.2.11`（`shot-20261229-205757.jpeg`）。
- Purge 状态页显示 `DSH 0.4.0-rc.2`；其 1.9.2 将 rc.2 标为「未验证版本」并提示可更新到 1.9.7，但插件正常加载、仍可使用（`shot-20261229-205551.jpeg`）。`bm dump` 确认 applicationInfo `versionCode 1000013` / `versionName 0.2.11`。
- 全新数据：`bm clean -n com.xiang.matepadshell -d` 后启动，`extracting payload ... prev= `、`extracted files 43291 in 6536 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无插件 skip；首次文件/截屏/麦克风/位置/运动权限与预览版说明流程通过，主界面正常（`shot-20261229-210100.jpeg`）。

### 说明

- signed `dsh-ohos-v0.2.11-signed-debug.hap` 283,728,420 字节（sha256 `15ca4b8eeec6ec9e4adfac551cef574053a0068b4fb9bd9fdb7972b971ab0d46`）；unsigned 281,945,212 字节（sha256 `62020dd10b75fd9a078a687daf2cb2699039d4bbfec9503bd1334b11c98aa628`）。
- `update-manifest.json`（v0.2.10 → v0.2.11）：58,297 字节，426 块（353 块复用），复用 165,826,732 字节，网络 117,901,688 字节（约 112.44 MiB，73 个 Range 请求，单次 Range 上限 4 MiB），manifest sha256 `f46f513e73a5d49ff45d543df06dc881355a48f101c5c5ffcf56d06ee3ab4311`。
- 新 payload 资产 `dsh-payload-0.4.0-rc.2-ohos-arm64.tar.gz` 110,755,968 字节（sha256 `1aee321466a53de0943870dc33eeb0323c7ac53765377e1f64c2674c2816efc6`）；新种子 `dsh-user-seed-v0.2.11.tar.gz` 4,659,778 字节（sha256 `d841baca5eb938ca1bf0547f48b0720d7de89bcce7cbbad218196a5fdf58c3b1`）；native-libs 重打包 19,357,398 字节（sha256 `75d43baecde496ff51d4a5f55f06ae425bc99b82056b00af13fee0dbf927e1de`）；opencode 包沿用 0.7.4（sha256 `68b792377abe0d8bd1fbfa25bdd14476c8fde5e0b4315a4c992b65eacebd0b89`）。
- Release 为 8 个资产（含 SHA256SUMS 701 字节，sha256 `08700e11cebd1017d9a42d8bf2872e36bb2cfc8667245bb09d10210c2b6b8198`）。

- **清单超时修复（2026-12-29 晚）**：Release 初版清单将 117.9 MB 连续差异合并为单个 115.8 MB Range，MatePad Mini 用境内镜像更新到第 392/399 块时报 `Operation timeout`；`tools/make-update-manifest.py` 新增 `--max-range`（默认 4 MiB）限制合并后的单次下载长度，重新生成清单（426 块 / 73 个 Range）并替换 Release 的 `update-manifest.json` 与 `SHA256SUMS`；更新器代码无需修改。

## v0.2.10（2026-12-27）

应用版本：`versionName: 0.2.10`，`versionCode: 1000012`（可从 `0.2.9 / 1000010` 及更早版本覆盖升级；v0.2.8/v0.2.9 在上传时仍会因 `readSync` 偏移损坏回退到约 85 KB/s base64，建议旧设备先用电脑 `hdc install -r` 安装本版）。

### 变更

- **升级内置 DSH 至 `@deepseek-ai/dsh@0.4.0-rc.1`**
  - 2026-12-27 核对 npm `@deepseek-ai/dsh`：`latest=0.3.0-rc.5`、`next=0.4.0-rc.1`（`distTags.next`，0.4 系列最新）；采用 `0.4.0-rc.1`。该版本与 `0.4.0-alpha.1` 一样声明 `node ^24.22.3 || >=26.13.1`，设备 libnode 26.13.0 保持现状并在模拟器实测通过；`sharp` 升级至 0.35.5，沿用 OHOS `openharmony-arm64` dlopen 补丁及 `node-addon-require-builtin` JS fallback。
  - 新 payload 为 43,283 个文件、110,753,200 字节：从 npm 包总 769 MB/668 包中裁剪 darwin 二进制、`sharp-wasm32`、`sherpa-onnx-darwin-arm64`、`libreoffice-kit-darwin-arm64` 与自包含 `@deepseek-ai/dsh` 包层；新增 `dsh-client-commands`、`dsh-client-input-trigger`、`dsh-session-search` 等包。保留 `dsh-web-app` 预设、`dsh-cua`、插件市场与 bridge。
  - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.0-rc.1`，`cordis.patch.yml` 版本声明同步；payload 更新后 `ensureUserFiles()` 按原 v2 种子哈希同步并保留 `.credentials.yaml`、用户配置与会话；旧 0.3.0 / 0.4.0-alpha.1 预设迁移逻辑继续生效。

- **DSH 核心启动白屏进度**
  - `resfile/node/bootstrap.js` 增加 `progress(step, detail)`，启动各阶段写入 `filesDir/.core-progress.json`（步骤 + 当前动作 + 时间戳）；覆盖读取/校验本地数据、解包 DSH 负载（含文件计数）、平台补丁与依赖探测、同步用户种子、复制随包插件、启动 Node Worker、加载 DSH 模块、等待服务就绪、已就绪、已停止/失败。
  - `Shell.ets` 在 dsh-ohos 页（`pane === 0`）核心启动完成前显示白底加载页，标题「DSH 核心正在启动」、步骤、当前动作与耗时，每 250ms 读取进度并在阶段变化时刷新；加载结束隐藏。切到 Agents/Terminal 不显示遮罩，AA WebView 在核心启动期间可立即使用；关闭核心仍显示「核心已关闭」。

- **画中画核心三态与状态卡优化**
  - `PipNote.ets` 加入核心状态 `core: 'starting' | 'running' | 'stopped'` 与「是否已在前台看过」标记：后台启动期间显示「DSH核心正在启动」（灰点 + 旋转）；核心就绪且此前未回到前台时显示「DSH核心已经启动」（绿点、静止）；核心被关闭显示「DSH核心已经关闭」（灰点、静止）；优先级：已关闭 > 正在启动 > 已启动 > 任务等待审批 > 新完成任务 > 运行中 > 空闲。回前台 `setPipForeground(true)` 清除「已启动」未读标记，下次回后台不再重复显示该态。
  - `PipCard.ets` 的 `fitText()` 按可用宽度动态缩小字号（228px → 最小 96px），修复「DSH处于空闲状态」等长文案被截断为 `DSH处于空闲…` 的问题；`Shell.ets` 在核心启动/就绪/关闭与后台切换时同步 `setCoreState()`。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- `Emulator -start "MatePad Pro 13" -bootMode coldboot` 连接后覆盖安装：旧数据（DSH 0.4.0-alpha.1、已升级 dshmarket 1.88.11、dsh-opencode-go 0.7.4 plugindeps）保留；`dsh.sh` 日志显示新 payload 解包 43,283 个文件（7,056 ms），`@deepseek-ai/dsh@0.4.0-rc.1` 的插件树加载成功，DSH Web UI 正常打开（预览版说明→开始使用），插件页「我的 / 发现」正常。
- `bm clean -n com.xiang.matepadshell -d` 清数据并重装：授予运行时权限后全新首次启动解包 43,283 个文件（7,423 ms）、进度页显示「读取并校验本地数据 / 解包内置 DSH 负载 43,283 个文件 / 初始化 DSH 插件与服务 / 启动 DSH 核心进程 / 加载 DSH 模块与服务 / DSH 已达成就绪」，约 1.6 秒后 WebView 加载会话。
- 启动白屏：后台启动时 hilog `pipCard` 显示「DSH核心正在启动」→「DSH核心已经启动」；截图 `shot-20261227-015700.jpeg` / `015704.jpeg` 文案完整无截断；回前台再退后台显示「DSH处于空闲状态」，长文案完整。
- 核心关闭：点侧栏核心开关后显示白底「核心已关闭」（`shot-20261227-015807.jpeg`），退后台花中画显示「DSH核心已经关闭」（`shot-20261227-015810.jpeg`）；重开核心后全局状态恢复并重新显示启动进度。
- 切到 Agents Anywhere（pane=1）不显示核心启动白屏，WebView 独立加载；初始 vs 测试截图保存在 `~/harmony-dev/artifacts/shot-20261227-*.jpeg`。

### 说明

- signed `dsh-ohos-v0.2.10-signed-debug.hap` 283,724,339 字节（sha256 `00fff89fcc12980ddd3a49cf4c441f637ff9f770bb3ed7581961cffafb02fe92`）；unsigned 281,942,442 字节（sha256 `c1c8ff9c0eb3c6284bd8055f33eb98147a4d64cad21a215124a22816c793111f`）。
- `update-manifest.json`（v0.2.9 → v0.2.10）：53,330 字节，386 块（342 块复用），复用 165,170,798 字节，网络 118,553,541 字节（约 113.06 MiB，44 个 Range 请求）；payload 整体更新导致复用率低于仅改代码的版本。
- 新 payload 资产 `dsh-payload-0.4.0-rc.1-ohos-arm64.tar.gz` 110,753,200 字节（sha256 `9fff8a34e35b0f0ce1b22196be9fe68b5811679c536c128db5d5d043c9fe9fab`）；新种子 `dsh-user-seed-v0.2.10.tar.gz` 4,659,776 字节（sha256 `0ef46db45a8db4c4928f722897853297149daf0f94c6745629039fad8b2d86cc`）；native-libs 重新打包 19,357,398 字节（sha256 `f956cb178b1d90716ec30cdd619ab4dbd5584533a8e62b0d3e61bfccf9fe5601`）；opencode 包沿用 0.7.4。
- Release 为 8 个资产（含 SHA256SUMS 701 字节，sha256 `af27429f5f518a771aa61674fbc9da3172c138b2a38ff46133bdb4da5a38f62b`）。

## v0.2.9（2026-12-24）

应用版本：`versionName: 0.2.9`，`versionCode: 1000010`（可从 `0.2.8 / 1000009` 及更早版本覆盖升级；旧版 v0.2.6/v0.2.7 因缺少远端校验，v0.2.8 会因上传损坏回退到约 85 KB/s 的 base64 通道，建议均首次用电脑 hdc 安装本版）。

### 变更

- **修复真机应用内更新写入损坏（`code:9568320 error: no signature file` 的根因）**
  - `HdcClient.pushFile()` 原先调用 `fs.readSync(fd, buf, { offset: 0, length: n })` 读取本地 HAP；真机上 `offset: 0` 每次从文件头重新读取，283,277,437 B 的上传变成 256 KiB 首块重复 1081 次（远端大小正确，SHA-256 变成 `0dbf462e1b444ef235a183a1af86237d1bee19dd5b7fc6c1751dbf88c0c1fe0f`）。v0.2.8 的远端 `sha256sum` 核对会发现不符并回退 base64（真机约 85 KB/s，需 50 多分钟）；v0.2.6/v0.2.7 无远端校验，损坏的 HAP 直接交给 `bm install`，才会报 `no signature file`。
  - 修复为顺序读取 `fs.readSync(fd, buf)`（不传绝对偏移，与其他哈希/文件读取一致）。真机 hdc 原生上传 283 MB 恢复为约 2.2 秒，远端 SHA-256 与本地一致；v0.2.8 的串行发帧、失败关闭通道、12 KiB base64 哨兵回退与 `bm install` 前的远端摘要核验全部保留。

### 真机验证（MatePad Mini MLR-AL00，OpenHarmony 7.0.0.130，API 26）

- v0.2.8（1000009）覆盖安装到原 v0.2.6 设备成功：旧会话「手机照片识别答题」、凭据与 14 个用户 bundle 保留，0.4.0 启动正常；3 个暂不兼容的用户插件（dshmarket 1.88.8、dsh-research-preset 1.4.0、dsh-opencode-go 0.7.4）按既有逻辑跳过。
- 从修复后的 v0.2.9 在设备内连接自定义源（update fixture mock v0.2.10/1000011）：开始写入后约 2 秒显示 42.3 MB / 270.2 MB（15%，123.0 MB/s），约 6 秒后 `bm install` 完成、应用自动退出，重启为 mock v0.2.10 后旧会话恢复；未再回退 base64。测完用 `hdc install -d -r` 装回正式 v0.2.9/1000010，数据保留。

### 说明

- signed `dsh-ohos-v0.2.9-signed-debug.hap` 283,277,498 字节（sha256 `155119c40290eadf36d747cc2ca2ed3945b1175a52d53769466579ef0254028d`）；unsigned 281,487,511 字节（sha256 `57838d7584d447183336886ae65efe52dce670da13ec80c055658789e8546a7c`）。
- 新增 `update-manifest.json`（v0.2.8 → v0.2.9）：510 块（463 块复用），复用 280,199,168 字节，网络 3,078,330 字节（约 2.94 MiB，47 个 Range 请求），清单 70,850 字节（sha256 `b5748285211ffd2300b56e33da7819ab5421443bfa2ad1400486e0f75afeb045`）。
- payload、用户种子、opencode 离线包沿用 v0.2.8；native-libs 内容相同，按 v0.2.9 重打包。Release 为 8 个资产（含 SHA256SUMS 700 字节，sha256 `c35d54343f087c62d06e02d60fc58049b786002e3e4b2cf35784ddb11b52970e`）。

## v0.2.8（2026-12-24）

应用版本：`versionName: 0.2.8`，`versionCode: 1000009`（可从 `0.2.7 / 1000008` 及更早版本覆盖升级）。

### 变更

- **修复真机应用内更新报 `error: no signature file`（code:9568320）**
  - 现象：真机 v0.2.6 应用内更新 v0.2.7 时，下载 100% 后安装阶段报 `安装失败: error: failed to install bundle. code:9568320 error: no signature file.`；本地 signed HAP 经 `hap-sign-tool` 验证签名正常，问题出在设备内上传的 `/data/local/tmp/dsh-ohos-update.hap` 可能被截断/写坏（HAP 签名块位于文件尾部，丢失即被判无签名），旧实现没有核对远端文件。
  - `HdcClient.pushFile()`：`WAKEUP`/`CHECK` 改为严格串行等待 `tcp.send` 完成；BEGIN 等待 8 秒；原生数据块上限从 448 KiB 降到 256 KiB（稳定缓冲仍 48 KiB）；所有失败分支统一发送 `CHANNEL_CLOSE`，避免残留 hdcd 任务。
  - `HdcClient.pushFileFallback()`：base64 回退块从 32 KiB 原始数据改为 12 KiB（约 16 KiB base64）；截断与分块写入命令追加 `&& echo __DSH_OK__ || echo __DSH_FAIL__` 哨兵，`exec` 通道正常关闭不再被误当作写入成功。
  - `UpdateManager.installLocalFile()`：原生或回退写入后经设备 `sha256sum` 核对远端 SHA-256，必须与本地更新包期望值一致才执行 `bm install -r -p`；不符立即停止并提示远端/期望摘要。下载完成与缓存命中路径都会传入 `expectedHash`。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- 环境：`Emulator -start "MatePad Pro 13" -bootMode coldboot` 冷启动 + 本地 mock hdcd（模拟器无真实 hdcd）；8192 B signed 测试目标。
- 原生链路：`WAKEUP→CHECK→BEGIN→DATA→FINISH` 上传后远端 SHA-256 与目标一致，界面显示安装完成。
- corrupt-native-64：mock 截断原生上传后远端 SHA-256 不符，自动回退 base64，重新校验一致后执行 `bm install` 并显示完成。
- reject-file：mock 拒绝原生文件通道，直接走带哨兵的 base64 回退，远端 SHA-256 一致并安装完成；每条写入命令、`sha256sum`、`bm install` 调用都在 mock 日志中确认。
- 最终 signed HAP 安装成功并启动，设置页显示 `dsh-ohos v0.2.8` / 当前版本 `v0.2.8`（`versionCode 1000009`）。

### 说明

- signed `dsh-ohos-v0.2.8-signed-debug.hap` 283,277,401 字节（sha256 `abdb3be7707bc9fa3ae2205531a698ca356deaf97d9e5b3a2904723b77ac405a`）；unsigned 281,487,575 字节（sha256 `bf11aafc52bfaaf620283954943f3dbdfcb48f3e9b57f80b9561a1d76e19cb5a`）。
- 新增 `update-manifest.json`（v0.2.7 → v0.2.8）：506 块，复用 280,117,248 字节，网络 3,160,153 字节（约 3.01 MiB，46 个 Range 请求），清单 70,312 字节。
- payload、用户种子、opencode 离线包沿用 v0.2.7；native-libs 内容相同，按 v0.2.8 重打包。Release 仍为 8 个资产。
- 真机若 v0.2.6/v0.2.7 应用内更新仍报 `9568320 no signature file`，请先用电脑 `hdc install -r`（或宿主桥）安装一次 signed v0.2.8，后续更新会先核对远端 SHA-256 再安装。

## v0.2.7（2026-12-24）

应用版本：`versionName: 0.2.7`，`versionCode: 1000008`（可从 `0.2.6 / 1000007` 及更早版本覆盖升级）。

### 变更

- **修复 DSH 0.4.0 下旧 0.3.0 预设导致的新建会话失败与输入框反复闪动**
  - 根因：从旧版升级的用户 `profiles/web/cordis.patch.yml` 保存了整份旧标准预设，其中仍引用 0.4.0 已移除的 workflow 插件行（如 `model-workflow-ptc` → `@deepseek-ai/dsh-workflow-ptc`、`tool-workflow` → `@deepseek-ai/dsh-tool-workflow`）、`workflowEngine` 隔离/注入与 `toolOrder` 项。0.4.0 挂载预设时将它们判为 `never started`，`agent-preset/invalid` 导致新建会话报错，输入框占位在默认文案与「会话不可用」之间反复切换。
  - `bootstrap.js` 新增 `stripRemovedLegacyPresetRows()`（由 `migrateLegacyPresetOverrides()` 调用）：按插件包名删除旧 workflow / Ralph 插件行（兼容 `workflow-ptc` / `model-workflow-ptc` 等不同历史 id），清理 `workflowEngine` 配置、`inject`/`isolate` 中的 `workflowEngine`、`toolOrder` 中的 `workflow`/`ralph`，删除变空的 `isolate`/`inject`/`toolOrder` 键，并清理仅覆盖已移除行的顶层条目；行式处理后幂等。
  - `REMOVED_PLUGINS` 增加 `@deepseek-ai/dsh-workflow-ptc`、`dsh-tool-workflow`、`dsh-client-ui-workflow-run`、`dsh-tool-ralph`、`dsh-experimental-ralph-bundle`、`dsh-workflow-worker-thread`：种子合并时过滤旧 profile `package.json` 的 `bundles` / `dependencies`，`ensurePlugins()` 删除 profile `node_modules` 与插件目录中的旧包。其余用户预设、模型设置与凭据保持不动。
- **自调试 `/debug` 支持只读内容**
  - `RpcServer.ets` 的 `GET /debug?cmd=<path>&read=1` 对 ≤2 MiB 的普通文件返回 `content`（仅 127.0.0.1:8787 回环），便于排查 `files/.dsh` 配置与日志；不带 `read=1` 时行为不变。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- 复现：用 0.3.0 标准预设生成旧 `cordis.patch.yml`（含 `model-workflow-ptc` / `tool-workflow` 行、`delegation` 组 `isolate: {workflowEngine: true}`、`toolOrder` 含 workflow/ralph），装入 v0.2.6 旧 seed 后新建会话弹出 `新建会话失败: agent-preset/invalid: model-workflow-ptc (@deepseek-ai/dsh-workflow-ptc): never started / tool-workflow (@deepseek-ai/dsh-tool-workflow): never started`，与用户视频一致。
- 修复：覆盖安装 v0.2.7 后启动日志依次显示 `migrate removed workflowEngine config`、`migrate removed legacy preset row model-workflow-ptc @deepseek-ai/dsh-workflow-ptc lines= 4`、`migrate removed legacy preset row tool-workflow @deepseek-ai/dsh-tool-workflow lines= 2`、`migrate removed empty isolate key`、`legacy profile config migrated fields= 4`；读取迁移后的设备 `cordis.patch.yml` 已无 workflow 残留，repro 中 `toolOrder` 自定义项保留 `read_file`。再次启动不再修改文件。
- 结果：新建会话成功进入「探索未至之境」，输入框占位「描述你想要构建的内容, / 调用指令, @ 文件或对话」稳定显示，不再出现「会话不可用」或报错 toast；间隔 5 秒截图输入框区域像素差均值 < 0.1/255（仅光标），日志无 `agent-preset` / `never started`。截图：`~/harmony-dev/artifacts/shot-20261224-104119.jpeg`（修复前报错）、`shot-20261224-104353.jpeg`（修复后稳定）。
- 构建：signed `dsh-ohos-v0.2.7-signed-debug.hap` 283,268,910 字节（sha256 `5010d9ad94e230ccbe0e8bdb547c109a9ddfec459e71bc8fbd16737b22f90115`）；unsigned 281,479,716 字节（sha256 `b37a3862c8d01970bbcb43d5792526770f1a98ab7337e75b93724e4bfbe3958b`）；`hdc install -r` 覆盖安装成功，设置面板显示 `dsh-ohos v0.2.7` / `当前版本 v0.2.7`。

### 说明

- 新增 `update-manifest.json`（v0.2.6 → v0.2.7）：508 块，复用 280,215,552 字节（461 块），网络 3,053,358 字节（约 2.91 MiB，47 个 Range 请求），清单 70,570 字节。
- payload、用户种子与 opencode 离线包沿用 v0.2.5/v0.2.6；native-libs 内容相同，按 v0.2.7 重打包。Release 仍为 8 个资产。

## v0.2.6（2026-12-24）

应用版本：`versionName: 0.2.6`，`versionCode: 1000007`（可从 `0.2.5 / 1000006` 及更早版本覆盖升级）。

### 变更

- **应用内更新支持资源比对与分块增量下载**
  - Release 新增 `update-manifest.json`：以 v0.2.5 已签名 HAP 为基准，把 v0.2.6 HAP 切成 500 个块（1 MiB 上限，最小 16 KiB 镜像块，块用 `from` 引用设备已安装 HAP 的偏移/长度，或用 Range 从 Release 下载）。
  - 下载前会读取设备内当前安装包 `/data/storage/el1/bundle/entry.hap`；与清单对应块 SHA-256 一致的字节直接复用，只对差异块发 HTTP Range 请求。后端不支持 Range（HTTP 200）或 Release 暂无清单时回退到 2 MiB Range 分块 / 整包下载。
  - v0.2.5 → v0.2.6 清单统计：500 块，复用 280,051,712 字节，网络下载 3,209,922 字节（约 3.06 MiB，46 个 Range 请求），清单 69,470 字节。
  - 新增 `tools/make-update-manifest.py` 生成清单；`tools/update-fixture/server.mjs` 支持 `MANIFEST_PATH` 与 Range 请求。
- **下载过程可停止、继续或删除**
  - 进度卡片新增「停止下载」「继续更新」「删除下载项」按钮：停止后保留已写入的 `.part` 文件和清单/进度断点；继续时从当前块断点续传；删除会清理 `.part` 并回到未开始状态。
  - 每次 Range 下载带重试（3 次）与 206 校验，全部完成后再做整包 SHA-256 校验并原子重命名。
- **更新包写入设备提速**
  - `HdcClient.pushFile()` 改用 hdc 原生文件协议：`CMD_KERNEL_WAKEUP_SLAVETASK(12)` → `CMD_FILE_CHECK(3001)` → `CMD_FILE_BEGIN(3002)` → `CMD_FILE_DATA(3003)`（每帧 64 字节 `TransferPayload` 前缀 + 最多 448 KiB 原始数据）→ `CMD_FILE_FINISH(3004)`；取代原来每条 shell 命令只写 36 KiB base64 的方案。
  - 原生协议失败（无 hdcd、超时、拒绝等）自动回退到 base64 分块（每 32 KiB 一条 `printf | base64 -d`），写入 `/data/local/tmp/dsh-ohos-update.hap`，再执行 `bm install -r -p`。
- **设置界面修正**
  - 右上角关闭按钮改为 X 图标（`sys.symbol.xmark`），并且不再在安装/下载期间禁用，任何状态都能关闭设置面板。
  - 左下角「设置 / 浮窗 / 核心」选中态统一为蓝色；核心开关 `⏻` 图标水平垂直居中；删除「浮窗」下方的小圆点（保留开关本身变色与「核心」运行状态点）。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- signed HAP `dsh-ohos-v0.2.6-signed-debug.hap` 283,261,634 字节（sha256 `82c074f9c0a2dcde5660993004da753d496b5617656eedb1a117d2b29e7ff33e`）；unsigned 281,470,868 字节（sha256 `296485fb58f2b3e71d6fec2159a990b73069a98482227a213692402a3d37ebfe`）。`hdc install -r` 覆盖安装成功，`bm dump` 显示 `versionCode 1000007 / versionName 0.2.6`。
- 设置页：X 关闭按钮、蓝色底栏选中态、核心居中图标、浮窗开关无小点显示正常；下载/暂停/继续/删除按钮在进度卡片中正确出现并生效。
- 增量更新（限速夹具，mock v0.2.7）：500 块中复用设备内块 267.7 MiB，实际下载 2.4 MiB（48 个 Range 请求）；期间多次停止→继续（`.part` 持续增长、显示已暂停/暂停进度），停止→删除清理 `.part` 并显示「已删除下载项」；最终整包 SHA-256 校验一致并进入安装阶段。
- 设备内传输：模拟器无 `hdcd`，用本地 mock hdcd 验证原生 `pushFile`（WAKEUP→CHECK→BEGIN→DATA→FINISH，2048 字节假目标，上传 SHA-256 与目标一致，随后 `bm install -r -p` 应答）；以 `--reject-file` 验证自动回退 base64 写入同样成功。真机 `hdcd` 原生文件协议待真机回归。
- 原生构建：`hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon` BUILD SUCCESSFUL；仅 `getContext` 弃用与 sourceMapsPath 警告。

### 说明

- payload、用户种子、native-libs 内容与 v0.2.5 相同（native-libs 仅按 v0.2.6 改名重发）；opencode-go 离线包沿用 v0.2.4。
- Release 资产从 7 个增至 8 个（新增 `update-manifest.json`）。设备端必须是 v0.2.6 才能消费清单；v0.2.5 旧更新器仍能正常识别 signed HAP 并升级。
- 模拟器中的测试更新文件和 mock 进程均已清理；`update-fixture` / mock HAP 不提交、不发布。

## v0.2.5（2026-12-24）

应用版本：`versionName: 0.2.5`，`versionCode: 1000006`（可从 `0.2.4 / 1000005` 及更早版本覆盖升级）。

### 变更

- **内置 DSH 升级到 `@deepseek-ai/dsh@0.4.0-alpha.1`**
  - 重新生成 OHOS payload：`dsh-payload-0.4.0-alpha.1-ohos-arm64.tar.gz`（110,316,398 字节，42,889 个文件）；保留原有 `sharp`/`libvips` OHOS dlopen 补丁、`node-addon-require-builtin` JS fallback、`node-addon-system` flock 补丁等；继续裁掉 macOS/Windows 专用二进制及多余的 `@deepseek-ai/dsh` 包层。
  - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.0-alpha.1`（与 `0.3.0-rc.4` 并列），种子 `cordis.patch.yml` 版本声明同步更新。
  - 修复 `dsh-session-persistence-jsonl` 在 0.4.0 中 `node:fs/promises` 导入新增 `rename` 导致 `link → copy` 补丁失配：`patchSessionLink()` 改为根据实际导入符号动态生成 shim，仍幂等。
- **设置新增「启动默认」**
  - 新增 `entry/src/main/ets/agent/LaunchDefaults.ets`：设置面板的「默认开启浮窗」「默认开启 dsh 核心」相互独立，写入 `files/.pip_default` / `files/.core_default`（缺失时默认开启；浮窗回退读取旧 `.pip_enabled`），下次打开应用生效。
  - 侧栏「浮窗」「核心」开关改为只控制当前会话，不再写回启动默认值；核心默认关闭时显示「核心已关闭 / 点击左侧「核心」开关即可启动」，会话内点击侧栏核心可在未启动 runtime 时手动拉起。
- **设置入口图标扁平化**
  - 左下角设置入口由 emoji 齿轮改为 `SymbolGlyph($r('sys.symbol.gearshape'))` 的 44×44 扁平圆角图标，激活/未激活配色与其他侧栏入口一致。

### 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）

- 构建：signed `entry-default-signed.hap` 283,164,010 B；unsigned `entry-default-unsigned.hap` 281,384,170 B。`hdc install -r` 覆盖安装成功，`bm dump` 显示 `versionCode 1000006 / versionName 0.2.5`。
- 冷启动日志：`bootstrap start v26.13.0`、解包 42,889 个文件、`sharp probe loaded {"vips":"8.18.7","sharp":"0.35.5"}`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`runCli settled`；DSH UI 正常加载，设置面板显示 `dsh-ohos v0.2.5`。
- 启动默认实测：设置中关闭两项 → 重启后侧栏「浮窗 关 / 核心 关」、页面「核心已关闭」、`node.log` 无新增；会话内手动开核心与浮窗正常加载，重启又恢复为默认关闭；设置中恢复开启 → 重启后「浮窗 开 / 核心 开」且核心自动启动。
- 插件页（含「发现」tab）、更新检测（当前 v0.2.5）与扁平设置图标显示正常；hilog 仅见模拟器 Chromium Skia `version '450' is not supported` 噪声。

### 说明

- payload 与用户种子内容更新；`dsh-native-libs-v0.2.5-arm64.tar.gz` 内容与 v0.2.4 相同（仅改名）；`dsh-opencode-go-0.7.4-ohos-bundle.tgz` 沿用 v0.2.4 资产。
- `0.4.0-alpha.1` 为上游预览版，首次启动会显示 DSH 的「预览版说明」弹窗。

## v0.2.4（2026-12-23）

应用版本：`versionName: 0.2.4`，`versionCode: 1000005`（可从 `0.2.3 / 1000004` 及更早版本覆盖升级）。

### 变更

- **允许用户安装模型插件**：`bootstrap.js` 的 `REMOVED_PLUGINS` 改为空（不再在启动时清理 `dsh-opencode-go`、也不再从 profile bundles 中过滤它），用户可以通过插件管理器自行安装/卸载 `dsh-opencode-go` 等模型插件，重启后保持启用。
- **支持携带依赖的插件包**：`execa-ohos.js` 的依赖检查现在同时查找 profile `node_modules` 和 tarball 自带的 `node_modules`；因此可以把官方 npm 包连同依赖打成一个离线 tarball 安装，无需递归 npm 解析，也无需修改包声明的依赖。
- **保留 DSH 0.3.0 旧配置迁移**：`imageMaxBytes`、旧 provider、旧 preset 中 `tool-office` / `tool-executor-ptc` 的迁移继续幂等执行；已迁移到 `deepseek-official` 的配置不受影响。

### 真机验证（MatePad Mini）

- 安装 `dsh-opencode-go@0.7.4`（随包附带 `undici` / `@opencode/ai` / `@silvia-odwyer/photon-node` 等直接与传递依赖的离线 tarball）返回 `stage: enable, application: applied`；`pluginManager/listPlugins` 显示 `include:opencode-go`（`dsh-opencode-go`）enabled、fiberPhase `active`，并且重启后仍保持。
- 设置命名空间新增 `opencode-go`。
- 设置层将 DeepSeek 官方模型显示名改为 `DeepSeek-V4.1-Flash-1214`；`llm-pi-ai.providers` 清理了 `baidu-qianfan`、`opencode-go`，仅保留本地 `strata-iq3s-win`。修改在应用重启后保持。

### 说明

- 本轮未改动 payload 与用户种子内容；payload、native libs、seed 沿用 v0.2.0–v0.2.3 内容。v0.2.3 的资产已包含在本版中。
- 附带资产 `dsh-opencode-go-0.7.4-ohos-bundle.tgz` 为 Shell 外部安装用离线包；不需要 API Key 以外的额外配置。

## v0.2.3（2026-12-23）

应用版本：`versionName: 0.2.3`，`versionCode: 1000004`（可从 `0.2.2 / 1000003`、`0.2.1 / 1000002`、`0.2.0 / 1000001` 或旧 `1.0.0 / 1000000` 覆盖升级）。

### 修复

- **DSH 0.3.0 旧用户配置自动迁移**
  - `llm-deepseek.imageMaxBytes` → `imageTargetBytes`（否则 `llm-deepseek` 启动报错并 disabled）；
  - `agent-default-model` 中已移除的 `provider: dsh-opencode-go` → `deepseek-official`，`model: deepseek-v4.1-flash` → `deepseek-flash`；
  - 旧 `preset-standard` / `preset-ptc` 中已移除的 `@deepseek-ai/dsh-tool-office` → `tool-document`，`@deepseek-ai/dsh-tool-executor-ptc` → `tool-registry-ptc`，并为 `preset-standard` 补齐 `tool-cordis`。
  - 迁移只在 `bootstrap.js` 启动时对用户 `cordis.patch.yml` 做幂等改写；原有凭据、bundles、dependencies、其他用户配置保留。
- **修复新建对话失败与旧会话不可用**
  - 旧 preset 引用 `tool-office` 会导致 `session/create` 报 `agent-preset/invalid: tool-office (@deepseek-ai/dsh-tool-office): never started`；迁移后新会话可正常创建，旧会话可重新选择 `deepseek-official/deepseek-flash` 恢复。
- **插件安装 shim 允许复用已有直接依赖**
  - `execa-ohos.js` 解析 tarball / registry 包时，若 `dependencies` 中的直接依赖已存在于 profile `node_modules`，不再拒绝安装；只有缺失依赖才报错。使 `dshmarket@1.88.8`（undici、js-yaml）可在平板内直接安装。

### 兼容性升级（在 MatePad Mini 上执行并验证）

- `dshmarket` 1.85.1 → **1.88.8**（修复对 DSH 0.3.0-rc.4 的 peer 兼容，恢复插件市场 UI）
- `dsh-purge-community` 1.7.25 → **1.8.22**（从 GitHub tag tarball 安装）
- `dsh-research-preset` 1.0.0 → **1.4.0**（修复 research 预设中旧 `tool-office` 引用）
- `dsh-whale-widget` 0.4.2 → **0.4.3**
- `dsh-codex-effort-slider` 1.1.9 → **2.0.6**
- `dsh-auto-continue` 0.1.0 → **0.4.7**
- `@agents-anywhere/dsh-bridge-next` 2.1.0 已是最新，暂无兼容 0.3.0 的新版本；`billion-context` 0.1.219 已是最新。

### 验证

- 平板 MatePad Mini（OpenHarmony 7.0.0.130 / DSH 0.3.0-rc.4）：
  - 启动日志 `legacy profile config migrated fields= 7`，无 `llm-deepseek` 失败、无 `dshmarket` skipped；`listPlugins` 256 项，所有启用插件 active、无失败项。
  - 旧会话 provider 迁移后 `deepseek-official/deepseek-flash` 可用；两个 research 会话在升级 preset 后可恢复（`agentAvailable: true`）；`session/create` 成功；UI 新会话可输入，模型显示 `DeepSeek-V4.1-Flash-1017 Max`。
  - `dshmarket 1.88.8` 安装返回 `stage: enable, application: applied`；`include:dsh-market` active。
- 说明：本轮未在模拟器重新回归 v0.2.2 的更新进度 UI；上一版 v0.2.2 已在模拟器完成下载进度验证。

### 说明

- 本轮未改动 payload 与用户种子内容；payload、native libs、seed 资产沿用 v0.2.0–v0.2.2 内容，并以 v0.2.3 名称重新发布以保持脚本一致。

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
