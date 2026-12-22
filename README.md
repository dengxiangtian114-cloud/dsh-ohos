# dsh-ohos

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)
[![Release](https://img.shields.io/badge/release-v0.1.0-blue.svg)](https://github.com/dengxiangtian114-cloud/dsh-ohos/releases)

把 [DeepSeek Harness (dsh)](https://github.com/deepseek-ai/dsh) 装进 HarmonyOS / OpenHarmony 设备的 ArkTS 外壳：
应用内嵌 libnode 运行 `dsh web`，用 ArkWeb 呈现界面，并提供 Agents Anywhere 面板、终端、设备内自调试（8787）和后台画中画状态浮窗。

- **应用版本**：v0.1.0（`versionName: 0.1.0`）
- **内置 dsh**：`@deepseek-ai/dsh@0.3.0-rc.4`（随 Release 的 payload 包提供）
- **目标系统**：HarmonyOS / OpenHarmony API 26（arm64）。外壳已在 `OpenHarmony 7.0.0.130` 平板与 `OpenHarmony 7.0.0.111` 手机上运行；v0.1.0 内置的 dsh 0.3.0-rc.4 在 DevEco Studio 的 HarmonyOS 7.0.1 模拟器上完成全新安装验证
- **应用包名**：`com.xiang.matepadshell`（可在 `AppScope/app.json5` 修改）
- **许可证**：MIT + No Claude License (MITNC-1.0)，见 [LICENSE](LICENSE)

> **通用版不含任何 API Key、模型服务账号或 Agents Anywhere 账号密码。**
> 首次启动后在 DSH 界面中填入自己的 DeepSeek API Key；Agents Anywhere 登录在 Agents 页面手动完成。
> 模型默认走 DeepSeek 官方 provider（`deepseek-official` / `deepseek-flash`），不带 `dsh-opencode-go` 等第三方模型插件。

## v0.1.0 实测记录（2026-12-22）

在 macOS 上用 DevEco Studio 自带模拟器（HarmonyOS 7.0.1，API 26，arm64）全新安装、全新数据目录验证：

1. **冷启动**：解包 payload（42,620 个文件）、加载 libnode 26.13.0、`sharp` 探测成功（`vips 8.18.7 / sharp 0.35.5`）、`flock`/`link`/附件/ArkWeb resource URL/require-builtin 垫片全部生效，`dsh web` 监听 3081，`runCli settled`；无 `credentials-local`、`llm-deepseek` 等启动错误。
2. **Web UI**：外部 Chrome 经端口转发打开 `http://127.0.0.1:3081`，完成预览提示→选择工作区（应用沙箱 `tmp`）→填写 DeepSeek API Key。
3. **模型调用**：`DeepSeek-V4.1-Flash`（`deepseek-flash`）可列出并对话；提示“请只回复 OK”，1 秒返回 `OK`。
4. **文件工具**：提示用 `write` 创建 `emu_probe.txt`、再用 `apply_patch`（`*** Delete File:`）删除；工具调用与回复 `DONE` 均正常（DSH 0.3.0 默认开启 `apply_patch`）。
5. **已知限制**：应用沙箱禁止 `exec`，DSH 内置 `bash` 工具不可用；需要命令时使用应用内 Terminal 或 8787 自调试通道。

> 上游 dsh 本身支持 Linux / macOS / Windows 的 Node 环境；本项目交付的是 HarmonyOS 客户端，以上为实际测试范围。

## Release 资产（v0.1.0）

源码仓库不存放大二进制；以下文件发布在 [Releases](https://github.com/dengxiangtian114-cloud/dsh-ohos/releases/tag/v0.1.0)：

| 资产 | 用途 |
|---|---|
| `dsh-ohos-v0.1.0-unsigned.hap` | 未签名的应用包（约 280 MB）。需用 DevEco Studio 自动签名后再安装，见下文 |
| `dsh-payload-0.3.0-rc.4-ohos-arm64.tar.gz` | 裁剪并打好 OHOS 补丁的 dsh 负载（109,556,024 字节）；保存为 `entry/src/main/resources/resfile/dsh/dsh-payload.tar.gz` |
| `dsh-native-libs-v0.1.0-arm64.tar.gz` | `entry/libs/arm64-v8a/` 的 59 个原生库（sharp/libvips 等，解压到该目录） |
| `dsh-user-seed-v0.1.0.tar.gz` | 干净用户种子（空 `.credentials.yaml`、2 个插件、`tablet-self` 技能）；保存为 `entry/src/main/resources/resfile/dsh-user.tar.gz` |
| `SHA256SUMS` | 上述资产的 SHA-256 校验和 |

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
   V=v0.1.0
   BASE=https://github.com/dengxiangtian114-cloud/dsh-ohos/releases/download/$V
   curl -LO $BASE/dsh-payload-0.3.0-rc.4-ohos-arm64.tar.gz
   curl -LO $BASE/dsh-native-libs-v0.1.0-arm64.tar.gz
   curl -LO $BASE/dsh-user-seed-v0.1.0.tar.gz
   curl -LO $BASE/SHA256SUMS
   shasum -a 256 -c SHA256SUMS 2>/dev/null || sha256sum -c SHA256SUMS
   cp dsh-payload-0.3.0-rc.4-ohos-arm64.tar.gz entry/src/main/resources/resfile/dsh/dsh-payload.tar.gz
   cp dsh-user-seed-v0.1.0.tar.gz entry/src/main/resources/resfile/dsh-user.tar.gz
   mkdir -p entry/libs/arm64-v8a
   tar -xzf dsh-native-libs-v0.1.0-arm64.tar.gz -C entry/libs/arm64-v8a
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

下载 `dsh-ohos-v0.1.0-unsigned.hap` 后，可在 DevEco Studio 的「项目结构 → 签名配置」中配置签名项目，或把 HAP 放到已配置好签名的工程里执行签名工具。没有签名配置的 HAP 不能直接安装到 HarmonyOS 设备；模拟器在开发者模式下可接受未签名 HAP（本次测试即如此）。

## 功能概览

| 模块 | 说明 |
|---|---|
| 主界面 | `entry/src/main/ets/pages/Shell.ets`：左侧栏（dsh-ohos / Agents / Terminal），底部核心启停与画中画开关；DSH 页面载入 `127.0.0.1:3081` |
| Agents Anywhere | WebView 打开 `https://web.agents-anywhere.com/`，仅注入浅色主题；不携带账号密码、自动登录脚本 |
| Terminal / 自调试 | `entry/src/main/ets/agent/SelfDebug.ets` 在 `127.0.0.1:8787` 提供 `/info` `/shot` `/sh` `/debug` `/log` `/agentstate` 等端点；设备内命令经内部 hdc 通道到 `127.0.0.1:8710` |
| 核心启停 | `entry/src/main/ets/entryability/EntryAbility.ets` + `resfile/node/bootstrap.js`：worker 启动 `dsh web`，控制口 `127.0.0.1:3999/__core/{status,start,stop}` |
| 后台运行 | 退后台申请 `dataTransfer` 连续任务并续期；回前台释放 |
| 画中画浮窗 | 系统 PiP 小窗显示 DSH 状态（空闲 / 运行中 / 等待审批 / 完成），回前台自动关闭；不依赖受限悬浮窗权限 |
| 文件预览 | `bootstrap.js` 的 `patchResourceAddress()` 修复 ArkWeb 对 `dsh-resource:` URL 的解析差异，避免「文件资源服务不可用」 |
| 随包插件 | `dsh-pip-status`、`@agents-anywhere/dsh-bridge-next@2.1.0`（后者用 profile 的 `compatibility.json` 允许运行在 0.3.0-rc.4） |

## 仓库结构

```text
├── AppScope/                              # 应用级配置与图标（v0.1.0）
├── entry/
│   ├── libs/arm64-v8a/                    # 原生库（从 Release 资产恢复，不入库）
│   ├── src/main/ets/                      # ArkTS：Shell、EntryAbility、PiP、RPC、HdcClient、Terminal
│   ├── src/main/cpp/                      # libpipdraw.so（PiP 画布）
│   └── src/main/resources/resfile/
│       ├── node/bootstrap.js              # 运行时 OHOS 平台补丁（幂等）
│       ├── dsh/dsh-payload.tar.gz         # 预构建 dsh 负载（Release 资产恢复）
│       └── dsh-user.tar.gz                # 干净用户种子（Release 资产恢复）
├── docs/                                  # 权限、插件、自调试文档
├── scripts/patch-libnode.py               # libnode 体积/依赖修补辅助脚本
├── oh-package.json5 / oh-package-lock.json5
├── build-profile.json5                    # 不含个人签名配置
└── LICENSE                                # MITNC-1.0
```

## 首次运行与配置

- 首次启动会把 `dsh-user.tar.gz` 解到应用沙箱 `.dsh/`；种子包含干净的 `profiles/web/cordis.patch.yml`（仅 `ui-chat transcriptView: verbose`）、空 `.credentials.yaml`（mode 600）、`profiles/web/package.json`、`profiles/web/compatibility.json`、两个插件及最小依赖 `profile-deps/`、`skills/tablet-self/SKILL.md`。
- **API Key**：在 DSH 界面「添加 API Key」中填入，保存在设备内 `.dsh/.credentials.yaml` 的 `DEEPSEEK_API_KEY`；仓库与种子不包含任何 key。
- **模型默认值**：DSH 0.3.0 的 `@deepseek-ai/dsh-base` 默认 `agent-default-model: deepseek-official / deepseek-flash`，内置官方模型目录 `DeepSeek-V4.1-Flash` 与 `DeepSeek-V4-Pro`；不再需要旧版 `llm-deepseek` / `agent-default-model` 覆写，也移除了会触发 0.3.0 校验失败的 `imageMaxBytes` 字段。
- **文件删除**：0.3.0 的 `dsh-tool-fs` 默认 `applyPatch = edit = true`；`standard` / `ptc` / `cordis` 等预设自带 `apply_patch`（`*** Delete File:` / `Move to:`），不再需要旧版整段 preset 覆写；`minimal` 仍只读。
- **自调试端口 8787**：应用启动即监听；USB 纯调试需在设备上执行 `hdc tmode port 8710` 让设备内 hdc 回连，或开启无线调试。
- **沙箱限制**：HarmonyOS 应用不允许 `exec`，因此 DSH 的 `bash` 工具会报 `spawn bash ENOENT`/`EACCES`；这是平台限制，可用 Terminal 面板或 `/sh` 端点完成设备命令。

## 升级到 dsh 0.3.0 的兼容性要点

- 应用启动 libnode 时保留 `--expose-internals`；0.3.0 引入的 `node-addon-require-builtin` 没有 OHOS 预编译包，payload 内为它加了 JS fallback（`createRequire(__filename)` 加载 `internal/*`），日志会出现 `[require-builtin] native binding unavailable ... using --expose-internals JS fallback`，属预期。
- `sharp` 使用旧 payload 的 OHOS `openharmony-arm64` dlopen 补丁（`libsharp_ohos.so`，从 `DSH_SHARP_NODE` 或应用 libs 目录加载）；`@img/colour` 纯 JS 包必须保留。
- `dsh-attachment-local` 的 OHOS 路径修复、`node-addon-system` 的 `flock` 空锁、`node:fs` 的 `link → copy` 语义由 `bootstrap.js` 在运行时幂等应用。
- payload 中已移除 macOS/Windows 专用的大体积二进制（darwin `sharp`、`sherpa-onnx`、`libreoffice-kit` 等），并移除自包含的 `@deepseek-ai/dsh` 包层；实际文件约 42620 个。

## 已知限制

- 应用沙箱内不能 `exec`；DSH `bash` 工具不可用（替代：Terminal / 8787 `/sh` 端点）。
- 调试签名：预签名只能装在 Profile 登记过 UDID 的设备上；公开分发请用你自己的签名或按上文用 DevEco 自动签名。
- 需要 JIT：`ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY` 是 V8 JIT 必需的受限 ACL；若缺少或开启「坚盾守护模式」，启动时 V8 会以 `SIGTRAP` / `Check failed: 12 == (*__errno_location()).` 退出。修改 `module.json5` 后必须**重启 DevEco Studio** 再勾选自动签名，才能把该 ACL 写进调试 Profile（详见 `docs/PERMISSIONS.md`）。
- ArkWeb 的文件预览兼容补丁需在启动日志看到 `resource protocol patch applied`；若缺失会有「文件资源服务不可用」。
- PiP 小窗尺寸由系统 WMS 决定；应用按比例自绘状态卡。
- 0.3.0 移除了旧版 `llm-deepseek` 的 `imageMaxBytes` schema；升级后请使用上面的最小种子，不要继续使用 0.2.2 的旧 `cordis.patch.yml`。
- API key 仅保存在本机应用沙箱；卸载应用会清除。

## 许可证与第三方声明

本项目采用 **MIT + No Claude License (MITNC-1.0)**，SPDX：`LicenseRef-MITNC-1.0`。它是以 MIT 为基础、增加对 Anthropic PBC 及其关联方使用/训练的排除条款的**源码可获取（source-available）**许可证，并非 OSI 认可的开源许可证。完整条款见 [LICENSE](LICENSE)；使用、复制、修改、分发即表示你接受其中第 2 条的限制。

- 本项目源码的版权：Copyright (c) 2026 dengxiangtian114-cloud；MITNC 模板版权：Copyright (c) 2026 The Shop。
- 负载/依赖中的 `@deepseek-ai/dsh` 及其 npm 依赖、Node.js/libnode、`@fellow99/node-bridge` / `@fellow99/node-runtime`、`sharp`/libvips 及原生库等分别适用各自许可证（主要为 MIT / Apache-2.0 / BSD / LGPL 等）；使用或再分发 Release 二进制前请阅读对应许可证文件。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 自身的限制条款不改变第三方组件原有许可证；如需商业/公开分发，请核对这些组件的许可义务。

## 文档

- [docs/PLUGINS.md](docs/PLUGINS.md) — 随包插件、最小种子与兼容性
- [docs/PERMISSIONS.md](docs/PERMISSIONS.md) — 权限、ACL 与 JIT 必需权限
- [docs/SELF-DEBUG.md](docs/SELF-DEBUG.md) — 设备内自调试、平台补丁与 0.3.0 升级排障
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — 第三方组件许可提示

## 致谢

- [DeepSeek Harness](https://github.com/deepseek-ai/dsh)（MIT）
- [@fellow99/node-bridge](https://ohpm.openharmony.cn/) / `node-runtime`（HarmonyOS Node 运行时桥接）
- sharp / libvips 及所有开源组件作者
