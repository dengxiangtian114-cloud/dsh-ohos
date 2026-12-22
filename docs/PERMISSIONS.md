# 权限清单（API 26 / MatePad Mini）

数据源：OpenHarmony `security_access_token` 的 `permission_definitions.json`（1187 条）与设备实际 `bm dump -n com.xiang.matepadshell` 回读。

## 判定规则

- APL 为 `normal` 的第三方应用只能拿 `availableLevel=normal` 且 `availableType=NORMAL` 的权限；
  `system_basic` / `system_core` 或 `availableType` 为 SYSTEM/MDM/SERVICE/ENTERPRISE_NORMAL 的权限需要 ACL，
  本应用 debug profile 的 `allowed-acls` 为空 → 声明后装包直接失败（`9568289 ... grant request permissions failed`）。
- 设备适用：`deviceTypes` 为空（=全设备）、含 `tablet`、或为 `general`（=全平台通用）。

## 结论

- 平板可声明的普通权限共 **72** 个 = **53 个 system_grant + 19 个 user_grant**（全部已写入 `entry/src/main/module.json5`；外加原有的 `EXEC_PUBLIC_CLI_TOOL`，共 73 条声明）。
- **53 个 system_grant**：声明即授（实测装完 `bm dump` 全为 state 0）。
- 其中 `READ_MEDIA` / `WRITE_MEDIA` 定义里已标 `deprecated: since 22`，仍可声明但属遗留权限。
- **19 个 user_grant**：要在运行时 `abilityAccessCtrl.createAtManager().requestPermissionsFromUser()` 弹窗由用户点「允许」。
  实测 `READ_WRITE_DOWNLOAD_DIRECTORY`：弹「允许“DSH”访问你的“下载”文件夹？」→ 点允许 → state 0（`install -r` 后保留）。
- `ohos.permission.EXEC_PUBLIC_CLI_TOOL`：定义 `deviceTypes=["2in1"]`，平板上 state 恒为 `-1`（`cliManager.execCmd` 报 401 的原因）。
- `bm dump` 当前：54 个 state 0（53 system_grant + 已授的下载目录），19 个 -1（18 个未申请的 user_grant + EXEC_PUBLIC_CLI_TOOL）。

## 19 个 user_grant（需运行时弹窗）

| 权限 | 典型 API |
|---|---|
| READ_WRITE_DOWNLOAD_DIRECTORY | `file.environment` 下载目录（已实测授权） |
| READ_WRITE_DOCUMENTS_DIRECTORY | `file.environment` 文档目录 |
| CUSTOM_SCREEN_CAPTURE | screenshot / 截屏相关 API |
| DISTRIBUTED_DATASYNC | 分布式数据同步 |
| CAMERA / MICROPHONE | camera / audio |
| READ_MEDIA / WRITE_MEDIA / MEDIA_LOCATION | 媒体库 |
| LOCATION / APPROXIMATELY_LOCATION / LOCATION_IN_BACKGROUND | 定位 |
| READ_CALENDAR / WRITE_CALENDAR | 日历 |
| ACTIVITY_MOTION / READ_HEALTH_DATA | 运动/健康 |
| ACCESS_BLUETOOTH / ACCESS_NEARLINK | 蓝牙 / 星闪 |
| APP_TRACKING_CONSENT | 广告追踪 |

## 拿不到（ACL 墙，实测）

- `ohos.permission.SYSTEM_FLOAT_WINDOW`（system_basic）、`ohos.permission.INTERCEPT_INPUT_EVENT`（system_basic）、
  `ohos.permission.CAPTURE_SCREEN`（system_core + SYSTEM）：加进 module.json5 后 `install -r` 失败 9568289。
- 其余 system_basic/system_core 权限（如 `MANAGE_WINDOW_NAMES`、`ACCESS_WHOLE_SCREEN` 等）同理。
- 仅 2in1 的 normal 级权限在平板同样拿不到（state -1）：`EXEC_PUBLIC_CLI_TOOL`、`QUERY_PUBLIC_CLI_TOOL`、
  以及 `ohos.permission.kernel.*`（USB_CAPTURE / NET_RAW / DEBUGGER / ALLOW_DEBUG / IGNORE_LIBRARY_VALIDATION /
  EXEMPT_ANONYMOUS_EXECUTABLE_MEMORY 等）。
- **例外：`ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY`（2026-12-19 实测可用）**。它在定义里
  `availableLevel=system_basic`（API 14+ 从 normal 收紧），是 Node/V8 JIT 必需权限。写进 `module.json5` 的
  `requestPermissions` 后，用 DevEco「文件 → 项目结构 → 签名配置 → 勾选自动生成签名文件 → 继续/确定」重新生成
  调试 Profile，`allowed-acls` 会自动加入该权限（同批还自动加入已声明的 `READ_WRITE_DOCUMENTS_DIRECTORY`、
  `FILE_ACCESS_PERSIST`、`READ_WRITE_DOWNLOAD_DIRECTORY`），实测无需去 AGC 手动申请。
  **坑：改完 module.json5 必须重启 DevEco 再勾自动签名**，否则它按旧 manifest 生成 p7b（`allowed-acls`
  缺该权限），重装后 V8 启动仍会间歇 `SIGTRAP`。判据：`strings <p7b> | grep ALLOW_WRITABLE` 有值，且设备上
  `/data/log/hilog` 不再出现 `Check failed: 12 == (*__errno_location()).` / `Signal:SIGTRAP`。

## 备注

- `GET_NETWORK_INFO` 来自 HAR 依赖 `@fellow99/node-bridge` 的 module.json，不在 entry 的声明里；也会被授。
- 重新编译安装后权限状态保留；换包名/新装则 user_grant 需重新请求。
