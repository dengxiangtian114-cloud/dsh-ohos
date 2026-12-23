# 应用内更新测试夹具

用于验证 `UpdateManager.ets` 的「检测更新 → 下载 HAP → 校验 → 覆盖安装 → 数据保留」全链路。
夹具只在本机运行，返回与 GitHub `releases/latest` 相同的关键字段。

## 1. 构建测试用的新版本 HAP

测试时把应用版本临时升到 `0.2.3`（`versionCode: 1000004`），构建后复制到 `/tmp`，然后恢复源码版本：

```bash
cd ../../
cp AppScope/app.json5 /tmp/app.json5.keep
sed -i '' 's/"versionCode": 1000003/"versionCode": 1000004/; s/"versionName": "0.2.2"/"versionName": "0.2.3"/' AppScope/app.json5
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH="/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon
cp entry/build/default/outputs/default/entry-default-unsigned.hap /tmp/dsh-ohos-update-mock-0.2.3.hap
cp /tmp/app.json5.keep AppScope/app.json5
```

随后重新构建 0.2.2 正式 HAP，避免把测试版本装到设备上：

```bash
hvigorw --mode module -p product=default -p buildMode=debug -p module=entry@default assembleHap --no-daemon
```

## 2. 准备设备

- 模拟器（当前默认 `127.0.0.1:16555`）先安装 0.2.2 正式 HAP，保留已有 DSH 数据。
- 宿主桥需要运行：`node tools/cua-host-bridge.mjs`（默认 `127.0.0.1:8790`）。
- 端口转发让设备内可访问本机夹具：

```bash
HDC=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc
$HDC -t 127.0.0.1:16555 rport tcp:8800 tcp:8800
$HDC -t 127.0.0.1:16555 rport tcp:8790 tcp:8790
```

## 3. 启动夹具并验证

```bash
node tools/update-fixture/server.mjs
# 可选环境变量：PORT=8800 HAP_PATH=/tmp/dsh-ohos-update-mock-0.2.3.hap MOCK_VERSION=0.2.3 NOTES_FILE=/tmp/release-notes.md
# THROTTLE_BPS=12582912 可限制下载速度（字节/秒），便于观察进度卡片；不设置则全速发送
```

在应用中：

1. 点左下角「设置」→ 选择「自定义源」（默认 `http://127.0.0.1:8800`）→「检测更新」。
2. 应显示 `发现新版本 v0.2.3（当前 v0.2.2）`，并展示夹具的更新说明；点「阅读更新说明」可在 Markdown 阅读面板中查看（`NOTES_FILE` 可放富 Markdown）。
3. 点「立即更新到 v0.2.3」。设置页应逐步显示进度卡片：当前步骤（正在下载更新包 / 正在安装更新包）、总下载量、已下载量（含百分比）、当前下载速度与进度条。用 `THROTTLE_BPS` 限速时可观察到百分比和速度持续刷新；宿主桥 `GET http://127.0.0.1:8790/install-progress` 应同步返回 active/step/downloaded/total/speed/percent。宿主桥日志应出现 `install-hap ok=true ... sha256=...`，应用退出。
4. 重新打开应用（`aa start -b com.xiang.matepadshell -a EntryAbility`），设置页应显示 `dsh-ohos v0.2.3`。
5. 验证数据保留：`pluginManager/listPlugins` 中更新前已装的用户插件仍为 `enabled: true, fiberPhase: active`；`.dsh/.credentials.yaml` 仍存在且非空；模型无需重新填写 API Key。注意：更新后首次启动不会重新同步种子（`.synced` 的 v2 标记未变），因此日志不会出现 `user files synced`，这是预期。

已验证的接口细节：自定义源填 API 根地址（自动拼接 `/repos/dengxiangtian114-cloud/dsh-ohos/releases/latest`）或完整 release API URL 均可；GitHub 直连与 `gh-proxy.com` 镜像分别请求 `api.github.com` 与 `gh-proxy.com` 代理地址。安装阶段在模拟器上由宿主桥 `/install-hap` 执行 `hdc install -r`，真机则需 8787 `hdc=ok` 时由 `bm install -r` 执行。

测试包只用于开发验证，不要上传到 Release；完成后可重新卸载并全新安装 0.2.2，清掉模拟器中的测试凭据和探针插件。
