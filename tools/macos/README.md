# macOS 本地试玩包

本包面向个人试玩。主程序由 Godot 原生导出，支持 Apple Silicon 和 Intel，建议在 macOS 13 或更高版本运行。主菜单的「故事冒险」打开 WebKit 窗口，默认运行随包附带的潮汐镇。冒险菜单可用 ⌘1 回到本机剧情、⌘2 切换线上冒险、⌘3 打开同屏双人。联机对战、线上潮汐镇和招式图鉴需要联网。 从主菜单选择「本地双人」可直接进入同屏冒险。

原生程序沿用项目的桌面存档目录。本机冒险沿用 ~/Library/Application Support/Rumblefield/Adventure，使用 App 管理的回环服务。潮汐镇的房间凭证保存在冒险窗口自己的 WebKit 数据库中，与 Safari、Chrome 和原来的本地试玩页分开。继续浏览器里的老房间，请用原浏览器和原网址。

## 构建

在 Mac 上准备项目所用的 Godot 4.7.2、同版本的 macOS 和 Web 导出模板、Apple Command Line Tools、Python.org 的 macOS 通用 Python 3.11（OpenSSL 1.1）。构建解释器需要安装 tools/prologue/requirements.txt 中的 aiohttp。用仓库根目录下的命令生成包。

```sh
bash tools/macos/build.sh
```

线上冒险的地址用环境变量 `ADVENTURE_SITE` 指定（须以 `/prologue/` 结尾），默认 `http://127.0.0.1:8080/prologue/`。非本机地址请使用 https。主菜单打开浏览器时使用 `data/client_config.json` 的 `site_url`。

默认读取 Godot 用户模板目录中的 `macos.zip`。可设 `MACOS_TEMPLATE` 指向已下载的同版本模板。脚本只在临时项目中开启 Apple 芯片所需的 ETC2/ASTC 选项，保留 Web 导出设置。构建使用当前工作目录里的游戏代码。文件名中的提交号表示基线，默认使用 HEAD。

输出在 `build/macos/<提交号>-<构建时间>/`。可直接运行 .app 或解压 ZIP 后使用。构建采用本机临时签名，没有 Developer ID 签名或公证。通过互联网传到其他 Mac 时系统可能阻止打开。

## 检查

运行以下命令并传入 ZIP 的路径。脚本将解压到独立目录，检查两个程序的架构、签名，启动主程序并进入训练战，留下菜单和战斗截图。

```sh
bash tools/macos/check.sh build/macos/<构建目录>/Rumblefield-macOS-universal.zip
```

线上冒险首页检查使用隔离的网页存储，不会加入房间。在项目根目录运行以下命令。

```sh
mkdir -p build/macos/qa
sed -e '/^application.run()/i\
verifyHome(delegate)
' -e 's/cfg.websiteDataStore = .default()/cfg.websiteDataStore = .nonPersistent()/' tools/macos/Adventure.swift > build/macos/qa/main.swift
(cd build/macos/qa && xcrun swiftc main.swift ../../../tools/macos/check_adventure.swift -o check-adventure && ./check-adventure)
```
