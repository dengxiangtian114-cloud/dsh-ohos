# Third-Party Notices

`dsh-ohos` 自身以 MITNC-1.0（见 `LICENSE`）发布。Release 中的预构建二进制负载同时包含下列第三方组件；
它们继续适用各自的许可证，MITNC 不改变这些组件的许可条件，也不构成对其作者的授权声明。

| 组件 | 位置 | 许可证 / 说明 |
|---|---|---|
| DeepSeek Harness (`@deepseek-ai/dsh@0.3.0-rc.4` 及 npm 依赖) | `dsh-payload-*.tar.gz` | MIT（各包内 LICENSE 文件随负载附带） |
| Node.js / libnode 26.13.0 | `oh_modules/@fellow99/node-runtime`（构建时由 ohpm 恢复）与 HAP | Node.js 为 MIT；随包附带 Node.js 许可证文本 |
| `@fellow99/node-bridge@0.2.0` / `@fellow99/node-runtime@26.13.0` | ohpm 依赖与 HAP | MIT（见包内 LICENSE / README） |
| `@deepseek-ai/dsh-client-*`、`@deepseek-ai/dsh-*` | `dsh-payload-*.tar.gz` | 各包内 LICENSE（多为 MIT / Apache-2.0 / BSD-3-Clause） |
| `sharp@0.35.5`、`libvips`、`librsvg`、`cairo`、`pango`、`glib`、`libheif`、`libx265`、`libaom` 等 | `entry/libs/arm64-v8a/*.so` 与 HAP | 各自原生许可证；其中部分组件（如 libvips/librsvg/cairo/pango 等）通常为 LGPL 系，`x265` 通常为 GPLv2 或商业许可。再分发二进制前请自行核对并履行对应义务（包含许可证与源码/替换要求） |
| `dsh-pip-status`、`@agents-anywhere/dsh-bridge-next@2.1.0` 及其依赖闭包 | `dsh-user-seed-*.tar.gz` / HAP | MIT（见各包 LICENSE） |

说明：

- 负载中的 npm 包及 `entry/libs` 原生库内部均保留其原始 LICENSE/COPYING 文件；本文件仅为汇总提示，
  不替代各组件随附的许可证原文。
- `@fellow99/node-bridge` 自带 `THIRD-PARTY-NOTICES.md` 中部分条目仍为人工确认待办；公开发布二进制前建议完成该清单核对。
- 本项目发布的是调试/开发用途未签名或开发签名 HAP；若用于商业分发，请重新评估全部第三方许可证与签名问题。
