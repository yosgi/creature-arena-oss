# Creature Arena

[English](README.md) | 简体中文

Creature Arena（游戏内标题 *Pokémon Rumblefield*）是一个粉丝自制游戏，由两部分组成：

- **自动对战。** 宝可梦自己走位和战斗，你来决定什么时候换人、开护盾、叫伙伴、进化或放绝招。可以单人玩，和好友 1v1，或两人一起挑战。有中文和英文。
- **剧情冒险。** 在浏览器里玩的开放世界。探索城镇和野外，收服伙伴，帮助别人，挑战道馆。可以带着同伴单人玩，两个人同屏玩，也可以联机。有中文和英文。

> **非官方、非商业的粉丝项目。** 与任天堂、Creatures、GAME FREAK、宝可梦公司、CHUNSOFT 均无关联，也未获得其认可或授权。宝可梦的名称、形象和商标归各自权利人所有。本项目不声称取得了任何权利人的许可。

## 开始玩

**Mac 用户**可以直接在[发布页](https://github.com/yosgi/creature-arena-oss/releases)下载 App，需要 macOS 13 或更新的系统。它没有在苹果注册，第一次打开会被系统拦住：先试着打开一次，再到“系统设置 → 隐私与安全性”里点“仍要打开”。

**用浏览器**可以在[网站](https://yosgi.github.io/creature-arena-oss/zh/play/)上玩单人自动对战。

联机还没有公开的服务器。想改游戏，或者在其他系统上玩剧情冒险，就从这个仓库启动：

1. 下载本仓库，安装 [Godot 4.7.2](https://godotengine.org/)。
2. **安装可选美术包。** 仓库不含宝可梦角色图：

   ```sh
   python3 tools/install_art.py https://github.com/yosgi/creature-arena-oss-assets.git
   ```

   不安装也能玩，只是大部分宝可梦会显示成简单的占位小家伙。

3. 导入一次项目：`godot --headless --path . --import`

**自动对战，单人：**

```sh
godot --path .
```

第一次玩，可以在菜单里看「玩法说明」。

**剧情冒险。** 还需要 Python 3.11 和 Godot 4.7.2 的 Web 导出模板：

```sh
python3 -m pip install -r adventure/requirements.txt
bash adventure/build_battle.sh
python3 adventure/server/server.py
```

打开 <http://127.0.0.1:8867/>。操作方式和怎样与好友一起玩，见[冒险说明](adventure/README.md)（英文，按钮名附中文）。

**自动对战，和好友一起。** 导出网页，启动房间服务，用两个浏览器打开 <http://localhost:8080/>：

```sh
mkdir -p build/web
godot --headless --path . --export-release "Web (Cloudflare Pages)" build/web/index.html
godot --headless --path . -s res://server/server_main.gd -- --web-root=build/web
```

**Mac 上，** `bash tools/macos/build.sh` 把两部分打包成一个应用，见[说明](tools/macos/README.md)。

## 一起共创

这个世界由粉丝一起搭建。不写代码也可以提一集剧情、一只宝可梦或一个技能的点子，见[共创指南](CONTRIBUTING.zh-CN.md)。

## 参与开发

[文档目录](docs/README.md)列出全部页面。可以从这几页开始：

- [架构](docs/architecture.md)：各部分怎样连在一起
- [写一段剧情](adventure/docs/episodes.md)：给冒险加一个故事
- [添加宝可梦](docs/adding_creatures.md)：只写一个数据文件，不用改游戏代码
- [点子](docs/ideas.md)：还没有人做的东西

代码注释和参考文档是英文，剧情文本和写给编剧的页面是中文。

| 路径 | 内容 |
| --- | --- |
| `scripts/battle/` | 战斗核心：规则、单位 AI、战术，客户端、服务端和剧情共用 |
| `scripts/view/`、`scripts/ui/`、`scripts/app/` | 战场画面、战斗界面、菜单和联网客户端 |
| `scripts/progress/` | 存档、孵蛋、随机对手 |
| `server/` | 房间服务端 |
| `data/` | 数值、伙伴、招式、翻译 |
| `adventure/` | 剧情冒险：Python 服务端、浏览器客户端、测试和工具 |
| `tests/` | Godot 测试 |
| `tools/` | 数值、内容、打包和 CI 工具 |
| `assets/`、`asset_library/` | 游戏素材和 CC0 原始素材包 |
| `docs/` | 参考文档 |
| `site/` | [网站](site/README.md)：更新记录、图鉴和角色，从游戏直接生成 |

### 测试

```sh
tools/ci/run_tests.sh             # Godot 测试，和 CI 相同
tools/ci/test_adventure.sh        # 剧情冒险
python3 tools/ci/check_docs.py    # 文档里的链接和路径
```

没有安装美术包时，需要真实角色图的测试会跳过。见[测试和工具](docs/testing_and_tools.md)。

### 服务地址

仓库不指向任何线上服务。要用自己的服务，改这些设置：

| 设置 | 用途 | 默认值 |
| --- | --- | --- |
| `data/client_config.json` 的 `api_base_url` | 客户端连接的房间服务 | 空：网页版同源，桌面版 `http://localhost:8080` |
| `data/client_config.json` 的 `site_url` | 桌面版用浏览器打开的站点 | `http://localhost:8080` |
| `PROLOGUE_WS_URL` | 写进冒险静态包的房间地址 | `ws://localhost:8081/ws` |
| `ADVENTURE_SITE` | macOS 应用的线上冒险地址 | `http://127.0.0.1:8080/prologue/` |

服务端配置项见[服务端运行](docs/server_runbook.md)。

## 许可

- 代码、数据和文字采用 [MIT](LICENSE)。
- 原创美术和音频采用 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/deed.zh-hans)。字体和第三方素材各有自己的条款，见 [ASSET_LICENSES.md](ASSET_LICENSES.md) 和[素材清单](assets/ASSETS.md)。
- 部分音效来自 leohpaz，按 CC BY 4.0 使用。
