# 应用内更新测试夹具

用于验证 `UpdateManager.ets` 的「检测更新 → 资源比对/分块下载 → 停止/继续/删除 → 校验 → 安装 → 数据保留」全链路。
夹具只在本机运行，返回与 GitHub `releases/latest` 相同的关键字段，并支持 HTTP Range（206）供增量清单下载差异块。

## 1. 构建测试用的新版本 HAP

以当前正式版 `0.2.9 / 1000010` 为基线，测试时把应用版本临时升到 `0.2.10`（`versionCode: 1000011`），构建后复制到 `/tmp`，然后恢复源码版本：

```bash
cd ../../
cp AppScope/app.json5 /tmp/app.json5.keep
sed -i '' 's/"versionCode": 1000010/"versionCode": 1000011/; s/"versionName": "0.2.9"/"versionName": "0.2.10"/' AppScope/app.json5
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH="/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon
cp entry/build/default/outputs/default/entry-default-unsigned.hap /tmp/dsh-ohos-update-mock-0.2.10.hap
cp /tmp/app.json5.keep AppScope/app.json5
```

随后重新构建 0.2.9 正式 HAP，避免把测试版本装到设备上：

```bash
hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon
```

## 2. 生成增量清单（可选）

```bash
python3 tools/make-update-manifest.py \
  --version 0.2.10 \
  --target /tmp/dsh-ohos-update-mock-0.2.10.hap \
  --base <当前设备已装的 signed HAP> \
  --base-version 0.2.9 \
  --out /tmp/update-manifest-0210.json \
  --chunk-size 1048576 --min-chunk 16384 --merge-gap 65536
```

- `--target` 的文件名必须与夹具/Release 返回的资产名一致（`UpdateManager` 会校验 `manifest.target.name`）。
- 不加清单时应用回退到 2 MiB Range 分块；服务端不支持 Range 时回退整包下载。

## 3. 准备设备与端口

- 当前模拟器 target 以 `hd.sh ls` 为准（本轮为 `127.0.0.1:5555`，旧默认 `127.0.0.1:16555`）；先安装 0.2.9 正式 signed HAP，保留已有 DSH 数据。
- 宿主桥需要运行：`node tools/cua-host-bridge.mjs`（默认 `127.0.0.1:8790`，模拟器用 `CUA_HDC_TARGET=<target>`）。
- 端口转发让设备内可访问本机夹具与宿主桥：

```bash
HDC=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc
$HDC -t 127.0.0.1:5555 rport tcp:8800 tcp:8800
$HDC -t 127.0.0.1:5555 rport tcp:8790 tcp:8790
```

## 4. 启动夹具并验证

```bash
PORT=8800 MOCK_VERSION=0.2.10 HAP_PATH=/tmp/dsh-ohos-update-mock-0.2.10.hap \
MANIFEST_PATH=/tmp/update-manifest-0210.json THROTTLE_BPS=300000 NOTES_FILE=/tmp/release-notes.md \
node tools/update-fixture/server.mjs
```

环境变量：`PORT`（默认 8800）、`HAP_PATH`、`MOCK_VERSION`、`MANIFEST_PATH`（可选）、`THROTTLE_BPS`（限速，字节/秒；便于观察进度和测试停止）、`NOTES_FILE`。

在应用中：

1. 点左下角蓝色「设置」（X 图标可关闭）→ 选择「自定义源」（默认 `http://127.0.0.1:8800`）→「检测更新」。
2. 应显示 `发现新版本 v0.2.10（当前 v0.2.9）`，并展示夹具的更新说明；点「阅读更新说明」可在 Markdown 阅读面板中查看。
3. 点「立即更新到 v0.2.10」。进度卡片显示已处理量/总下载量、复用本机字节、实际网络下载字节与 Range 请求数、当前步骤和速度；`files/updates/<name>.part` 持续增长。
4. 点「停止下载」→ 显示「已暂停」，保留 `.part`，出现「继续更新」与「删除下载项」；点「继续更新」从断点续传；再次停止后点「删除下载项」→ `.part` 被清理并显示「已删除下载项」。
5. 全量下载完成后应用做整包 SHA-256 校验（日志/进度为「正在安装更新包」）。模拟器没有 `hdcd`，会提示 `更新包已下载并校验完成，但设备内 hdc 不可用（CONNECT FAIL）；请检查调试通道后重试。`，这是预期；真机 `hdc tmode port 8710` 后由 `HdcClient.pushFile()` 原生文件协议写入 `/data/local/tmp/dsh-ohos-update.hap`（串行原生帧；v0.2.9 起本地顺序读取，失败自动回退 12 KiB base64 并核对哨兵）→ 设备 `sha256sum` 核对远端 SHA-256 一致后 `bm install -r -p`。
6. 若走宿主桥：`GET http://127.0.0.1:8790/install-progress` 返回 active/step/downloaded/total/speed/percent；宿主桥日志出现 `install-hap ok=true ... sha256=...`，应用退出。重新打开后设置页应显示 `dsh-ohos v0.2.9`。
7. 数据保留：v2 用户种子合并保留 `.credentials.yaml`、用户 `cordis.patch.yml` 与 profile bundles；更新后首次启动 `.synced` 的 v2 标记未变，因此不会再次 `user files synced`，这是预期。日志中不出现 `user files synced`。

测试包只用于开发验证，不要上传到 Release；完成后把 `AppScope/app.json5` 恢复为正式版本、删除设备中的测试更新文件（`/data/app/el2/100/base/com.xiang.matepadshell/haps/entry/files/updates/`），并可按需卸载重装正式版清掉测试凭据/探针插件。
