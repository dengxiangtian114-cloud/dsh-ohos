# dsh-ohos 插件市场测试夹具

仅用于本地验证 dsh-ohos 的插件市场 / `plugin_manager` 安装链路。夹具包含：

- `server.mjs`：本地 npm registry + 插件索引服务（默认 `127.0.0.1:8801`）
- `packages/`：两个探针 bundle 的源码
  - `dsh-ohos-market-probe`：用于在 DSH 插件页「发现」中通过插件市场 UI 安装
  - `dsh-ohos-model-probe`：用于让 DeepSeek 模型通过 `plugin_manager install_bundle` 自行安装
- `tarballs/`：两个探针的 0.1.0 发布包
- `index.json` 由 server 动态生成，无需提交

## 用法

在 Mac 上启动服务并把端口反向转发进设备：

```bash
node tools/market-fixture/server.mjs &
# 模拟器 target 为 127.0.0.1:16555；真机换成 hdc list targets 中的设备串
hdc -t 127.0.0.1:16555 rport tcp:8801 tcp:8801
```

然后在 DSH 界面中：

1. 打开「插件 → 发现 → 添加索引源」，填写 `http://127.0.0.1:8801/index.json`。
2. 点击 **Ohos Market Probe → 安装**；确认对话框应显示包 `dsh-ohos-market-probe@0.1.0`、registry `http://127.0.0.1:8801/`。
3. 安装完成后点击「立即启用」；「已安装」列表和发现页都应显示已安装。

模型自装路径：在会话中让模型用 `plugin_manager` 工具执行 `install_bundle`，目标为
`dsh-ohos-model-probe@0.1.0`，`registry` 为 `http://127.0.0.1:8801/`。默认的
「工作区内修改」权限模式会对 `plugin_manager` 的每次调用弹出 danger-full-access 审批，
点「允许一次」（或把会话切到完全权限）即可继续。

## 验证点

两个探针是自包含 bundle（无 npm 依赖），bundle patch 分别插入 no-op 插件 `market-probe` /
`model-probe`，`apply()` 启动时向 `$DSH_HOME/payload/node.log` 追加一行：

```text
[market-probe] ACTIVE version=0.1.0 pid=<pid> time=<iso>
[model-probe] ACTIVE version=0.1.0 pid=<pid> time=<iso>
```

可通过宿主桥或设备内 8787 通道查看：

```bash
node -e "fetch('http://127.0.0.1:8790/run?cmd='+encodeURIComponent(\"grep -F '[model-probe] ACTIVE' /data/app/el2/100/base/com.xiang.matepadshell/haps/entry/files/payload/node.log | tail -5\")).then(r=>r.text()).then(console.log)"
```

也可以在宿主侧通过 DSH Web RPC 核对（把 `BASE`/`COOKIE` 换成当前实例）：

```bash
# listBundles: enabled=true, installed=true
# listPlugins: include:market-probe / include:model-probe 的 fiberPhase=active
```

测试自 2026-12-23 在 HarmonyOS 7.0.1 模拟器（2880×1920）验证通过；探针不会被放进
`entry/src/main/resources/resfile/dsh-user.tar.gz` 种子。
