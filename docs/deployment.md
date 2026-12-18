# 安装、发布与回退

版本号和构建号在 `Resources/Info.plist`，插件版本在 `Integrations/Orca/orca-plugin.json`。菜单栏 → 设置底部可以检查应用版本。应用标识为 `io.github.zde2071-blip.DeskLeaf`。

## 从源码交付

```sh
scripts/check.sh
scripts/build.sh
scripts/verify-release.sh
open dist/DeskLeaf.app
```

构建脚本交叉编译 Apple 芯片与 Intel 两个切片，合并主程序和内置 CLI，生成应用图标，再对辅助程序与整个应用做本地签名。输出包括 `dist/DeskLeaf.app`、`dist/DeskLeaf-<version>-macOS.zip`、`dist/DeskLeaf-<version>-Orca.zip` 和 `dist/SHA256SUMS`。验证脚本重新解压归档并检查校验和、版本、架构、嵌套签名、诊断启动和插件源文件。

本地签名不包含 Apple Developer ID 和公证。下载副本可能被 macOS 拦截，可在本机从源码构建。不要关闭 Gatekeeper。代码签名或应用位置变化时，系统可能要求重新允许辅助功能和自动化。

## 安装和升级

1. 核对 GitHub Releases 中对应版本的文件名与 SHA-256。完整下载两个包和校验文件后，在同一目录运行 `shasum -a 256 -c SHA256SUMS`。
2. 需要升级时先点「显示全部窗口」并退出旧版。备份 `~/Library/Application Support/DeskLeaf/` 到当前用户可访问的私有目录，保留原应用副本。
3. 解压应用，放到 `/Applications` 或 `~/Applications`。双击应用，点菜单栏叶子。在系统设置中完成所需权限。插件另见 [Orca 安装说明](../Integrations/Orca/README.md)。
4. 用测试场景切换一次，验证恢复、保存和退出。助手在后台执行的 `--doctor` 仅代表该进程的诊断结果，Finder 启动时的授权需单独核对。

## 公开发布

在工作区无未提交文件、检查通过后，核对发布提交与远端 main 一致。为该提交打与版本相符的注释标签，发布应用、可选插件、校验文件和范围说明。标明预发布状态、签名情况和真实环境验证范围。GitHub Actions 只执行隔离验收和打包验证，不自动发布或访问签名密钥。

## 回退

先展开可恢复的窗口并退出应用，备份现有数据。恢复旧版应用和与它匹配的备份。若场景库损坏且没有完整副本，在应用关闭时保留损坏文件，检查 `library.previous.json` 可读后再复制为 `library.json`。只还原场景文件，避免复用旧的命令请求。恢复后检查文件权限与当前版本。卸载时先解除可选联动、展开窗口再退出。应用和本地场景数据可分别移除。
