# 开发与验收

## 运行环境

应用最低支持 macOS 14，使用 SwiftPM、AppKit、SwiftUI、ApplicationServices、Carbon 和系统 AppleScript。无第三方 Swift 包。开发建议 Xcode 16+ 或相应的 Swift 6 命令行工具。综合验收还需要 Python 3 和 Node.js 20.6+。仅验证 Orca 主机接口时需要 Orca CLI。

```sh
swift build -j 3
ORCA_BACKGROUND_LAUNCH=1 .build/debug/DeskLeaf --doctor
scripts/test.sh --filter oneCommonHomepage
scripts/check.sh
```

`scripts/test.sh` 在仅有 Command Line Tools 且自带 Testing.framework 的机器上使用 `.build` 内的兼容路径。脚本不修改系统工具链。需要精确选择一项时可用 `scripts/test.sh --filter oneCommonHomepage`。也可选用 `ORCA_CLI_PATH=/path/to/orca scripts/check.sh` 运行宿主的离线校验。

## 代码入口

| 目录 | 责任 |
| --- | --- |
| `Sources/DeskLeaf` | 菜单栏、快捷键、面板、生命周期、命令收发和仅供调试的离屏渲染 |
| `Sources/LeafCore` | 场景数据、切换状态机、浏览器会话解析、窗口匹配、几何、原子写入 |
| `Sources/LeafMac` | 当前显示器和 Space、辅助功能识别、浏览器元数据、补开和摆放窗口 |
| `Sources/LeafControl` | `deskleafctl` 命令行入口 |
| `Integrations/Orca` | 工作区绑定、侧栏和可选的本机命令桥接 |

`DeskLeafApp` 启动 `DeskLeafDelegate`。面板、快捷键和本地命令调用同一个 `SceneSession`。它通过 `DesktopDriver` 读取当前布局，使用 `WindowMatching` 规划复用或补开，按后到前摆放，随后通过 `LibraryFile` 保存，再收起离开的窗口。期间拒绝重入。失败时检查菜单栏的说明。

默认目录为 `~/Library/Application Support/DeskLeaf/`。`library.json` 为当前状态，`library.previous.json` 为最近一次实际写入前的版本。文件权限 0600，目录 0700。写入前检查修订和进程锁。不要提交这些文件。`Commands` 是同一登录用户的短时请求目录，不能作为网络接口。不要给不可信的本机程序开放此用户权限。

## 命令行

```sh
tool="/Applications/DeskLeaf.app/Contents/Helpers/deskleafctl"
"$tool" list
"$tool" current
"$tool" status
"$tool" picker
"$tool" switch "学习"
```

`list` 和 `current` 可以在应用关闭时读取已保存的名称、ID、分组与当前标志。其他操作需要应用正在运行。`switch` 接受名称或 UUID。`--from-orca` 使 Orca 保持可见。命令以 JSON 返回结果，失败返回非零状态。自动测试只能在临时场景库使用切换指令。

## 隔离验收

`scripts/check.sh` 构建应用，运行 Swift Testing 和 Node 测试，使用隔离的场景库启动真实命令接收器。模拟 Orca 工作区事件经插件和真实 CLI 触发切换，再按名称与 ID 往返，检查可见集合、顺序与落盘结果。脚本还生成中英文菜单、空状态、编辑、设置和明暗选择器的离屏 PNG，位于 `.build/previews/`。

调试版仅在 `ORCA_BACKGROUND_LAUNCH=1` 下接受 `--serve-fixtures` 和 `--render 输出目录`。此模式不注册全局快捷键，不激活其他应用，不控制真实窗口。`DESKLEAF_TEST_HOME` 指向测试 CLI 的临时场景库。发布版不包含示例服务。

## 人工验收

使用独立测试账户或专用 Mac。先保存文档，使用没有个人信息的资料。

- 首次拒绝辅助功能，确认应用提示可恢复。允许后重新点开菜单，新建「学习」，放一份 PDF 和一组测试网页。
- 添加空白「开发」，在同一个浏览器开另一组包含相同首页的标签。来回切换，检查两组标签、窗口次序、显示器位置和固定应用。切换后验证最近状态，手动重设和恢复起点。
- 退出浏览器再切回，检查可确认的标签组能补开。拒绝自动化、移走 PDF 或制造同名窗口时，应看到提示且原场景仍可见。检查没有关闭未保存的文档。
- 检查菜单栏、⌃⌥空格、专属数字键、冲突提示、搜索与 Escape。拔掉副屏再恢复布局，核对窗口仍在可用区域。
- 点「显示全部窗口」后核对只展开应用收起的窗口。重启应用检查持久化。测试 Orca 时只使用专用测试工作区，先确认未绑定时无操作。

自动化结果不能代替真实系统授权、浏览器版本和显示器组合的人工验证。
