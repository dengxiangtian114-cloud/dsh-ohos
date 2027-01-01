# dsh-ohos

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)
[![Release](https://img.shields.io/badge/release-v0.2.14-blue.svg)](https://github.com/dengxiangtian114-cloud/dsh-ohos/releases/tag/v0.2.14)

> 接手开发/发版请先读 [HANDOVER.md](HANDOVER.md)（现状、架构、构建签名、发布流程、设备实测、已知限制与待办）。

把 [DeepSeek Harness (dsh)](https://github.com/deepseek-ai/dsh) 装进 HarmonyOS / OpenHarmony 设备的 ArkTS 外壳：
应用内嵌 libnode 运行 `dsh web`，用 ArkWeb 呈现界面，并提供 Agents Anywhere 面板、终端、设备内自调试（8787）、后台画中画状态浮窗，以及设置页里的手动应用更新。

- **应用版本**：当前源码树 v0.2.14（`versionName: 0.2.14`，`versionCode: 1000016`，可从 v0.2.13/1000015 及更早版本覆盖升级）
- **内置 dsh**：`@deepseek-ai/dsh@0.4.1-alpha.2`（随 Release 的 payload 包提供；alpha 预发布分支）
- **目标系统**：HarmonyOS / OpenHarmony API 26（arm64）。外壳已在 `OpenHarmony 7.0.0.130` 平板与 `OpenHarmony 7.0.0.111` 手机上运行；v0.2.0 在 HarmonyOS 7.0.1 模拟器与 MatePad Mini 真机完成验证，v0.2.1、v0.2.2 在 HarmonyOS 7.0.1 模拟器完成回归；v0.2.3、v0.2.4 在 MatePad Mini 真机完成 DSH 0.3.0 旧配置迁移、插件升级与模型插件安装验证；v0.2.5 在 HarmonyOS 7.0.1 模拟器（API 26）完成 DSH 0.4.0-alpha.1 升级与设置「启动默认」开关验证；v0.2.6 在模拟器完成增量更新（资源比对/分块下载/停止继续删除）、原生 hdc 文件写入与设置界面修复验证；v0.2.7 在模拟器完成旧 0.3.0 预设迁移、新建会话恢复与输入框稳定性验证；v0.2.8 在模拟器完成真机更新报错（`code:9568320 no signature file`）对应的写入加固验证（串行原生文件帧、带哨兵的 base64 回退、远端 SHA-256 核对后再 `bm install`）；v0.2.9 在 MatePad Mini 真机定位并修复 `fs.readSync` 偏移导致的上传损坏（283 MB 原生上传约 2.2 秒、远端 SHA-256 一致），完成 v0.2.8 覆盖安装、旧会话恢复与自定义源 mock 更新 E2E 验证；v0.2.10 在 HarmonyOS 7.0.1 模拟器（API 26）完成内置 DSH 0.4.0-rc.1 升级、全新数据解包、启动进度白屏、后台画中画核心三态及核心关闭三态验证；v0.2.11 在 HarmonyOS 7.0.1 模拟器（API 26）完成内置 DSH 0.4.0-rc.2 覆盖升级、全新数据启动、设置版本与插件加载验证；v0.2.12 在 HarmonyOS 7.0.1 模拟器（API 26）完成内置 DSH 0.4.1-alpha.1 覆盖升级、全新数据启动与运行时补丁验证（见下方更新内容）。v0.2.13 在 HarmonyOS 7.0.1 模拟器（API 26）完成覆盖安装与 PTC 运行时补丁验证，并在 host Node 26 上以真实 NodePtcRuntime 验证 PTC 工作线程执行与状态保留。v0.2.14 在 HarmonyOS 7.0.1 模拟器（API 26）与 MatePad Mini 真机（OpenHarmony 7.0.0.130，API 26）完成内置 DSH 0.4.1-alpha.2 覆盖安装，并用真实模型验证图片搜索、以图搜图、文本搜索 + web_fetch 与多查询 web_search（见下方更新内容）。
- **应用包名**：`com.xiang.matepadshell`（可在 `AppScope/app.json5` 修改）
- **许可证**：MIT + No Claude License (MITNC-1.0)，见 [LICENSE](LICENSE)

> **通用版不含任何 API Key、模型服务账号或 Agents Anywhere 账号密码。**
> 首次启动后在 DSH 界面中填入自己的 DeepSeek API Key；Agents Anywhere 登录在 Agents 页面手动完成。
> 模型默认走 DeepSeek 官方 provider（`deepseek-official` / `deepseek-flash`）；`dsh-opencode-go` 等第三方模型插件由用户按需安装，不计入种子。

## v0.1.0 实测记录（2026-12-22）

在 macOS 上用 DevEco Studio 自带模拟器（HarmonyOS 7.0.1，API 26，arm64）全新安装、全新数据目录验证：

1. **冷启动**：解包 payload（42,620 个文件）、加载 libnode 26.13.0、`sharp` 探测成功（`vips 8.18.7 / sharp 0.35.5`）、`flock`/`link`/附件/ArkWeb resource URL/require-builtin 垫片全部生效，`dsh web` 监听 3081，`runCli settled`；无 `credentials-local`、`llm-deepseek` 等启动错误。
2. **Web UI**：外部 Chrome 经端口转发打开 `http://127.0.0.1:3081`，完成预览提示→选择工作区（应用沙箱 `tmp`）→填写 DeepSeek API Key。
3. **模型调用**：`DeepSeek-V4.1-Flash`（`deepseek-flash`）可列出并对话；提示“请只回复 OK”，1 秒返回 `OK`。
4. **文件工具**：提示用 `write` 创建 `emu_probe.txt`、再用 `apply_patch`（`*** Delete File:`）删除；工具调用与回复 `DONE` 均正常（DSH 0.3.0 默认开启 `apply_patch`）。
5. **已知限制**：应用沙箱禁止 `exec`，DSH 内置 `bash` 工具不可用；需要命令时使用应用内 Terminal 或 8787 自调试通道。

> 上游 dsh 本身支持 Linux / macOS / Windows 的 Node 环境；本项目交付的是 HarmonyOS 客户端，以上为实际测试范围。

## v0.2.14 更新内容（2027-01-01）

1. **内置 DSH 升级到 `@deepseek-ai/dsh@0.4.1-alpha.2`**
   - npm `dist-tags` 核对 `alpha=0.4.1-alpha.2`（2027-01-01 发布）；重新生成 OHOS payload：`dsh-payload-0.4.1-alpha.2-ohos-arm64.tar.gz`（111,613,842 字节，解包 43,635 个文件，tar 条目 48,765）。沿用上版裁剪规则（移除 `@deepseek-ai/dsh` 自身包层、darwin 大二进制、`sharp-wasm32` 等）与全部 OHOS 运行时补丁；alpha.2 新增 `@deepseek-ai/dsh-file-lock` 等包，其余依赖版本同步升级。用户种子 `profiles/web/compatibility.json` 增加 `0.4.1-alpha.2`（保留 `0.3.0-rc.4` / `0.4.0-alpha.1` / `0.4.0-rc.1` / `0.4.0-rc.2` / `0.4.1-alpha.1` / `0.4.1-alpha.2`），`cordis.patch.yml` 注释同步；用户 `.dsh` 数据、凭据、会话与用户插件仍按 v2 合并逻辑保留。
   - 上游 alpha.2 的 Node engines 仍为 `^24.22.3 || >=26.13.1`，本外壳沿用 libnode 26.13.0；模拟器覆盖安装后 `node.log` 记录 `extracting payload ... mark= v2-111613842 prev= v2-111180768`、`extracted files 43635 in 19058 ms`、`user files synced 4006`、`ptc runtime parent patch applied`、`ptc runtime worker patch applied`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`。
2. **真实模型验证搜索功能（HarmonyOS 7.0.1 模拟器 + MatePad Mini 真机，API 26，智能体模式）**
   - **图片搜索（text_to_image）**：对模型说 `Use web_search with type image and query red panda...`，工具调用显示「网页搜索 · red panda」，返回带缩略图的结果并给出 3 个图片 URL，模型回复 “Image search works”；截图 `shot-20270101-190643.jpeg`。注意 alpha.2 的 `web_search` schema 为 `queries` 数组 + `type`（`web` / `image`），没有 `maxResults` 参数（模型误传会被忽略）；结果上限由 profile 的 `searchMaxResults` 控制。
   - **文本搜索 + 网页读取**：`web_search`（type web，查询 DeepSeek V4.1 release notes）后对返回 URL 执行 `web_fetch`，正确读取官方 `api-docs.deepseek.com` 页面并回复标题 “DeepSeek-V4.1-Flash-1214: More Autonomy, Less Effort”；截图 `shot-20270101-190757.jpeg`。
   - **以图搜图（image_to_image）**：`web_search` 的 `image.source` 传入图片 URL 后返回 2 个相关图片 URL，模型确认 “Reverse image search works”；截图 `shot-20270101-190937.jpeg`。第一次使用 `faunafocus.files.wordpress.com` 的图片 URL 失败：该 URL 跨源 301 到 `faunafocus.com`，DSH 的 `web_fetch` 不自动跟随跨源重定向，DeepSeek API 返回 `HTTP 400: unable to fetch image from 'image.url'`；改用无重定向的直达静态图 URL 后成功。这是上游 web_fetch/搜索 API 对可访问 URL 的要求，不是 OHOS 运行时缺陷。
   - **多查询 web_search**：在同一个 `queries` 数组里传入 “DeepSeek V4.1 release notes” 与 “DeepSeek API pricing”，工具一次调用返回两组官方来源标题；截图 `shot-20270101-191035.jpeg`。
   - **最终发布包复测**：重新在模拟器安装正式 signed v0.2.14 后，再做一次图片搜索（snowy owl），界面显示缩略图组并回复 “Final build image search works.” 与图片链接；截图 `shot-20270101-191614.jpeg`。运行日志（`/tmp/emu-after-search-log.json`）中只有 GL shader / Skia 警告，没有搜索调用错误。
   - **MatePad Mini 真机复测（2027-01-01 20:20，OpenHarmony 7.0.0.130，API 26）**：通过电脑 `hdc install -r` 覆盖安装正式 signed v0.2.14（versionCode 1000016）成功，旧会话、凭据与 14 个 bundle 保留；在新建会话（默认「智能体模式」、DeepSeek-V4.1-Flash-1214 Max）中实测图片搜索（`red panda`，3 个图片 URL）、文本搜索 + `web_fetch`（`https://api-docs.deepseek.com/` HTTP 200）、以图搜图（直达 `toiimg.com` 图片 URL 返回所属报道页）与多查询 `web_search`（两条 `queries` 合并去重返回 10 条）全部成功（`shot-20270101-202346/202505/202751/202936.jpeg`）；`node.log` 记录 `user credentials preserved`、`user package merged bundles= 14 deps= 7`、`plugins installed 3 bundles added 0 total 14`、`core worker thread 1 up v26.13.0`、`runCli settled`。
3. **构建与清单**
   - signed `dsh-ohos-v0.2.14-signed-debug.hap` 284,592,771 字节（sha256 `d71c5f715da17e1c8cab1f51c5d33cd54f4b5e178b797d97b3eeb53da0c0cc1f`，84 个 zip 条目）；unsigned 282,809,520 字节（sha256 `f06c31887f988369341b0506a56616c12feb44cdfbef0bfdb5132c976aa4980c`）。
   - `update-manifest.json`（v0.2.13 → v0.2.14）：58,406 字节，427 块（354 块带 `from` 复用，73 个差异块），复用 165,822,464 字节，网络下载 118,770,307 字节（约 113.27 MiB，73 个 Range 请求，单次上限 4 MiB），manifest sha256 `926541f74366d6bb20f6c77038f17981dc5435ba250cf400718a640723f18613`。因内置 DSH payload 整体升级（压缩包重建），本版需重新下载大部分 payload，网络量明显高于 v0.2.13 的仅应用补丁升级。
   - 资产：payload 见上（sha256 `06725ee26bc894019648326bd44ff894b408090fe26cbc633dfc182c27616353`）；native-libs `dsh-native-libs-v0.2.14-arm64.tar.gz`（19,357,398 字节，sha256 `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d`，内容同 v0.2.4–v0.2.13）；种子 `dsh-user-seed-v0.2.14.tar.gz`（4,659,715 字节，sha256 `5f7299973ad3b5fbc52ebb7bc44e5275dfbddf735f6b332dbcbe7b5503ad4500`）；SHA256SUMS 704 字节（sha256 `20e463cc569a3f482472723603333b91e1cd1e764efd6018c85bb00ea1450929`）。

## v0.2.13 更新内容（2026-12-31）

1. **修复 DSH 0.4.1-alpha.1 默认「智能体模式」PTC 工具全部不可用**
   - 现象：MatePad Mini 升级 v0.2.12 后，DSH 会话的工具调用均报 `worker-exit: subprocess-local: command "/system/bin/appspawn" is not an executable file`，默认「智能体模式」里的 `run_code` 以及绑定在其中的 web search、web fetch、bash 等工具全部失效。
   - 根因：DSH 0.4.1-alpha.1 的默认「智能体模式」映射到 `ptc` preset，`@deepseek-ai/dsh-ptc-runtime-node` 启动私有 Node worker 时默认取 `process.execPath`；鸿蒙 libnode 的 `process.execPath` 为 `/system/bin/appspawn`。应用沙箱不能执行 appspawn（`spawnSync('/system/bin/sh')` 同样报 EACCES），PTC worker 因此无法启动。
   - 修复：`entry/src/main/resources/resfile/node/bootstrap.js` 新增幂等的 `patchPtcRuntimeOhos()`。在 `DSH_OHOS_PTC_WORKER=1` 时，父进程用 `node:worker_threads` 的 `Worker` 启动 PTC `process.js`，以 `parentPort`/`postMessage` 传输私有控制流、stdout/stderr 与退出状态；worker 内用本地目录状态覆盖 `process.chdir`/`process.cwd`（worker_threads 不支持原生 chdir）。`runCore()` 设置 `DSH_OHOS_PTC_WORKER=1`，不再依赖子进程或可执行文件；第三方 payload 无需修改。
   - 验证：host Node 26 下用真实 `NodePtcRuntime` 与 `DSH_OHOS_PTC_WORKER=1` 执行 `inspect("hello-from-ohos-ptc", 2 + 3)`，输出 `hello-from-ohos-ptc 5`；用 `stateOwner` 连续两次运行验证 `globalThis.keep` 保留（`retained 42`），binding 调用与 `release` 正常。HarmonyOS 7.0.1 模拟器（API 26）覆盖安装 v0.2.13/1000015 后，`node.log` 记录 `ptc runtime parent patch applied`、`ptc runtime worker patch applied`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，设置页显示 `dsh-ohos v0.2.13` / 当前版本 `v0.2.13`（`shot-20261231-142839.jpeg`）。
2. **构建与清单**
   - signed `dsh-ohos-v0.2.13-signed-debug.hap` 284,158,553 字节（sha256 `2494c4617ca6701ee16e0ea9ca19ed5db91fc29f3e3646ad1622e7a7ad7cbdfc`）；unsigned 282,376,507 字节（sha256 `3adab156459833840b2d55bf65a98476eaafdc3679c5e229bd7cb807d0d61ea7`）。
   - `update-manifest.json`（v0.2.12 → v0.2.13）：72,878 字节，525 块（477 块带 `from` 复用），复用 281,638,274 字节，网络下载 2,520,279 字节（约 2.40 MiB，48 个 Range 请求，单次上限 4 MiB），manifest sha256 `e52e1b8b5b1d8c1d34e5f0117844620e8819dfcee2c2f2b1e173393538ea7635`。
   - 资产：payload 沿用 `dsh-payload-0.4.1-alpha.1-ohos-arm64.tar.gz`（111,180,768 字节，sha256 `1d6f989de8529422d6ff924f850eaef1e296aa7ba8209c0de61e641d45b779d2`）；native-libs `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d`（19,357,398 字节，改名重打包）；种子 `b8b4994c3ece5af83cc18b8a4bbda7a56cb9c70ad7e777a91552bd065f469585`（4,659,776 字节）；SHA256SUMS `7ba87951d42e41191b62d884f7cfc79e8db8dd660cce2312bb023ef162a0fb57`（704 字节）。

## v0.2.12 更新内容（2026-12-29）

1. **内置 DSH 升级到 `@deepseek-ai/dsh@0.4.1-alpha.1`**
   - npm `dist-tags` 核对 `alpha=0.4.1-alpha.1`，按用户指定采用该预发布版本；重新生成 OHOS payload：`dsh-payload-0.4.1-alpha.1-ohos-arm64.tar.gz`（111,180,768 字节，43,501 个文件，tar 条目 48,614）；裁剪规则不变（移除 `@deepseek-ai/dsh` 自身包层、darwin 平台大二进制与 `sharp-wasm32` / `sherpa-onnx-darwin-arm64`），新增 `@deepseek-ai/dsh-deepseek-account-notifications`、`dsh-shell-local`、`dsh-tool-cua` 等包；`@deepseek-ai/*` 核心包及 cordis 系列依赖均升级到对应的 `*-alpha.1` 版本。
   - `sharp` 0.35.5 与 `node-addon-require-builtin` 0.1.10 未变，继续沿用 OHOS `openharmony-arm64` dlopen 补丁与 `--expose-internals` JS fallback；其余 6 个运行时补丁锚点在 alpha.1 payload 上全部命中并成功应用。
   - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.1-alpha.1`（保留 `0.3.0-rc.4` / `0.4.0-alpha.1` / `0.4.0-rc.1` / `0.4.0-rc.2`），`cordis.patch.yml` 注释同步；用户 `.dsh` 数据、凭据、会话与用户插件仍按 v2 合并逻辑保留。
   - 上游 0.4.1-alpha.1 仍声明 Node `^24.22.3 || >=26.13.1`，本外壳沿用 libnode 26.13.0；该版本属于 0.4.1 的 alpha 预发布分支。
2. **模拟器验证（HarmonyOS 7.0.1 模拟器，API 26，arm64）**
   - 覆盖升级：在已装 v0.2.11/1000013 的模拟器覆盖安装 v0.2.12/1000014；`node.log` 记录 `extracting payload ... mark= v2-111180768 prev= v2-110755968`、`extracted files 43501 in 6363 ms`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`；8 个运行时补丁（flock、cua、plugin-manager、title cache/fallback、resource protocol、link、attachment）全部 applied；Web UI 正常打开，插件页正常（`shot-20261229-222337.jpeg`），设置页显示 `dsh-ohos v0.2.12` / 当前版本 `v0.2.12`（`shot-20261229-222341.jpeg`）。
   - 全新数据：`bm clean -n com.xiang.matepadshell -d` 后启动，`extracting payload ... prev= `、`extracted files 43501 in 6722 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无插件 skip（`shot-20261229-222419.jpeg`）。
   - `bm dump` 确认 applicationInfo `versionCode 1000014` / `versionName 0.2.12`；payload 内 `@deepseek-ai/dsh/package.json` 版本为 `0.4.1-alpha.1`。
3. **构建与清单**
   - signed `dsh-ohos-v0.2.12-signed-debug.hap` 284,154,395 字节（sha256 `62cfbcbbff56b79fec4a45a7dd5a38749ec7b9211d908c56b5bdd64389b7eff9`）；unsigned 282,370,010 字节（sha256 `e4e33e429d2f34f8dfb981c4427d5355e9921649c8a82b2edb7cee0a15a1f8f2`）。
   - `update-manifest.json`（v0.2.11 → v0.2.12）：58,580 字节，428 块（355 块复用），复用 165,817,764 字节，网络下载 118,336,631 字节（约 112.85 MiB，73 个 Range 请求，单次上限 4 MiB），manifest sha256 `e6c1a91fb9782e56b9bb5b190677f0ac266bdddf7f5576dabf2cedee7f1adb07`。
   - 资产：payload `1d6f989de8529422d6ff924f850eaef1e296aa7ba8209c0de61e641d45b779d2`；种子 `b8b4994c3ece5af83cc18b8a4bbda7a56cb9c70ad7e777a91552bd065f469585`（4,659,776 字节）；native-libs `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d`（19,357,398 字节，重打包）；SHA256SUMS `d7d8774ae7b974f85741e0a671ab0167e95da7fec82caed7810585a12452ff20`（704 字节）。

## v0.2.11 更新内容（2026-12-29）

1. **内置 DSH 升级到 `@deepseek-ai/dsh@0.4.0-rc.2`**
   - 重新生成 OHOS payload：`dsh-payload-0.4.0-rc.2-ohos-arm64.tar.gz`（110,755,968 字节，43,291 个文件，tar 条目 48,370）；沿用 sharp/libvips 的 OHOS dlopen 补丁、`node-addon-require-builtin` JS fallback、`node-addon-system` flock 补丁等，并继续裁掉 macOS/Windows 专用二进制及多余的 `@deepseek-ai/dsh` 包层；随包 `@deepseek-ai/dsh-web-app`、cua、plugin-manager 等均为 0.4.0-rc.2。
   - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.0-rc.2`（与 `0.3.0-rc.4`、`0.4.0-alpha.1`、`0.4.0-rc.1` 并列），`cordis.patch.yml` 注释同步；用户 `.dsh` 数据、凭据、会话与用户插件仍按 v2 合并逻辑保留（插件兼容范围仍按 manifest engines 检查）。
   - 上游 0.4.0-rc.2 的 npm `engines` 仍为 Node `^24.22.3 || >=26.13.1`，本外壳继续使用 libnode 26.13.0；模拟器实测 core、内置插件、Web UI、插件页与设置页正常。
2. **模拟器验证（HarmonyOS 7.0.1 模拟器，API 26，arm64）**
   - 覆盖升级：从已安装 v0.2.10/1000012（含用户安装的 dsh-research-preset 1.5.0、dsh-opencode-go 0.7.12、dsh-purge-community 1.9.2）覆盖安装 v0.2.11 后，`node.log` 记录 `extracting payload ... mark= v2-110755968`、`extracted files 43291 in 7724 ms`、`user files synced 4006`、`plugins installed 3 bundles added 0 total 9`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无 `skipping profile bundle`；Web UI 正常，插件页显示三个用户插件，设置页显示 `dsh-ohos v0.2.11` / 当前版本 `v0.2.11`（`shot-20261229-205757.jpeg`）。Purge 状态页显示当前 DSH `0.4.0-rc.2`（其 1.9.2 对 rc.2 标为「未验证版本」，提示可更新到 1.9.7，但插件已加载并保持可用；`shot-20261229-205551.jpeg`）。
   - 全新数据：`bm clean -n com.xiang.matepadshell -d` 后启动，`extracting payload ... prev= `、`extracted files 43291 in 6536 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`dsh web`、`runCli settled`，无插件 skip；首次授权与预览版说明流程通过，主界面正常（`shot-20261229-210100.jpeg`）。
   - 升级后 `bm dump` 确认 applicationInfo `versionCode 1000013` / `versionName 0.2.11`。
3. **构建与清单**
   - signed `dsh-ohos-v0.2.11-signed-debug.hap` 283,728,420 字节（sha256 `15ca4b8eeec6ec9e4adfac551cef574053a0068b4fb9bd9fdb7972b971ab0d46`）；unsigned 281,945,212 字节（sha256 `62020dd10b75fd9a078a687daf2cb2699039d4bbfec9503bd1334b11c98aa628`）。
   - `update-manifest.json`（v0.2.10 → v0.2.11）：58,297 字节，426 块（353 块复用），复用 165,826,732 字节，网络下载 117,901,688 字节（约 112.44 MiB，73 个 Range 请求，单次 Range 上限 4 MiB），manifest sha256 `f46f513e73a5d49ff45d543df06dc881355a48f101c5c5ffcf56d06ee3ab4311`。初版清单将 117.9 MB 连续差异合并为单个 115.8 MB Range，MatePad Mini 境内镜像更新在第 392/399 块 `Operation timeout`；生成器新增 `--max-range`（默认 4 MiB）后重新生成并替换 Release 清单，更新器无需改动。
   - 资产：payload `1aee321466a53de0943870dc33eeb0323c7ac53765377e1f64c2674c2816efc6`；种子 `d841baca5eb938ca1bf0547f48b0720d7de89bcce7cbbad218196a5fdf58c3b1`（4,659,778 字节）；native-libs `75d43baecde496ff51d4a5f55f06ae425bc99b82056b00af13fee0dbf927e1de`（19,357,398 字节，内容不变重打包）；SHA256SUMS `08700e11cebd1017d9a42d8bf2872e36bb2cfc8667245bb09d10210c2b6b8198`（701 字节）。

## v0.2.10 更新内容（2026-12-27）

1. **内置 DSH 升级到 `@deepseek-ai/dsh@0.4.0-rc.1`**
   - 重新生成 OHOS payload：`dsh-payload-0.4.0-rc.1-ohos-arm64.tar.gz`（110,753,200 字节，43,283 个文件）；沿用 sharp/libvips 的 OHOS dlopen 补丁、`node-addon-require-builtin` JS fallback、`node-addon-system` flock 补丁等，并继续裁掉 macOS/Windows 专用二进制及多余的 `@deepseek-ai/dsh` 包层；随包 `@deepseek-ai/dsh-web-app`、cua、plugin-manager 等均为 0.4.0-rc.1。
   - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.0-rc.1`（与 `0.3.0-rc.4`、`0.4.0-alpha.1` 并列），`cordis.patch.yml` 注释同步；用户 `.dsh` 数据、凭据、会话与用户插件仍按 v2 合并逻辑保留（插件兼容范围仍按 manifest engines 检查）。
   - 注意：上游 0.4.0-rc.1 的 npm `engines` 声明为 Node `^24.22.3 || >=26.13.1`，本外壳仍使用 libnode 26.13.0；模拟器已验证 core、三个随包插件、Web UI 与插件页可正常工作，后续若上游出现运行时特性依赖需再升级 libnode。
2. **启动进度白屏（仅 dsh-ohos 页签）**
   - 冷启动或侧栏重新打开核心、且 dsh 尚未就绪时，dsh-ohos 页签显示白底进度页：标题「DSH核心正在启动」，下方紧接进度步骤与详情（如「解包内置 DSH 负载」及「已写入 N 个文件」→「启动 DSH 核心进程」/「创建 Node Worker」→「初始化 DSH 插件与服务」/「等待 DSH 插件树与服务就绪」→「DSH 核心已就绪」）。
   - `bootstrap.js` 通过 `progress(step, detail)` 把当前阶段写入 `files/.core-progress.json`（含 `ts`）；`Shell.ets` 在 pageState 未 ready 时每 250ms 读取并显示，WebView onPageEnd/ready 后消失；重新开关核心时重置为启动标题。Agents Anywhere 与 Terminal 页签不受影响，核心关闭时仍显示原「核心已关闭」页。
3. **后台画中画核心状态与文案自适应**
   - `PipNote.ets` 新增核心状态（`starting` / `running` / `stopped`）：启动中显示「DSH核心正在启动」+ 灰色点 + 旋转；启动完成后若未回到前台，显示「DSH核心已经启动」+ 绿色点并停止旋转（对应未读）；回到前台后清除该未读，恢复任务状态（等待审批/新完成任务/后台运行/空闲）；关闭核心显示「DSH核心已经关闭」+ 灰色点。
   - `PipCard.ets` 的 `fitText` 根据文案宽度在 228px–96px 间动态缩小字号，确保新核心文案和「DSH处于空闲状态」等旧文案不再被截断（超宽才省略）。
4. **验证与构建（HarmonyOS 7.0.1 模拟器，API 26，arm64）**
   - 全新数据启动：`bm clean -d` 后授权并启动，`node.log` 记录 `extracting payload ... mark= v2-110753200`、`extracted files 43283 in 7423 ms`、`user files synced 4006`、`plugins installed 43 bundles added 0 total 6`、`core worker thread 1 up v26.13.0`、`runCli settled`、`dsh web: http://127.0.0.1:3081/?token=…`；后续启动 `负载已是最新，跳过解包` / `用户配置已是最新，跳过同步`，core 约 1.6 秒就绪；无插件 skip/error（仅 ArkWeb Skia 噪声）。
   - 白屏截图：`shot-20261227-020136.jpeg`（启动 DSH 核心进程 / 创建 Node Worker）、`shot-20261227-020137.jpeg`（初始化 DSH 插件与服务 / 等待 DSH 插件树与服务就绪）；界面可正常进入 DSH 0.4.0-rc.1（首次运行有预览版说明弹窗），插件页「我的/发现」加载正常。
   - 后台 PiP：冷启动退后台后 hilog pipCard 依次出现 `text=DSH核心正在启动 dot=gray spin=true` → `text=DSH核心已经启动 dot=green spin=false`（截图 `shot-20261227-015700.jpeg`、`shot-20261227-015704.jpeg`）；拉回前台再退后台后为 `text=DSH处于空闲状态 dot=gray spin=false`（截图 `shot-20261227-015736.jpeg` 为 rc.1 主界面）；关闭核心后前台显示「核心已关闭」（`shot-20261227-015807.jpeg`），退后台 PiP 显示「DSH核心已经关闭」（`shot-20261227-015810.jpeg`）。
   - 核心启动期间点左侧 Agents（(104,406)）：Agents Anywhere 页正常显示 `Loading...`（`shot-20261227-020409.jpeg`），没有白屏进度覆盖；切回 dsh-ohos 正常。
   - 最终 signed HAP（283,724,339 B，versionCode 1000012）覆盖安装模拟器成功并启动，设置页显示 `dsh-ohos v0.2.10` / 当前版本 `v0.2.10`（`shot-20261227-021010.jpeg`）。
5. **构建与清单**
   - signed `dsh-ohos-v0.2.10-signed-debug.hap` 283,724,339 字节（sha256 `00fff89fcc12980ddd3a49cf4c441f637ff9f770bb3ed7581961cffafb02fe92`）；unsigned 281,942,442 字节（sha256 `c1c8ff9c0eb3c6284bd8055f33eb98147a4d64cad21a215124a22816c793111f`）。
   - `update-manifest.json`（v0.2.9 → v0.2.10）：53,330 字节，386 块（342 块复用），复用 165,170,798 字节，网络下载 118,553,541 字节（约 113.06 MiB，44 个 Range 请求）；本次 payload 整体更新，复用率低于仅改代码的版本。

## v0.2.9 更新内容（2026-12-24）

1. **修复真机应用内更新的上传数据损坏（`code:9568320 no signature file` 的最终根因）**
   - 根因：`HdcClient.pushFile()` 读取本地 HAP 时使用 `fs.readSync(fd, buf, { offset: 0, length: n })`；真机上该 `offset: 0` 每次都从文件头重新读取，283,277,437 字节的上传变成 256 KiB 首块重复 1081 次（远端大小正确、SHA-256 为 `0dbf462e1b444ef235a183a1af86237d1bee19dd5b7fc6c1751dbf88c0c1fe0f`）。v0.2.8 的远端 `sha256sum` 核对会发现不符并回退 base64（真机实测约 85 KB/s，需 50 多分钟）；v0.2.6/v0.2.7 没有远端校验，直接把损坏文件交给 `bm install`，才报 `code:9568320 error: no signature file`。
   - 修复：`pushFile()` 改为顺序读取 `fs.readSync(fd, buf)`（不传绝对偏移，与其他哈希/文件读取一致）。真机 hdc 原生上传 283 MB 恢复为约 2.2 秒，远端 SHA-256 与本地一致；保留 v0.2.8 的串行发帧、失败关闭通道、12 KiB base64 哨兵回退与 `bm install` 前的远端摘要核验。
2. **MatePad Mini 真机实测（OpenHarmony 7.0.0.130 / API 26）**
   - 覆盖安装 v0.2.8 后旧会话「手机照片识别答题」、凭据与 14 个已有 bundle 均保留，0.4.0 启动正常（3 个暂不兼容的用户插件按既有逻辑跳过）。
   - 从修复后的 v0.2.9 在设备内连自定义源（Mac 上的 update fixture，目标为 mock v0.2.10）验证：开始写入后约 2 秒到 42.3 MB / 270.2 MB（15%，123.0 MB/s），约 6 秒后 mock 包安装完成（versionCode 1000011）；重启后旧会话与输入框正常，不再出现 9568320 或慢速 base64 回退。测完已用 `hdc install -d -r` 装回正式 v0.2.9，用户数据保留。
3. **构建与清单**
   - signed `dsh-ohos-v0.2.9-signed-debug.hap` 283,277,498 字节（sha256 `155119c40290eadf36d747cc2ca2ed3945b1175a52d53769466579ef0254028d`）；unsigned 281,487,511 字节（sha256 `57838d7584d447183336886ae65efe52dce670da13ec80c055658789e8546a7c`）。
   - `update-manifest.json`（v0.2.8 → v0.2.9）：510 块（463 块复用），复用 280,199,168 字节，网络下载 3,078,330 字节（约 2.94 MiB，47 个 Range 请求），清单 70,850 字节。

## v0.2.8 更新内容（2026-12-24）

1. **修复真机应用内更新报 `error: no signature file`（code:9568320）**
   - 现象：真机 v0.2.6 应用内更新 v0.2.7 时，下载 100% 后安装阶段报 `安装失败: error: failed to install bundle. code:9568320 error: no signature file.`；本地 signed HAP 经 `hap-sign-tool` 验证签名正常，问题出在设备内上传的 `/data/local/tmp/dsh-ohos-update.hap` 可能被截断/写坏（签名块位于文件尾部，丢失即被系统判为无签名），而旧实现没有核对远端文件。
   - `HdcClient.pushFile()`：`WAKEUP`/`CHECK` 改为严格串行等待 `tcp.send` 完成后才发下一帧；BEGIN 等待 8 秒；原生数据块上限从 448 KiB 降到 256 KiB（稳定缓冲仍 48 KiB）；所有失败分支统一发送 `CHANNEL_CLOSE` 避免残留 hdcd 任务。
   - `HdcClient.pushFileFallback()`：base64 回退块从 32 KiB 原始数据改为 12 KiB（约 16 KiB base64），命令长度回到真机验证过的安全范围；截断与分块写入命令追加 `&& echo __DSH_OK__ || echo __DSH_FAIL__` 哨兵，`exec` 通道正常关闭不再被误当作写入成功。
   - `UpdateManager.installLocalFile()`：写入完成（原生或回退）后通过设备 `sha256sum` 计算远端文件 SHA-256，必须与本地更新包期望值一致才执行 `bm install -r -p`；不符立即停止并提示远端/期望摘要，避免残缺 HAP 进入安装器。下载完成与缓存命中路径都会把 `expectedHash` 传入安装阶段。
2. **验证（HarmonyOS 7.0.1 模拟器，API 26，cold boot + 本地 mock hdcd）**
   - 原生链路：8192 B signed 测试目标经 `WAKEUP→CHECK→BEGIN→DATA→FINISH` 上传，远端 SHA-256 与目标一致，随后 `bm install` 应答、界面显示安装完成。
   - corrupt-native-64：mock 截断原生上传后远端 SHA-256 不符，自动回退 base64，重新校验一致后再执行 `bm install`，界面显示安装完成。
   - reject-file：mock 拒绝原生文件通道，直接走带哨兵的 base64 回退，远端 SHA-256 一致并安装完成；每条写入命令与 `sha256sum`/`bm install` 调用均在 mock 日志中确认。
   - 最终 signed HAP 覆盖安装成功并启动，设置页显示 `dsh-ohos v0.2.8` / 当前版本 `v0.2.8`（`versionCode 1000009`）。
3. **构建与清单**
   - signed `dsh-ohos-v0.2.8-signed-debug.hap` 283,277,401 字节（sha256 `abdb3be7707bc9fa3ae2205531a698ca356deaf97d9e5b3a2904723b77ac405a`）；unsigned 281,487,575 字节（sha256 `bf11aafc52bfaaf620283954943f3dbdfcb48f3e9b57f80b9561a1d76e19cb5a`）。
   - `update-manifest.json`（v0.2.7 → v0.2.8）：506 块，复用 280,117,248 字节，网络下载 3,160,153 字节（约 3.01 MiB，46 个 Range 请求），清单 70,312 字节。
   - **真机恢复提示**：模拟器没有真实设备内 hdcd，本轮加固已在本地 mock hdcd 上验证协议行为；真机若 v0.2.6/v0.2.7 应用内更新再次出现 `9568320 no signature file`，请先用电脑 `hdc install -r`（或宿主桥）安装一次 signed v0.2.8，之后的更新会先核对远端 SHA-256 再安装。

## v0.2.7 更新内容（2026-12-24）

1. **修复 DSH 0.4.0 下旧 0.3.0 预设导致的新建会话失败与输入框反复闪动**
   - 现象：从旧版升级的设备在用户 `profiles/web/cordis.patch.yml` 里保留整份旧标准预设，其中含 0.4.0 已移除的 workflow 插件行（`model-workflow-ptc` / `@deepseek-ai/dsh-workflow-ptc`、`tool-workflow` / `@deepseek-ai/dsh-tool-workflow` 等）。新建会话时挂载预设失败，报 `新建会话失败: agent-preset/invalid: … never started`；同时输入框在「描述你想要构建的内容…」与「会话不可用」等占位状态之间反复切换（会话状态随预设挂载失败不断重试）。
   - `bootstrap.js` 的 `migrateLegacyPresetOverrides()` 增加幂等清理 `stripRemovedLegacyPresetRows()`：按插件包名删除旧 workflow / Ralph 插件行，移除 `workflowEngine` 隔离/注入、`toolOrder` 中的 `workflow`/`ralph` 项以及只剩下这些项的空 `isolate` / `inject` / `toolOrder`；并从 profile 依赖/bundles 与 `node_modules`/插件目录过滤 6 个已移除包（`dsh-workflow-ptc`、`dsh-tool-workflow`、`dsh-client-ui-workflow-run`、`dsh-tool-ralph`、`dsh-experimental-ralph-bundle`、`dsh-workflow-worker-thread`）。其余用户预设、设置与凭据保持不变，重复启动不再修改文件。
2. **自调试 `/debug` 支持只读查看文件内容**
   - `GET /debug?cmd=<path>&read=1` 对 ≤2 MiB 的普通文件额外返回 `content`，用于读取应用沙箱内的用户配置文件与日志（仅 8787 本机回环，默认 `/debug` 行为不变）。
3. **模拟器验证（HarmonyOS 7.0.1，API 26，arm64）**
   - 预置旧 0.3.0 预设的 v0.2.6 数据（含 workflow 行、`workflowEngine` 隔离与 `toolOrder` 残留）可稳定复现报错：新建会话弹出 `agent-preset/invalid`，输入框反复切换占位。
   - 覆盖安装 v0.2.7 后启动日志：`[dsh-ohos] migrate removed workflowEngine config`、`migrate removed legacy preset row model-workflow-ptc @deepseek-ai/dsh-workflow-ptc lines= 4`、`migrate removed legacy preset row tool-workflow @deepseek-ai/dsh-tool-workflow lines= 2`、`migrate removed empty isolate key`、`legacy profile config migrated fields= 4`；设备 `cordis.patch.yml` 中无任何 `workflow` 残留，新建会话成功，输入框占位保持稳定（间隔 5 秒截图输入框区域像素差均值 < 0.1/255，仅光标闪烁），日志无 `agent-preset` / `never started` 错误。
   - signed HAP 283,268,910 B（sha256 `5010d9ad94e230ccbe0e8bdb547c109a9ddfec459e71bc8fbd16737b22f90115`）；unsigned 281,479,716 B（sha256 `b37a3862c8d01970bbcb43d5792526770f1a98ab7337e75b93724e4bfbe3958b`）；`versionCode 1000008`。

## v0.2.6 更新内容（2026-12-24）

1. **应用内更新支持资源比对与分块增量下载**
   - Release 新增 `update-manifest.json`：以 v0.2.5 已签名 HAP 为基准，按字节把 v0.2.6 HAP 分成 500 个块；与设备上当前安装包的 `/data/storage/el1/bundle/entry.hap` 相同偏移/可复用内容直接复用（`from`），只对差异块发起 HTTP Range 下载；无清单时回退到按 2 MiB Range 分块下载。
   - 清单统计：可复用 280,051,712 字节，网络仅需下载 3,209,922 字节（约 3.06 MiB，46 个 Range 请求，清单 69,470 字节）；v0.2.6 → mock v0.2.7（283 MB 级包）已在模拟器实测复用 267.7 MB、实际下载 2.4 MB，完成后整包 SHA-256 校验一致。
   - 新工具 `tools/make-update-manifest.py`（`--target/--base/--version/--base-version/--out`）负责生成清单；夹具 `tools/update-fixture/server.mjs` 支持 `MANIFEST_PATH`。
2. **下载过程可停止、继续或删除下载项**
   - 下载/分块进度卡片新增「停止下载」「继续更新」「删除下载项」按钮；暂停时保留已写入的 `.part` 数据，继续时从断点续传，删除会清理 `.part` 并回到未开始状态。
   - 停止后界面显示「已暂停」，可点「继续更新」恢复或「删除下载项」清理；模拟器已用限速夹具验证完整流转（多个暂停/继续节点与删除后 0 字节）。
3. **更新包写入设备提速**
   - 设备内 hdc 通道改用原生 hdc 文件协议（`CMD_KERNEL_WAKEUP_SLAVETASK` → `CMD_FILE_CHECK` → `CMD_FILE_BEGIN` → `CMD_FILE_DATA` → `CMD_FILE_FINISH`），单个数据帧最高约 448 KiB，取代原来每条 shell 命令只写 36 KiB base64 的低速方式；失败时自动回退到 base64 工具（每 32 KiB 一条 `printf | base64 -d` 命令）。
   - 模拟器无 `hdcd`，本轮用本地 mock hdcd 对原生文件协议与 base64 回退两条路径做了协议级验证（上传内容 SHA-256 与目标一致，`bm install` 应答正确，界面显示安装完成）。
4. **设置界面修正**
   - 右上角关闭控件改为 **X** 图标（`sys.symbol.xmark`），并修复安装/更新进行中无法点击退出的问题；现在任何状态都能关闭设置面板。
   - 左下角「设置 / 浮窗 / 核心」按钮统一为蓝色选中态；修正核心开关 `⏻` 图标不居中；删除浮窗开关下方的小圆点（保留开关变色，核心下方的运行状态点保留）。

> 模拟器验证（HarmonyOS 7.0.1，API 26，arm64）：signed HAP 283,261,634 字节 / unsigned 281,470,868 字节；v0.2.6 安装成功（`versionCode 1000007`）；设置页 X 关闭、蓝色底栏按钮、核心居中图标与浮窗无小点显示正常；停止→继续→删除、复用/实际下载统计与断点续传正常。

## v0.2.5 更新内容（2026-12-24）

1. **升级内置 DSH 至 `@deepseek-ai/dsh@0.4.0-alpha.1`**
   - 重新打包 OHOS payload（110,316,398 字节，解包 42,889 个文件，裁剪 macOS/Windows 二进制及多余的 `@deepseek-ai/dsh` 包层）；`sharp 0.35.5` / `vips 8.18.7`、`@deepseek-ai/node-addon-system`、`sherpa-onnx-node` 等原生模块继续沿用原有 OHOS 补丁。
   - 用户种子 `profiles/web/compatibility.json` 增加 `0.4.0-alpha.1` 兼容声明（与 `0.3.0-rc.4` 并列），种子 `cordis.patch.yml` 版本声明同步升级；保留原有 profile bundles / dependencies 合并逻辑。
   - 修复 DSH 0.4.0 的 `dsh-session-persistence-jsonl` 因 `node:fs/promises` 新增 `rename` 等导入导致 `link → copy` 源码补丁失配的问题：`bootstrap.js` 改为按实际 import 列表动态生成补丁 shim，0.4.0 下 `link` 正确重定向为 `copyFile`。其余平台补丁（CUA `harmonyos` 权限分支、插件管理器 shim、会话标题缓存、ArkWeb 资源协议、附件路径）锚点复核通过。
2. **设置新增「启动默认」开关**
   - 设置面板新增两个独立开关：**默认开启浮窗**、**默认开启 dsh 核心**，分别持久化到应用沙箱 `files/.pip_default` 与 `files/.core_default`（缺失时默认均为开启，旧版 `.pip_enabled` 作为浮窗回退值），修改后下次打开应用生效。
   - 左侧栏的「浮窗」「核心」开关现在只控制**当前这次运行**，不再写回启动默认值；核心默认关闭时主界面显示「核心已关闭 / 点击左侧「核心」开关即可启动」，点击侧栏核心开关可在当前会话手动拉起核心。
3. **设置入口图标扁平化**
   - 左下角设置入口改用与其他侧栏入口一致的扁平风格（`SymbolGlyph sys.symbol.gearshape`，44×44 圆角容器，选中态浅蓝底 + 蓝色图标），不再使用 emoji 齿轮。
4. **模拟器验证（HarmonyOS 7.0.1，API 26，arm64）**
   - 覆盖安装 v0.2.5（`versionCode 1000006`）成功；payload 解包 42,889 个文件，`sharp` 探测 `{"vips":"8.18.7","sharp":"0.35.5"}`，DSH 核心正常监听 `127.0.0.1:3081`，`runCli settled`。
   - 设置面板关闭两项启动默认 → 重启后侧栏显示「浮窗 关 / 核心 关」、主界面「核心已关闭」、`node.log` 无新核心启动；在会话内手动打开核心/浮窗 → 核心正常加载且重启后恢复为默认关闭；在设置中恢复两项默认开启 → 重启后侧栏显示「浮窗 开 / 核心 开」且核心自动启动并加载 DSH UI。
   - 设置面板、插件页（含「发现」tab）、应用更新检测（显示当前 v0.2.5）与扁平设置图标显示正常。

## v0.2.4 更新内容（2026-12-23）

1. **允许按需安装模型插件**
   - `bootstrap.js` 启动时不再强制删除 `dsh-opencode-go` 或从 profile bundles 过滤它；用户可通过插件管理器安装、启用、卸载模型插件，重启后保持。
2. **插件安装 shim 支持离线依赖包**
   - `execa-ohos.js` 安装 tarball 时，依赖检查同时查找 profile `node_modules` 和 tarball 自带的 `node_modules`；官方包连同直接/传递依赖打成的离线 tarball 可直接安装，不需要递归 npm 解析。
3. **真机验证**
   - MatePad Mini 安装 `dsh-opencode-go@0.7.4` 离线 tarball，`include:opencode-go` 为 active，重启后仍 active；设置命名空间出现 `opencode-go`。
   - 同时验证用户设置层：DeepSeek 官方模型显示名 `DeepSeek-V4.1-Flash-1214`，`llm-pi-ai.providers` 中移除旧 `baidu-qianfan` / `opencode-go` 自定义 provider 后重启保持。
   - 离线包作为 Release 资产 `dsh-opencode-go-0.7.4-ohos-bundle.tgz` 发布。

## v0.2.3 更新内容（2026-12-23）

1. **DSH 0.3.0 旧配置自动迁移**
   - 升级到 `@deepseek-ai/dsh@0.3.0-rc.4` 后，旧的用户 `cordis.patch.yml` 里遗留了已移除的 provider 与预设插件。`bootstrap.js` 新增幂等迁移：`llm-deepseek.imageMaxBytes` → `imageTargetBytes`；`agent-default-model` 的 `dsh-opencode-go` / `deepseek-v4.1-flash` → `deepseek-official` / `deepseek-flash`。
   - 旧 `preset-standard` / `preset-ptc` 中的 `tool-office` → `tool-document`，`tool-executor-ptc` → `tool-registry-ptc`，并为 `preset-standard` 补齐 `tool-cordis`。迁移后旧会话可恢复，新建对话不再报 `tool-office (@deepseek-ai/dsh-tool-office): never started`。
2. **插件兼容升级与安装 shim 增强**
   - `execa-ohos.js` 的依赖检查改为：声明了 npm 依赖时，只要这些直接依赖已经存在于 profile 的 `node_modules` 就允许安装，避免 `dshmarket@1.88.8` 因 `undici` / `js-yaml` 已在 profile 中而被拒绝。
   - 已在 MatePad Mini 升级并验证：`dshmarket 1.88.8`、`dsh-purge-community 1.8.22`（GitHub tag tarball）、`dsh-research-preset 1.4.0`、`dsh-whale-widget 0.4.3`、`dsh-codex-effort-slider 2.0.6`、`dsh-auto-continue 0.4.7`。
3. **真机验证**
   - 旧会话 provider 迁移到 `deepseek-official/deepseek-flash/max`；两个 research 会话在 `dsh-research-preset@1.4.0` 下恢复可用；`session/create` 与新会话 UI 均正常；新聊天输入框可用且显示 `DeepSeek-V4.1-Flash-1017 Max`。
   - 启动日志无 `dshmarket` 跳过记录，`pluginManager/listPlugins` 全部启用插件 active，无失败项。

## v0.2.2 更新内容（2026-12-23）

1. **更新下载进度显示**
   - 设置页点「立即更新」后出现进度卡片：**当前步骤**（准备更新 / 检查设备调试通道 / 正在下载更新包 / 正在写入设备 / 正在安装更新包 / 安装完成）、**总下载量**、**已下载量**（含百分比）、**当前下载速度**和进度条。
   - 宿主桥 `tools/cua-host-bridge.mjs` 新增 `GET /install-progress`，在下载、校验、`hdc install` 期间持续上报字节数、速度与步骤；`UpdateManager` 每 250ms 汇总进度并回调到 `Shell.ets`。真机设备内 hdc 通道在下载与 `hdc.exec` 写入分块时按同样格式上报，并区分下载速度与当前写入速度。
2. **修复应用内更新选中未签名 HAP**
   - 旧版资产选择逻辑可能选到 `*-unsigned.hap`；v0.2.2 改为优先 `signed-debug.hap`、未签名包仅作回退。发布资产中的未签名包改名为 `*.hap.unsigned`，使 v0.2.0 / v0.2.1 旧更新器只匹配 `.hap` 时也会选中作者调试签名的 HAP（适用于已登记 MatePad Mini / 模拟器）。
   - 更新说明读取上限由 1200 字符提升至 20000 字符，阅读面板可显示完整 Release notes。
3. **更新夹具增强**
   - `tools/update-fixture/server.mjs` 支持 `THROTTLE_BPS` 限制下载速度，便于在模拟器复现下载进度显示。
   - 模拟器验证：v0.2.2 检测夹具 v0.2.3（267.6 MB），进度卡片从 8% 更新到 100%，下载速度约 10.7–11.0 MB/s，随后显示「正在安装更新包」并安装完成；重启后模拟器显示 v0.2.3。

## v0.2.1 更新内容（2026-12-23）

1. **内置 Markdown 更新说明阅读器**
   - 设置页的更新说明仍是 GitHub Release 的 Markdown 正文；摘要显示 3 行，点击「阅读更新说明」打开独立阅读面板（`MarkdownReader.ets`）。
   - 支持标题、粗体、链接、行内代码、有序/无序列表、任务列表、引用、代码块、分隔线、表格；离线解析，不依赖 WebView。
2. **修复历史会话顶部显示原始 UUID**
   - 打开 provider/插件已移除、Host 已 dispose 的历史会话时，标题不再回退成 `session-XXXX`。`bootstrap.js` 的 `patchClientTitleFallback()` 在前端缓存列表标题，并在 `deriveAncestry()` 空链时用缓存标题绘制顶部栏。
3. **更新夹具增强**
   - `tools/update-fixture/server.mjs` 支持 `NOTES_FILE` 加载 Markdown 更新说明，便于复现阅读器测试。

## v0.2.0 更新内容（2026-12-23）

v0.2.0 新增以下能力：

1. **HarmonyOS CUA provider `dsh-cua-harmonyos`**
   - 通过 `installCua(ctx, config, backend)` 接入 DSH 0.3.0 原生 computeruse；内存双工 channel，不 spawn helper。
   - 模型工具：`getCapabilities`、`getApp`、`getState`、`screenshot`、`click`/`invoke`（支持 elementId 或坐标）、`typeText`、`pressKey`、`drag`、`scroll` 等。
   - `bootstrap.js` 的 `patchCuaPlatform()` 给 `dsh-cua` 增加 `harmonyos` 权限分支；`cordis.patch.yml` 启用 `ui-cua` 并插入 provider。
   - UI 树和输入优先经宿主桥 `tools/cua-host-bridge.mjs`（`hdc rport tcp:8790 tcp:8790` + `hdc shell uitest/uinput`）；设备内 `/sh` 连通时可直接走 8787。
   - 模拟器实测：模型调用 `cua.getCapabilities()` 返回 `platform: harmonyos`，`getApp` 选中设备屏幕，`getState` 返回通过 `uitest dumpLayout` 解析的 UI 树，模型回复 DONE；provider 自检截图 2880×1920 PNG 约 327KB。
2. **应用内直接安装插件（无 pnpm/git）**
   - 纯 JS `execa-ohos.js` 经 `patchPluginManagerOhos()` 注入 `@deepseek-ai/dsh-plugin-manager`，实现 `pnpm view / config get registry / add / install / remove` 子集（本地目录、本地/远程 tarball、registry 自包含 bundle）。
   - 模拟器界面「插件 → 添加插件 → 本地目录」安装 `dsh-ohos-install-probe` 成功并显示「已安装」；RPC `installBundle` / `removeBundle` 均验证通过。
   - 限制：不递归安装 npm 依赖、不处理 build scripts、不支持 `git` 依赖；详细说明见 [docs/PLUGINS.md](docs/PLUGINS.md)。
3. **通道路由与插件市场**
   - `dsh-cua-harmonyos` 在 `getGuidance()` 与独立 system prompt section `dsh-ohos:channel-routing` 中写入规则：**应用内使用 `cua`，应用外使用开发者调试**。开发者调试先查 `http://127.0.0.1:8787/info`（真机 hdc=ok 时走 `/sh?cmd=`），8710 不可达时回退宿主桥 `http://127.0.0.1:8790/run?cmd=`。
   - 种子 profile 启用官方 `@deepseek-ai/dsh-experimental-plugin-market-bundle`，插件页出现「发现」tab；默认索引为空，可在「添加索引源」中配置 JSON/Git 索引。模型也可用内置 `plugin_manager` 工具的 `install_bundle` 自行安装。
   - 模拟器实测：模型引用规则并调用 `cua.getCapabilities()` 得到 `platform: harmonyos`，经 8790 执行 `echo ROUTE2_OK` 成功；市场 UI 安装 `dsh-ohos-market-probe` 并启用，模型自行安装 `dsh-ohos-model-probe`，两者 fiber 均 active、设备日志均出现 `[... ] ACTIVE`。可重复的测试夹具在 `tools/market-fixture/`。
4. **设置与应用内更新（应用 v0.2.0 引入）**
   - 左下角「浮窗 / 核心」开关上方新增「设置」入口：显示当前版本，手动「检测更新」，可选 **GitHub 直连 / 境内镜像（gh-proxy.com）/ 自定义源**；同时展示仓库地址与 MIT 项目清单。
   - 更新时下载 Release 中的 `.hap`（优先已签名包，回退未签名包）、校验 SHA-256，模拟器经宿主桥 `hdc install -r`、真机经设备内 hdc `bm install -r`（8787 `hdc=ok`）覆盖安装；不卸载应用，安装完成后提示重新打开应用。
   - `bootstrap.js` 的用户种子同步升级为 v2 标记：种子变化时保留 `.dsh/.credentials.yaml` 和用户 `cordis.patch.yml`，合并 profile 的 `bundles` / `dependencies`（保留用户自行安装的插件与市场 bundle），随后刷新随包插件和插件安装 shim；`~/.agents-anywhere` 等种子之外的目录不触碰。
   - 模拟器实测：0.2.0 设置页的 GitHub 直连、境内镜像检测均正常（v0.1.0 < 0.2.0）；自定义源夹具的 v0.2.1 由检测→安装→重启后显示 v0.2.1，`market-probe`、`model-probe` 仍 active，`.credentials.yaml` 保留（2493 B，重启后由 DSH 正常更新）。可重复夹具在 `tools/update-fixture/`。
   - 真机实测：MatePad Mini（OpenHarmony 7.0.0.130）从 `1.0.0/1000000` 覆盖安装到 `0.2.0/1000001`，会话与配置保留；设置页正常打开并显示 `dsh-ohos v0.2.0`。

## Release 资产（v0.2.14）

源码仓库不存放大二进制；以下文件发布在 [Releases](https://github.com/dengxiangtian114-cloud/dsh-ohos/releases/tag/v0.2.14)：

| 资产 | 用途 |
|---|---|
| `dsh-ohos-v0.2.14-unsigned.hap.unsigned` | 未签名的应用包（282,809,520 字节，sha256 `f06c31887f988369341b0506a56616c12feb44cdfbef0bfdb5132c976aa4980c`）。用 DevEco Studio 自动签名前改名为 `.hap`；保留 `.hap.unsigned` 后缀是为了让旧更新器跳过它而优先选择 signed-debug 包，见下文 |
| `dsh-ohos-v0.2.14-signed-debug.hap` | 作者调试 Profile 签名的应用包（284,592,771 字节，sha256 `d71c5f715da17e1c8cab1f51c5d33cd54f4b5e178b797d97b3eeb53da0c0cc1f`，包含 MatePad Mini / MatePad Air / 模拟器登记设备）；可用于作者设备与已登记模拟器直接安装，也是应用内更新安装包；其他设备请使用未签名包自行签名 |
| `update-manifest.json` | v0.2.13 → v0.2.14 增量更新清单（58,406 字节，427 个块，354 块带 `from` 复用，73 个下载 Range，单次上限 4 MiB，网络 118,770,307 字节约 113.27 MiB）；应用读取 Release 中的该清单后按块复用设备内 `entry.hap`（`from` 复用 165,822,464 字节）或 Range 下载差异内容；manifest sha256 `926541f74366d6bb20f6c77038f17981dc5435ba250cf400718a640723f18613` |
| `dsh-payload-0.4.1-alpha.2-ohos-arm64.tar.gz` | 裁剪并打好 OHOS 补丁的 dsh 负载（111,613,842 字节，解包 43,635 个文件，tar 条目 48,765）；保存为 `entry/src/main/resources/resfile/dsh/dsh-payload.tar.gz`；sha256 `06725ee26bc894019648326bd44ff894b408090fe26cbc633dfc182c27616353` |
| `dsh-native-libs-v0.2.14-arm64.tar.gz` | `entry/libs/arm64-v8a/` 的 59 个原生库（sharp/libvips 等，解压到该目录；内容与 v0.2.4–v0.2.13 相同，按 v0.2.14 改名沿用；sha256 `342975e26ad4a8e435c82caed23ba010756c9121fe36d68aa3db9766cd01d48d`） |
| `dsh-user-seed-v0.2.14.tar.gz` | 干净用户种子（空 `.credentials.yaml`、3 个随包插件、`tablet-self` 技能、兼容 `0.3.0-rc.4` / `0.4.0-alpha.1` / `0.4.0-rc.1` / `0.4.0-rc.2` / `0.4.1-alpha.1` / `0.4.1-alpha.2` / `0.4.1-alpha.2` 的 `compatibility.json`）；保存为 `entry/src/main/resources/resfile/dsh-user.tar.gz`；sha256 `5f7299973ad3b5fbc52ebb7bc44e5275dfbddf735f6b332dbcbe7b5503ad4500` |
| `dsh-opencode-go-0.7.4-ohos-bundle.tgz` | 可选的 OpenCode Go 模型插件离线包（含 `undici` / `@opencode/ai` / `photon-node` 等直接与传递依赖）；插件页「添加插件」填入可访问的 tarball URL 或设备路径即可安装，安装后启用并重启生效（沿用 v0.2.4 资产） |
| `SHA256SUMS` | 上述资产的 SHA-256 校验和（704 字节，sha256 `20e463cc569a3f482472723603333b91e1cd1e764efd6018c85bb00ea1450929`） |

GitHub 会自动附带两个源码压缩包（zip / tar.gz）。

## 安装 / 快速开始

### 方式 A：使用 Release 资产构建（推荐）

1. 安装 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/)（本地使用 26.0.1）和 HarmonyOS SDK（API 26）。
2. 获取源码并恢复依赖：
   ```bash
   git clone https://github.com/dengxiangtian114-cloud/dsh-ohos.git
   cd dsh-ohos
   ohpm install --all
   ```
3. 从 Release 下载二进制资产并放到工程对应位置：
   ```bash
   V=v0.2.14
   BASE=https://github.com/dengxiangtian114-cloud/dsh-ohos/releases/download/$V
   curl -LO $BASE/dsh-payload-0.4.1-alpha.2-ohos-arm64.tar.gz
   curl -LO $BASE/dsh-native-libs-v0.2.14-arm64.tar.gz
   curl -LO $BASE/dsh-user-seed-v0.2.14.tar.gz
   curl -LO $BASE/SHA256SUMS
   shasum -a 256 -c SHA256SUMS 2>/dev/null || sha256sum -c SHA256SUMS
   cp dsh-payload-0.4.1-alpha.2-ohos-arm64.tar.gz entry/src/main/resources/resfile/dsh/dsh-payload.tar.gz
   cp dsh-user-seed-v0.2.14.tar.gz entry/src/main/resources/resfile/dsh-user.tar.gz
   mkdir -p entry/libs/arm64-v8a
   tar -xzf dsh-native-libs-v0.2.14-arm64.tar.gz -C entry/libs/arm64-v8a
   ```
4. 构建并签名（在 DevEco Studio 中）：打开工程 → `文件 → 项目结构 → 签名配置`，勾选 **自动生成签名文件**（需登录华为开发者账号并连接目标设备/模拟器，自动签名会把设备 UDID 与项目声明的 ACL 写入调试 Profile）→ 确定。
   - 命令行构建（签名由 IDE 配置驱动）：
     ```bash
     export DEVECO=/Applications/DevEco-Studio.app/Contents
     export DEVECO_SDK_HOME=$DEVECO/sdk
     export PATH="$DEVECO/tools/node/bin:$DEVECO/tools/ohpm/bin:$DEVECO/tools/hvigor/bin:$DEVECO/sdk/default/openharmony/toolchains:$PATH"
     hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon
     ```
   - 产物：`entry/build/default/outputs/default/entry-default-signed.hap`；安装 `hdc install -r entry-default-signed.hap`，启动 `hdc shell aa start -a EntryAbility -b com.xiang.matepadshell`。
5. 首次启动后：
   - 若使用真机，调试签名要求设备 UDID 已在 Profile 中；普通消费者发布需要自己的签名证书，见下方「签名说明」。
   - 打开右侧边栏可预览工作区文件；首次进入 Agents 页面时手动登录 Agents Anywhere。

### 方式 B：直接使用未签名 HAP

下载 `dsh-ohos-v0.2.14-unsigned.hap.unsigned` 后改名为 `dsh-ohos-v0.2.14-unsigned.hap`，可在 DevEco Studio 的「项目结构 → 签名配置」中配置签名项目，或把 HAP 放到已配置好签名的工程里执行签名工具。没有签名配置的 HAP 不能直接安装到 HarmonyOS 设备；模拟器在开发者模式下可接受未签名 HAP（本次测试即如此）。

也可直接使用 `dsh-ohos-v0.2.14-signed-debug.hap`（作者调试 Profile，仅适用于已登记设备与对应模拟器）；其他设备安装时会因签名/Profile 不匹配被系统拒绝，需使用未签名包自行签名。

## 功能概览

| 模块 | 说明 |
|---|---|
| 主界面 | `entry/src/main/ets/pages/Shell.ets`：左侧栏（dsh-ohos / Agents / Terminal），底部设置、核心启停与画中画开关；DSH 核心启动期间在 dsh-ohos 页显示白底启动进度（步骤 + 当前动作 + 耗时，每 250ms 读取进度文件），进入 dsh-ohos 或切到 Agents/Terminal 时不受影响；DSH 页面载入 `127.0.0.1:3081` |
| Agents Anywhere | WebView 打开 `https://web.agents-anywhere.com/`，仅注入浅色主题；不携带账号密码、自动登录脚本 |
| Terminal / 自调试 | `entry/src/main/ets/agent/SelfDebug.ets` 在 `127.0.0.1:8787` 提供 `/info` `/shot` `/sh` `/debug` `/log` `/agentstate` 等端点；设备内命令经内部 hdc 通道到 `127.0.0.1:8710` |
| 核心启停 | `entry/src/main/ets/entryability/EntryAbility.ets` + `resfile/node/bootstrap.js`：worker 启动 `dsh web`，控制口 `127.0.0.1:3999/__core/{status,start,stop}`；启动过程经 `filesDir/.core-progress.json` 向主界面回报当前步骤；启动默认由 `LaunchDefaults.ets` 的 `.pip_default` / `.core_default` 控制，侧栏开关只影响当前会话 |
| PTC 工具运行时 | `bootstrap.js` 的 `patchPtcRuntimeOhos()` 在 OHOS 上把「智能体模式」/`run_code` 的 PTC worker 从子进程改为 `node:worker_threads`，经 `parentPort` 传输控制流与输出，规避 `/system/bin/appspawn` 不可执行；`DSH_OHOS_PTC_WORKER=1` 时生效，payload 无需修改 |
| 后台运行 | 退后台申请 `dataTransfer` 连续任务并续期；回前台释放 |
| 画中画浮窗 | 系统 PiP 小窗显示 DSH 状态（核心已关闭 / 核心正在启动 / 核心已经启动 / 空闲 / 运行中 / 等待审批 / 完成），核心启动完成且未回前台前显示「DSH核心已经启动」；长文案按宽度自动缩字号（最小 96px），状态切换时圆点闪烁提示；回前台自动关闭；不依赖受限悬浮窗权限 |
| 文件预览 | `bootstrap.js` 的 `patchResourceAddress()` 修复 ArkWeb 对 `dsh-resource:` URL 的解析差异，避免「文件资源服务不可用」 |
| 随包插件 | `dsh-pip-status`、`@agents-anywhere/dsh-bridge-next@2.1.0`（用 profile 的 `compatibility.json` 允许运行在 `0.3.0-rc.4` / `0.4.0-alpha.1` / `0.4.0-rc.1` / `0.4.0-rc.2` / `0.4.1-alpha.1`）、`dsh-cua-harmonyos`（原生 computeruse provider） |
| 电脑操作（CUA） | `dsh-cua-harmonyos` 经 `installCua` 接入 DSH computeruse；`CuaBridge.ets` 提供应用内截图，UI 树/输入经宿主桥 `tools/cua-host-bridge.mjs` 或设备内 8787 `/sh` 调用 `uitest`/`uinput` |
| 通道路由 | `dsh-cua-harmonyos` 的 `CHANNEL_ROUTING` 写入 provider guidance 和 systemPrompt：应用内用 `cua`，应用外用开发者调试（8787 `/sh`，不可用时回退 8790 宿主桥） |
| 插件市场 | 种子启用 `@deepseek-ai/dsh-experimental-plugin-market-bundle`，插件页「发现」tab 支持添加索引源并安装/启用；模型可用 `plugin_manager` 工具安装 bundle |
| 插件安装 | `node/execa-ohos.js` 经 `patchPluginManagerOhos()` 注入 plugin-manager，纯 JS 支持本地目录、tarball 与 registry 自包含 bundle 的查询/安装/卸载 |
| 旧预设与包迁移 | `bootstrap.js` 的 `migrateLegacyProfileConfig()` / `migrateLegacyPresetOverrides()` 在启动时幂等迁移 0.2.x/0.3.0 旧配置：清理 0.4.0 已移除的 workflow / Ralph 预设行、`workflowEngine` 隔离与 `toolOrder` 项，换算旧工具 id、模型字段与包列表；保留其余用户配置与凭据 |
| 设置与应用内更新 | 左下角「设置」打开 `Shell.ets` 设置面板：**启动默认**（默认开启浮窗 / 默认开启 dsh 核心两项独立开关）、当前版本、手动检测（GitHub 直连 / 境内镜像 / 自定义源）、立即更新、**总下载量/已下载量/下载速度/当前步骤进度卡片 + 停止下载/继续更新/删除下载项**、仓库地址与 MIT 清单；`UpdateManager.ets` 负责 Release 查询、`update-manifest.json` 资源比对分块增量下载（HTTP Range + 断点 `.part`）、SHA-256 校验，并通过宿主桥 `/install-hap` 或设备内 hdc 原生文件协议/回退 base64 写入，核对设备侧 SHA-256 后再 `bm install -r` 安装 |

## 仓库结构

```text
├── AppScope/                              # 应用级配置与图标（v0.2.14）
├── entry/
│   ├── libs/arm64-v8a/                    # 原生库（从 Release 资产恢复，不入库）
│   ├── src/main/ets/                      # ArkTS：Shell、MarkdownReader、LaunchDefaults、EntryAbility、PiP、RPC、HdcClient、Terminal、CuaBridge、UpdateManager
│   ├── src/main/cpp/                      # libpipdraw.so（PiP 画布）
│   └── src/main/resources/resfile/
│       ├── node/bootstrap.js              # 运行时 OHOS 平台补丁（flock/CUA/插件安装 shim 等，幂等）
│       ├── node/execa-ohos.js             # plugin-manager 的纯 JS pnpm/execa 兼容层
│       ├── dsh/dsh-payload.tar.gz         # 预构建 dsh 负载（Release 资产恢复）
│       └── dsh-user.tar.gz                # 干净用户种子（当前开发版含 3 个随包插件）
├── docs/                                  # 权限、插件、自调试文档
├── tools/cua-host-bridge.mjs              # 开发/模拟器宿主桥：/run 用 hdc shell 执行 uitest/uinput，/install-hap 安装更新 HAP
├── tools/market-fixture/                  # 插件市场/模型自装的本地测试 registry 与两个探针 bundle
├── tools/update-fixture/                  # 应用内更新的本地 Release API/HAP 夹具（MANIFEST_PATH 支持增量清单，可用富 Markdown notes 测试阅读器）
├── tools/make-update-manifest.py          # 生成 update-manifest.json（资源比对 + 分块复用/下载哈希）
├── scripts/patch-libnode.py               # libnode 体积/依赖修补辅助脚本
├── oh-package.json5 / oh-package-lock.json5
├── build-profile.json5                    # 不含个人签名配置
└── LICENSE                                # MITNC-1.0
```

## 首次运行与配置

- 首次启动会把 `dsh-user.tar.gz` 解到应用沙箱 `.dsh/`；种子包含干净的 `profiles/web/cordis.patch.yml`（仅 `ui-chat transcriptView: verbose`）、空 `.credentials.yaml`（mode 600）、`profiles/web/package.json`（开启官方 `dsh-experimental-plugin-market-bundle`）、`profiles/web/compatibility.json`（允许 `0.3.0-rc.4`、`0.4.0-alpha.1`、`0.4.0-rc.1`、`0.4.0-rc.2`、`0.4.1-alpha.1` 与 `0.4.1-alpha.2`）、三个随包插件（`dsh-pip-status`、`@agents-anywhere/dsh-bridge-next`、`dsh-cua-harmonyos`）及最小依赖 `profile-deps/`、`skills/tablet-self/SKILL.md`。
- **启动默认**：设置面板中「默认开启浮窗」「默认开启 dsh 核心」写入 `files/.pip_default` / `files/.core_default`（默认 `1`，下次打开应用生效）；侧栏「浮窗 / 核心」开关只作用于当前会话。核心默认关闭时主界面显示「核心已关闭」，点击侧栏「核心」可手动启动。
- **插件市场索引**：插件页「发现」默认没有索引源；在「添加索引源」填入 JSON 或 Git 索引后即可浏览/安装。测试夹具 `node tools/market-fixture/server.mjs` 提供 `http://127.0.0.1:8801/index.json`，模拟器需先 `hdc -t 127.0.0.1:16555 rport tcp:8801 tcp:8801`；模型自装时 `plugin_manager` 的工具调用在默认「工作区内修改」模式下需要点「允许一次」。
- **通道路由**：`dsh-cua-harmonyos` 的 `CHANNEL_ROUTING` 随 provider guidance 和 systemPrompt 注入；应用内 UI 操作走 `cua`，应用外 shell/系统操作走开发者调试。模拟器上 8787 的 `hdc=down` 时自动回退宿主桥 8790（`/ping` 可用后 `/run?cmd=`），真机则以 8787 `/info` 返回 `hdc=ok` 为准。
- **设置与更新**：点左下角齿轮「设置」→「检测更新」。GitHub 直连使用 `api.github.com`；境内镜像使用 `gh-proxy.com` 代理 API 与下载地址；自定义源可填 API 根地址或完整 release API URL。模拟器测试时可用 `tools/update-fixture/server.mjs` 启动本地夹具并 `hdc -t 127.0.0.1:16555 rport tcp:8800 tcp:8800`，在设置里选「自定义源」`http://127.0.0.1:8800`（详见其 README）；真实模拟器/真机安装更新依赖 8790 宿主桥或 8787 设备内 hdc；下载与安装过程中设置页显示当前步骤、总下载量、已下载量和速度（每 250ms 刷新）。
- **API Key**：在 DSH 界面「添加 API Key」中填入，保存在设备内 `.dsh/.credentials.yaml` 的 `DEEPSEEK_API_KEY`；仓库与种子不包含任何 key。
- **CUA 宿主桥**（模拟器或 USB 真机开发时）：在 Mac 上运行 `node tools/cua-host-bridge.mjs`（默认 `127.0.0.1:8790`，hdc 目标 `127.0.0.1:16555`），再执行 `hdc -t 127.0.0.1:16555 rport tcp:8790 tcp:8790`；设备内插件即可通过该桥调用 `uitest`/`uinput`。真机请用 `CUA_HDC_TARGET=<key>` 指定 hdc 目标（详见 [docs/PLUGINS.md](docs/PLUGINS.md)）。
- **模型默认值**：当前随包 DSH 0.4.1-alpha.2 的 `@deepseek-ai/dsh-base` 默认 `agent-default-model: deepseek-official / deepseek-flash`，内置官方模型目录；不再需要旧版 `llm-deepseek` / `agent-default-model` 覆写，也移除了会触发校验失败的 `imageMaxBytes` 字段。
- **文件删除**：0.3.0 的 `dsh-tool-fs` 默认 `applyPatch = edit = true`；`standard` / `ptc` / `cordis` 等预设自带 `apply_patch`（`*** Delete File:` / `Move to:`），不再需要旧版整段 preset 覆写；`minimal` 仍只读。
- **自调试端口 8787**：应用启动即监听；USB 纯调试需在设备上执行 `hdc tmode port 8710` 让设备内 hdc 回连，或开启无线调试。
- **沙箱限制**：HarmonyOS 应用不允许 `exec`，因此 DSH 的 `bash` 工具会报 `spawn bash ENOENT`/`EACCES`；这是平台限制，可用 Terminal 面板或 `/sh` 端点完成设备命令。

## 升级到 dsh 0.4.0 的兼容性要点

- 应用启动 libnode 时保留 `--expose-internals`；`node-addon-require-builtin` 没有 OHOS 预编译包，payload 内为它加了 JS fallback（`createRequire(__filename)` 加载 `internal/*`），日志会出现 `[require-builtin] native binding unavailable ... using --expose-internals JS fallback`，属预期。
- DSH 0.4.0 的 `dsh-session-persistence-jsonl` 的 `node:fs/promises` 导入新增了 `rename` 等符号；`bootstrap.js` 的 `patchSessionLink()` 改为按实际 import 符号动态拼装 shim（把 `link` 换成 `copyFile`），不再依赖固定导入形态。
- `sharp` 使用旧 payload 的 OHOS `openharmony-arm64` dlopen 补丁（`libsharp_ohos.so`，从 `DSH_SHARP_NODE` 或应用 libs 目录加载）；`@img/colour` 纯 JS 包必须保留。
- `dsh-attachment-local` 的 OHOS 路径修复、`node-addon-system` 的 `flock` 空锁、`node:fs` 的 `link → copy` 语义由 `bootstrap.js` 在运行时幂等应用。
- payload 中已移除 macOS/Windows 专用的大体积二进制（darwin `sharp`、`sherpa-onnx`、`libreoffice-kit`、`sharp-wasm32` 等），并移除自包含的 `@deepseek-ai/dsh` 包层；v0.2.5 实际文件 42,889 个，v0.2.10 的 `@deepseek-ai/dsh@0.4.0-rc.1` 负载为 43,283 个文件（110,753,200 字节），v0.2.11 的 `@deepseek-ai/dsh@0.4.0-rc.2` 负载为 43,291 个文件（110,755,968 字节），v0.2.12 的 `@deepseek-ai/dsh@0.4.1-alpha.1` 负载为 43,501 个文件（111,180,768 字节），v0.2.14 的 `@deepseek-ai/dsh@0.4.1-alpha.2` 负载为 43,635 个文件（111,613,842 字节）。`0.4.1-alpha.1` / `alpha.2` 仍声明 Node `^24.22.3 || >=26.13.1`，本应用沿用 libnode 26.13.0；模拟器实测启动、插件树与工具调用正常（Core 未因此阻断）。
- DSH 0.4.0 移除了 workflow / Ralph 相关包（官方 workflow-ralph-removal 迁移指南）。旧版保存的整份预设（`cordis.patch.yml` 中如 `model-workflow-ptc` / `workflow-ptc` / `tool-workflow` 行）会让 0.4.0 在挂载预设时报 `never started` 并导致新建会话失败、输入框反复闪动；v0.2.7 的 `bootstrap.js` 会在启动时按插件包名幂等清理这些旧行、`workflowEngine` 隔离/注入与 `toolOrder` 项，并清理旧 profile 依赖中的已移除包，其余配置不动。

## 已知限制

- 应用沙箱内不能 `exec`；DSH 的直接子进程工具（如 `bash`）仍不可用；默认「智能体模式」的 PTC `run_code` 及绑定工具由 v0.2.13 的 `worker_threads` 补丁支持（不走 appspawn）。依赖 ripgrep 的 `glob` 等子工具仍受此限制；`web_search` 本身走 DSH web provider/原生 fetch，不依赖子进程。
- 以图搜图的 `image.source` 需是可直接访问的图片 URL（或对话内图片）；跨源重定向（如 WordPress 图床 301 到独立域名）会被 DSH `web_fetch` 的跨源重定向策略拒绝并令 DeepSeek API 报 `HTTP 400: unable to fetch image from 'image.url'`。换无重定向的直达 URL 后正常。
- 调试签名：预签名只能装在 Profile 登记过 UDID 的设备上；公开分发请用你自己的签名或按上文用 DevEco 自动签名。
- 需要 JIT：`ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY` 是 V8 JIT 必需的受限 ACL；若缺少或开启「坚盾守护模式」，启动时 V8 会以 `SIGTRAP` / `Check failed: 12 == (*__errno_location()).` 退出。修改 `module.json5` 后必须**重启 DevEco Studio** 再勾选自动签名，才能把该 ACL 写进调试 Profile（详见 `docs/PERMISSIONS.md`）。
- ArkWeb 的文件预览兼容补丁需在启动日志看到 `resource protocol patch applied`；若缺失会有「文件资源服务不可用」。
- PiP 小窗尺寸由系统 WMS 决定；应用按比例自绘状态卡。
- 0.3.0 移除了旧版 `llm-deepseek` 的 `imageMaxBytes` schema，并更换了标准预设里的部分 tool 插件；v0.2.3 的 `bootstrap.js` 会自动迁移已有 `cordis.patch.yml` 中的这些旧字段（保留其余用户配置）。0.4.0 移除 workflow / Ralph 后，v0.2.7 会进一步清理旧预设里的对应插件行、`workflowEngine` 配置与 `toolOrder` 项；若还保留其他版本不认的字段，仍以启动日志为准再扩展迁移。
- **CUA 限制**：当前 `dsh-cua-harmonyos` 只操作当前屏幕/前景应用；`getApp`/`listWindows` 是单一虚拟设备屏幕，不提供后台应用多窗口独立控制。截图由应用内 `@ohos.screenshot.capture` 完成；UI 树与输入动作依赖 `uitest`/`uinput` 所在的调试通道（模拟器宿主桥，或真机上 8787 `/sh` 已连通的设备内 hdc），普通未开调试设备上无法获得这两项能力。
- **插件安装限制**：`execa-ohos.js` 只支持自包含 bundle（或本地目录/tarball），不递归解析 npm 依赖、不处理 build scripts，也不支持 `git` 依赖；依赖需已在 profile `node_modules` 或随 tarball 打包在包内 `node_modules/`（例如 `dsh-opencode-go-0.7.4-ohos-bundle.tgz`）。参数与日志兼容原版 plugin-manager，失败时会写 `.plugin-manager/logs/`。
- **应用内更新限制**：更新检测和下载走应用所在设备的网络；下载控制（停止/继续/删除）与增量清单只作用于下载阶段，安装阶段仍需把完整 HAP 写入设备。安装通道为模拟器 `tools/cua-host-bridge.mjs` 的 `/install-hap`，或真机 8787 `hdc=ok` 时的原生 hdc 文件协议（串行 WAKEUP/CHECK、256 KiB 块；失败自动回退 12 KiB base64 分块并检查哨兵），写入后先用设备 `sha256sum` 核对远端 SHA-256，一致才 `bm install -r`。两条通道都不可用时仍可检测版本，但界面会提示更新失败。v0.2.9 修复了真机 `HdcClient.pushFile` 的 `fs.readSync` 偏移问题（此前每块都重复读文件头，283 MB 上传全为首块副本）；MatePad Mini 已实测原生上传约 2.2 秒、远端摘要一致，并从修复版 v0.2.9 应用内更新到 mock v0.2.10 成功（42.3 MB / 270.2 MB 时 123.0 MB/s，约 6 秒安装完成）。v0.2.6/v0.2.7 的旧客户端没有远端校验，遇到 `9568320 no signature file` 时请先用电脑 `hdc install -r`（或宿主桥）安装一次最新版；v0.2.8/v0.2.9 虽会先发现远端 SHA-256 不符并回退到约 85 KB/s 的 base64（50 多分钟），同样建议先用电脑安装一次，后续更新再走应用内流程。模拟器无 `hdcd`，原生协议与回退链路另用本地 mock hdcd 做协议级验证；自定义源夹具返回的更高版本号仅用于测试，不是正式发布版本。更新进度回调通过 `UpdateProgress`（`step` / `detail` / `download` / `total` / `speed` / `percent` 等）在 `Shell.ets` 的进度卡片中展示。
- API key 仅保存在本机应用沙箱；卸载应用会清除。

## 许可证与第三方声明

本项目采用 **MIT + No Claude License (MITNC-1.0)**，SPDX：`LicenseRef-MITNC-1.0`。它是以 MIT 为基础、增加对 Anthropic PBC 及其关联方使用/训练的排除条款的**源码可获取（source-available）**许可证，并非 OSI 认可的开源许可证。完整条款见 [LICENSE](LICENSE)；使用、复制、修改、分发即表示你接受其中第 2 条的限制。

- 本项目源码的版权：Copyright (c) 2026 dengxiangtian114-cloud；MITNC 模板版权：Copyright (c) 2026 The Shop。
- 负载/依赖中的 `@deepseek-ai/dsh` 及其 npm 依赖、Node.js/libnode、`@fellow99/node-bridge` / `@fellow99/node-runtime`、`sharp`/libvips 及原生库等分别适用各自许可证（主要为 MIT / Apache-2.0 / BSD / LGPL 等）；使用或再分发 Release 二进制前请阅读对应许可证文件。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 自身的限制条款不改变第三方组件原有许可证；如需商业/公开分发，请核对这些组件的许可义务。

## 文档

- [CHANGELOG.md](CHANGELOG.md) — 版本更新内容（v0.2.14 / v0.2.13 / v0.2.12 / v0.2.11 / v0.2.10 / v0.2.9 / v0.2.8 / v0.2.7 / v0.2.6 / v0.2.5 / v0.2.4 / v0.2.3 / v0.2.2 / v0.2.1 / v0.2.0 / v0.1.0）
- [docs/PLUGINS.md](docs/PLUGINS.md) — 随包插件、最小种子、CUA provider、插件安装 shim 与兼容性
- [docs/PERMISSIONS.md](docs/PERMISSIONS.md) — 权限、ACL 与 JIT 必需权限
- [docs/SELF-DEBUG.md](docs/SELF-DEBUG.md) — 设备内自调试、平台补丁与 0.3.0 升级排障
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — 第三方组件许可提示
- [tools/update-fixture/README.md](tools/update-fixture/README.md) — 应用内更新夹具（构建 mock 版本、启动 Release API、模拟器验证步骤与预期结果）

## 致谢

- [DeepSeek Harness](https://github.com/deepseek-ai/dsh)（MIT）
- [@fellow99/node-bridge](https://ohpm.openharmony.cn/) / `node-runtime`（HarmonyOS Node 运行时桥接）
- sharp / libvips 及所有开源组件作者
