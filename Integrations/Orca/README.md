# DeskLeaf for Orca

**可选联动** · [English below](#english)

在同一台 Mac 上运行 Orca 和 DeskLeaf。支持的 Orca 版本从 1.4.272 起。独立应用不依赖这个插件。选择开启时，请避免让两个桌面管理插件同时控制同一个工作区。

1. 将 `DeskLeaf.app` 放进 `~/Applications` 或 `/Applications`。打开应用，先在菜单栏创建场景并验证切换。
2. 从 GitHub Releases 下载并解压 `DeskLeaf-0.1.0-Orca.zip`，或在本仓库的 `Integrations/Orca` 中运行 `orca plugin validate .` 和 `orca plugin install .`。安装压缩包时请在解压出的 `Orca` 目录内执行这两个命令。
3. Orca 会展示权限和绑定本次文件内容的授权命令。核对来源和权限后，再决定是否执行该命令。没有授权时插件不会运行。
4. 在 Orca 侧栏打开 **DeskLeaf**。选择工作区，选择进入时要恢复的场景。关联立即保存，下次切入时生效，也可点「立即切换」。选择「不自动切换」可解除关联。

插件运行在 Orca 主机的可信 Node.js 工作进程中，拥有当前用户的本机访问能力。它订阅工作区变化，以工作区 ID 的哈希为键在插件自己的存储中保存场景 UUID。它只调用应用包内的 `deskleafctl list` 和 `deskleafctl switch UUID --from-orca`。切换时保留 Orca 窗口。命令行输出不含场景内的文件路径和标签地址。

安装后默认没有绑定。初次订阅、同一工作区内的终端重命名和未绑定工作区不执行切换。应用未启动或场景已删除时，先检查菜单栏，之后刷新侧栏。插件不会尝试远程控制其他 Mac。

## English

Run the desktop app and Orca 1.4.272 or newer on the same Mac. Put DeskLeaf in `~/Applications` or `/Applications` and create at least one scene. Use only one desktop manager for a given workspace.

In this folder, or in the extracted `Orca` folder from the release, run `orca plugin validate .` and `orca plugin install .`. Inspect the publisher, requested access and content fingerprint before approving the exact command Orca prints. The trusted Node.js worker runs with your local account’s access. It reads workspace context and writes its own storage. The scene picker uses the bundled CLI. Never copy approval fingerprints between installations.

Open **DeskLeaf** in the Orca sidebar and choose a scene. Bindings take effect on the next visit. Press **Switch to** to try one immediately or choose **Automatic switching off** to unlink. The worker checks that the workspace is still current before switching, ignores terminal renames and leaves Orca visible. It never starts a remote desktop session.
