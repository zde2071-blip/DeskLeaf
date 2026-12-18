<p align="center"><img src="docs/assets/DeskLeaf.png" width="104" alt=""></p>
<h1 align="center">一页 DeskLeaf</h1>
<p align="center">切走时记住桌面，切回来接着做。<br>Switch scenes on your Mac and pick up where you left off.</p>
<p align="center"><a href="README.en.md">English</a> · <a href="https://github.com/zde2071-blip/DeskLeaf/releases">下载预览版</a> · <a href="docs/development.md">开发与验收</a> · <a href="Integrations/Orca">Orca 联动</a></p>

<p align="center"><img src="docs/assets/switcher-zh.png" alt="按快捷键后，按场景名称、分组或应用搜索工作与个人场景" width="554"></p>

下午写代码，晚上看课件。两个任务都用浏览器，各自开着不同的标签和文件。把它们分别存成「开发」和「学习」，下次按 **⌃⌥空格** 选「学习」，就能回到上次离开时的布局。

DeskLeaf 是一个原生的 macOS 菜单栏应用。无需账号、订阅、云服务或 Orca。支持 macOS 14 及以上的 Apple 芯片和 Intel Mac。项目采用 [MIT 许可证](LICENSE)。

## 安装

在 [GitHub Releases](https://github.com/zde2071-blip/DeskLeaf/releases) 下载文件名以 `-macOS.zip` 结尾的压缩包，解压并将 `DeskLeaf.app` 移入「应用程序」。打开后在菜单栏找叶子图标。

**首版为预发布版本。** 安装包使用本地签名，尚未通过 Apple Developer ID 签名与公证。macOS 可能阻止打开从网络下载的应用。也可以使用 Xcode 16 或更新版的命令行工具在本机从源码构建，无需关闭系统安全功能。

```sh
git clone https://github.com/zde2071-blip/DeskLeaf.git
cd DeskLeaf
./scripts/build.sh
open dist/DeskLeaf.app
```

## 第一次切换

1. 在菜单栏点击叶子，按「去授权」，在系统设置的「隐私与安全性 → 辅助功能」中允许 DeskLeaf。重新点开菜单。需要恢复网页时，按系统提示允许访问对应浏览器。
2. 摆好 PDF 和浏览器，点 **＋ → 当前桌面**，命名为「学习」。初始状态和最近状态从同一份布局开始。
3. 点 **＋ → 空白场景**，创建「开发」。刚才的窗口会收进程序坞，应用继续运行。打开编辑器和另一个浏览器窗口。
4. 按 **Control + Option + 空格**，输入「学习」并回车。「开发」会记住刚才的窗口。「学习」恢复上次离开的布局。

<p align="center"><img src="docs/assets/menu-zh.png" width="396" alt="菜单栏中的一页场景列表和显示全部窗口入口"></p>

| 想做什么 | 操作 |
| --- | --- |
| 平时切换 | 用菜单栏或快捷键。每次离开只替换最近状态，不在后台持续录制 |
| 回到最初布局 | 点场景右侧的「⋯ → 恢复初始状态」 |
| 更新起点 | 在当前场景选「⋯ → 设为初始状态」，确认后才覆盖 |
| 直接跳转 | 在编辑场景中指定 ⌃⌥1 至 ⌃⌥9。设置里还能更换总快捷键 |
| 保留音乐或聊天窗口 | 在「设置 → 始终显示」选择应用 |
| 整理场景 | 默认平铺。可以选图标、重命名、移动顺序，或填写分组 |
| 找回收起的窗口 | 点「显示全部窗口」。只尝试展开由 DeskLeaf 收起且仍存在的窗口 |

## 恢复边界

- 在当前普通 macOS 桌面内操作可识别的标准窗口。支持多显示器，按可用区域比例保存位置。系统全屏、其他 Space、浮动面板以及部分自绘或拒绝辅助功能的窗口可能无法使用。
- 优先复用仍在的窗口。需要补开时，尝试可以确认的本地文件和 HTTP(S) 网页。无法确认目标时会提示，保留原场景可见。已补开的窗口可能仍在桌面上。
- Safari、Chrome、Edge 和 Brave 的标签恢复取决于浏览器版本、权限和窗口信息。整组标签会一起核对。网页跳转、多用户配置、特殊标签页、无痕窗口以及应用强制合并窗口都可能影响恢复。
- 不保存网页表单、终端进程、文档未保存内容或页面滚动位置。重要工作请按原应用方式保存。

## 数据和权限

场景保存在 `~/Library/Application Support/DeskLeaf/`，包含窗口标题、文件路径、显示器信息和可能含查询参数的网页地址。场景库和上一个文件版本均为本机明文，仅限当前用户访问。授权辅助功能用于读取与调整窗口，自动化权限用于访问浏览器标签。**处理敏感内容前请关闭标签记录，或把整个应用加入始终显示。** 关闭标签记录不会清除历史场景中的网址。Chromium 会话文件补全默认关闭。

DeskLeaf 没有遥测或同步服务。恢复网页会让浏览器像平常一样访问这些站点。可选的 [Orca 插件](Integrations/Orca) 可获取场景名称、分组、ID 和当前状态。请勿把真实场景库发到公开 issue。

## 参与项目

[产品说明](docs/product.md) · [决定记录](docs/decisions.md) · [开发与测试](docs/development.md) · [打包和回退](docs/deployment.md) · [来源与致谢](NOTICE.md)

遇到问题时，请附 macOS 版本、应用版本、显示器数量、复现步骤，以及预期和实际结果。可以用 `example.org` 代替真实网址。
