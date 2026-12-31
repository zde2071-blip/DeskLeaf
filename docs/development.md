# 开发与验收

## 运行

最低系统为 macOS 14。使用 Xcode 16 或更新版，也可使用含 Swift Testing 的 Swift 6 命令行工具。综合检查需要 Python 3 和 Node.js 22 或更新版。Swift 包无外部依赖。

```sh
swift build -j 3
ORCA_BACKGROUND_LAUNCH=1 .build/debug/DeskLeaf --doctor
scripts/test.sh --filter selectedTabs
scripts/check.sh
```

命令行工具独立安装时，`scripts/test.sh` 会在 `.build` 内构造 Swift Testing 的查找路径。自动运行统一使用 `ORCA_BACKGROUND_LAUNCH=1`。后台诊断中的权限结果仅代表该进程，不代表 Finder 启动时的权限。

## 模块和数据

| 入口 | 作用 |
| --- | --- |
| `Sources/DeskLeaf` | 菜单栏、场景总览、管理中心、捕捉编辑器、快捷键和调试用离屏渲染 |
| `Sources/LeafCore` | 选择、保存、匹配、切换、重试、本机命令、休眠消息 |
| `Sources/LeafMac` | 当前 Space 和显示器、辅助功能、浏览器证据、打开与摆放、扩展登记 |
| `Sources/LeafControl` | 以同一用户身份运行的 CLI 和浏览器原生消息助手 |
| `Resources/Browser` | 可选的本机标签休眠扩展，按需核对指定窗口 |
| `tests` | 场景不变量、旧数据迁移、浏览器识别和释放条件 |

`DeskLeafDelegate` 将用户请求交给 `SceneSession`。切换通过 `DesktopDriver` 取得候选，先确定整个目标集合，再补开和摆放。提交需要恢复的身份后才收起原窗口。保存与并发规则见 [决定记录](decisions.md)。

数据位于 `~/Library/Application Support/DeskLeaf/`。场景库目录 0700、记录文件 0600。`Commands` 存放短时命令，`BrowserLinks` 只为活动扩展连接传递请求和确认。扩展检查所用的 URL 摘要按每次请求生成，场景库本身仍是明文。普通账号内运行的其他程序可能读到本机资料。问题反馈只使用虚构样例。

## CLI

```sh
tool="$HOME/Applications/DeskLeaf.app/Contents/Helpers/deskleafctl"
"$tool" list
"$tool" current
"$tool" status
"$tool" picker
"$tool" manage
"$tool" desktop
"$tool" switch "学习"
```

`list` 和 `current` 直接读取本机场景名称、ID、分组和使用状态。`current` 在普通桌面返回保留的全零 UUID。其他命令要求应用已运行。`switch` 接受名称或 UUID。命令返回 JSON，失败时返回非零状态。

## 可重复的隔离检查

`scripts/check.sh` 构建应用，运行 Swift 和浏览器条件检查。调试版在临时目录运行真实 CLI 和命令接收器，桌面驱动只管理合成窗口。测试依次切换开发、学习、普通桌面、学习、设计评审和开发，核对可见集合与顺序。中英文离屏图位于 `.build/previews/`，包括明暗外观、空列表、普通与最小窗口、管理、网页选择、编辑和设置。

调试版仅在后台模式提供 `--serve-fixtures` 和 `--render`。`DESKLEAF_TEST_HOME` 指向临时场景库。自动检查不移动桌面窗口或申请系统权限。

### 可选的 Chrome 实测

准备 [Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/) 的 macOS 版本。检查脚本只接受测试发行版的可执行文件。设置下列环境变量后，`scripts/check.sh` 也会包含这一项。

```sh
export DESKLEAF_CHROME_FOR_TESTING="/path/to/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
scripts/check-browser.sh
DESKLEAF_NATIVE_PATH="$PWD/dist/DeskLeaf.app/Contents/Helpers/deskleafctl" scripts/check-browser.sh
```

脚本创建独立用户目录和回环测试网页，通过管道驱动隐藏的浏览器。原窗口包含十个标签，独立窗口包含六个标签并保留重复网址。测试真实扩展与原生助手握手、顺序不匹配时拒绝操作、固定标签与前台标签保护、释放回执、重复执行以及重新加载后的 HTTP 请求。它不验证系统辅助功能或浏览器 AppleScript 授权。

[Chrome 标签 API](https://developer.chrome.com/docs/extensions/reference/api/tabs) · [本机消息](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)

## 在隔离桌面进行实机验收

1. 从 Finder 打开应用。拒绝权限时窗口保持原样，授予权限后重新捕捉。确认首次使用没有覆盖自己的桌面。
2. 准备同名不同路径文档、重复网址和两扇浏览器窗口。只选一部分网页，确认原标签和临时窗口可在原处找到。
3. 在两个场景中各打开新文件，固定一个公共应用。分别使用总览、数字键、菜单和普通桌面，核对前台标签、排序、多显示器位置及失去显示器后的回落。
4. 在只含临时文档的场景尝试关闭浏览器、移动文件、断开外屏、拒绝权限和重复切换。核对错误、保留的原窗口与重试行为。
5. 检查显示全部后再次进入场景、复制、修改起点、恢复起点、休眠和唤醒。退出重开确认最近状态可读。

[构建、安装与回退](deployment.md)
