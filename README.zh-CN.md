# Creature Arena

[English](README.md) | 简体中文

Creature Arena（游戏内标题 *Pokémon Rumblefield*）是一个粉丝自制游戏，由两部分组成：

- **自动对战。** 用 Godot 4.7 制作。宝可梦自己走位和战斗，你用换人、护盾、伙伴、进化和绝招左右战局。可以单人对 AI，和好友 1v1、2v2，或两人合作挑战。
- **剧情冒险。** 在浏览器里玩的开放世界冒险。探索城镇和野外，收服伙伴，处理事件，挑战道馆。可以带 AI 同伴单人玩，也可以同屏双人或联机。Python 服务端以无界面方式运行 Godot 战斗核心来裁定胜负，网页内嵌 Godot 导出包显示战斗画面。

> **非官方、非商业的粉丝项目。** 与任天堂、Creatures、GAME FREAK、宝可梦公司、CHUNSOFT 均无关联，也未获得其认可或授权。宝可梦的名称、形象和商标归各自权利人所有。本项目不声称取得了任何权利人的许可。

## 准备

需要 [Godot 4.7.2](https://godotengine.org/)。剧情冒险还需要 Python 3.11 和同版本的 Godot Web 导出模板，部分测试需要 Node.js 22。

1. **安装可选美术包。** 仓库不含宝可梦角色图。美术仓库还没有公开地址，下面的网址只是占位：

   ```sh
   python3 tools/install_art.py /path/to/creature-arena-assets
   python3 tools/install_art.py https://example.com/OWNER/creature-arena-assets.git
   ```

   不安装时，自动对战会用占位角色，剧情冒险无法启动。

2. **导入一次项目。**

   ```sh
   godot --headless --path . --import
   ```

## 运行

**自动对战，单人**

```sh
godot --path .
```

**自动对战，好友房间。** 导出网页并启动房间服务，然后用两个浏览器打开 `http://localhost:8080/`：

```sh
mkdir -p build/web
godot --headless --path . --export-release "Web (Cloudflare Pages)" build/web/index.html
godot --headless --path . -s res://server/server_main.gd -- --web-root=build/web
```

**剧情冒险**

```sh
python3 -m pip install -r tools/prologue/requirements.txt
bash tools/prologue/build_battle.sh
python3 tools/prologue/server.py
```

打开 `http://127.0.0.1:8867/`。操作方式和局域网联机见[冒险说明](tools/prologue/README.md)。

**macOS 应用。** `bash tools/macos/build.sh` 把两部分打包成一个本地应用，见[说明](tools/macos/README.md)。

### 服务地址

仓库不指向任何线上服务。要用自己的服务，改这些设置：

| 设置 | 用途 | 默认值 |
| --- | --- | --- |
| `data/client_config.json` 的 `api_base_url` | 客户端连接的房间服务 | 空：网页版同源，桌面版 `http://localhost:8080` |
| `data/client_config.json` 的 `site_url` | 桌面版用浏览器打开的站点 | `http://localhost:8080` |
| `PROLOGUE_WS_URL` | 写进冒险静态包的房间地址 | `ws://localhost:8081/ws` |
| `ADVENTURE_SITE` | macOS 应用的线上冒险地址 | `http://127.0.0.1:8080/prologue/` |

服务端配置项见[服务端参考](docs/server_runbook.md)。

## 测试

先安装美术包并导入项目。未安装时，`tools/ci/run_tests.sh` 会跳过检查真实角色图的测试，`run_all.gd` 则会报失败。

```sh
godot --headless --path . -s res://tests/run_all.gd    # 依次运行
tools/ci/run_tests.sh                                  # CI 使用的并行方式
(cd tools/prologue && python3 -m unittest)             # 剧情冒险
node tools/prologue/ceremony_test.mjs
python3 tools/cloudflare/test_package.py               # 网页打包
```

## 目录

| 路径 | 内容 |
| --- | --- |
| `scripts/battle/` | 战斗核心：规则、单位 AI、战术，客户端和服务端共用 |
| `scripts/view/`、`scripts/ui/`、`scripts/app/` | 战场画面、战斗界面、菜单和联网客户端 |
| `scripts/progress/` | 存档、孵蛋、随机对手 |
| `server/` | 无界面房间服务端 |
| `data/` | 数值、图鉴、招式、翻译 |
| `tests/` | Godot 无界面测试 |
| `tools/prologue/` | 剧情冒险：Python 服务端、`web/` 客户端、`art_gen/` 原创伙伴生成脚本 |
| `tools/cloudflare/` | 静态网页打包和招式图鉴页面 |
| `tools/macos/` | macOS 应用 |
| `assets/`、`asset_library/` | 游戏素材和 CC0 原始素材包 |
| `docs/` | 设计与协议文档 |

建议先读[战斗接口约定](docs/battle_contract.md)、[联网协议](docs/net_protocol.md)和[开放世界设计](docs/open_world_adventure.md)。

## 许可

- 代码采用 [MIT](LICENSE)。
- 美术、音频和字体**不**适用 MIT，见 [ASSET_LICENSES.md](ASSET_LICENSES.md) 和[素材清单](assets/ASSETS.md)。
- 部分音效来自 leohpaz，按 CC BY 4.0 使用。
