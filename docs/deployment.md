# 安装、发布与回退

## 获取应用

从 [预览版下载页](https://github.com/zde2071-blip/DeskLeaf/releases) 取得同一版本的 `DeskLeaf-<version>-macOS.zip` 和 `SHA256SUMS`。在这两个文件所在的目录运行 `shasum -a 256 -c SHA256SUMS`。解压后将 `DeskLeaf.app` 放进 `/Applications` 或 `~/Applications`。运行后在菜单栏找叶子。通过设置底部检查版本。

本预览包使用本地签名，未使用 Apple Developer ID，也没有经过公证。macOS 可能拦截下载的应用。可以选择从源码构建，保留系统安全设置。[Apple 公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## 从源码打包

```sh
scripts/check.sh
scripts/build.sh
scripts/verify-release.sh
open dist/DeskLeaf.app
```

构建脚本为 Apple 芯片和 Intel 编译主程序与命令行助手，合并切片，生成图标并打包可选扩展。签名顺序为助手、应用。输出位于 `dist/`。校验脚本会重新解压并检查 SHA-256、版本、双架构、嵌套签名、助手、静态资源和诊断启动。

## 升级和数据

1. 保存未提交的工作。等待进行中的切换完成，退出旧版。如果需要从程序坞找回窗口，使用「显示全部窗口」。
2. 备份旧应用和 `~/Library/Application Support/DeskLeaf/` 下的场景文件到当前用户的私有目录。勿把备份放入代码仓库。
3. 用新版替换应用，保持原安装位置。第一次从 Finder 启动时检查 [辅助功能](https://support.apple.com/zh-cn/guide/mac-help/mh43185/mac) 和 [自动化](https://support.apple.com/en-cn/guide/mac-help/mchl07817563/mac) 授权。程序路径或签名改变时，系统可能要求再次允许。
4. 场景库版本 1 在读取时迁移到内存，首次写入前将原内容放入 `library.v1.json`。此后的单次文件备份为 `library.previous.json`。变更前重复存在的窗口优先属于在用的场景，其他场景保留独立恢复线索。
5. 选择两个示例场景核对普通切换与普通桌面。若启用了可选扩展，程序位置变更后请在设置中重新启用，再到浏览器扩展页重新加载。

### 回退

退出新版。单独保存最新应用和场景库，避免覆盖升级后的新资料。换回原应用，将配套备份中的 `library.json` 复制到数据目录。回到 0.1.0 时可用 `library.v1.json` 的副本。旧版无法读取新版场景库。在确认回退成功前保留两套备份。

### 权限和异常

- 看不到可管理窗口时，检查授权、系统全屏、当前 Space 和始终显示列表。
- 浏览器标签缺失时检查自动化权限，部分特殊页只能保留原窗口。会话文件补全是可选项。
- 文件迁移后，重新打开原文档或在管理中心移除无法恢复的项目。普通桌面也可单独编辑。
- 设置里的「标签休眠」只登记选定浏览器的本机助手。关闭后可在浏览器移除扩展。需要彻底移除时先停用，退出应用后再按需清理 `DeskLeaf Tab Sleep` 文件夹和本机数据。

## 维护者发布

应用标识 `io.github.zde2071-blip.DeskLeaf`。同步更新 `Resources/Info.plist` 的版本与构建号和 `Resources/Browser/manifest.json` 的版本。先运行本机检查与解包验证。推送经授权的源码，核对同一提交的 macOS 工作流。经明确发布授权后以该提交创建预发布，附当前的 macOS ZIP 与校验文件。重新下载并检查签名、版本、架构与校验值。不要上传真实的场景数据、日志、签名材料或个人截图。本版本独立发布，仓库里的旧工作区插件不参与构建。
