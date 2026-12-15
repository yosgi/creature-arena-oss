# 冒险序章 · 潮汐镇

[打开序章](https://creature-arena.pages.dev/prologue/)。网页与正式客户端由同一套 GitHub Actions 发布。创建冒险后可以直接开始单人，或复制房间链接邀请好友。两种玩法都使用原有战斗服务和 Godot 4.7.2 战斗界面。序章的收藏与主游戏存档分开。

## 伙伴成长

- 研究所或码头的选择经确认后才会加入伙伴册。标题页可以翻阅，走路时也可以点首发头像查看。每条进化路线单独记录经验。换首发、重进房间和重新开局都沿用该伙伴的等级。
- 送树果、对决结束、打完灯光信号和救援成功分别给队伍 20、30、30、30 点经验。战斗每过 2 秒给当前存活的主战伙伴 10 点，每场最多 6 次。暂停和倒计时不计，重试不重复发放同一个时间点的经验。
- 40 点到 2 级，可以使用第一次进化。160 点到 4 级，可以使用第二次进化。每场从初始形态出发。等级未达标时，手牌里隐藏相应进化卡，服务端也拒绝直接提交的进化指令。等级不改变战斗数值。
- 服务端按浏览器生成的随机凭证保存进度。清除网站数据、更换设备或使用隐私窗口都会失去原凭证。邀请链接只带房间码。房间剧情保存在内存里，双方离线六小时或服务重启后结束。伙伴册存放在服务器的 Godot 用户目录下，随发布保留。

## 发布与运行方式

推送 main 后原工作流会运行测试，构建主游戏和序章，排空现有战斗，再发布服务端和 Pages。序章使用 `wss://arena-api.example.com/ws`。服务端首次收到序章握手时用系统 Python 3 启动 `worker.py`，通过管道传递房间消息。线上只用 Python 标准库和服务器已有的 Godot，无需开新端口。开发机的 aiohttp 服务和局域网功能可选。


## 本机运行

在此目录执行以下命令。需要 Python 3.11、aiohttp、Godot 及相同版本的 Web 导出模板。

```sh
python3 -m pip install -r requirements.txt
bash build_battle.sh
python3 -m unittest -v test_growth.py test_prologue.py test_solo.py test_lan.py test_direct.py
python3 server.py
```

打开 [本机试玩](http://127.0.0.1:8867/)，点击「创建冒险」。邀请链接用片段携带 8 位房间码。请让好友使用另一台设备或独立的浏览器资料。已加入的浏览器在本地保存随机席位凭证，邀请地址不含席位凭证。同一浏览器重复进入时会接回原角色。

开发机的伙伴册存放在 `build/prologue-data`。战斗断线超过十分钟会释放该局的 Godot 进程，再连回时从该场开局重新打。每个服务最多并行四场战斗。

创建房间后，若第二个席位仍空着，房主可以直接点「开始单人」，留空名字会使用小林。AI 在镇里和战斗中都占用第二席，开始后这局不再接受新玩家。有人加入过的双人房间保留原席位供重连。

## 本机试玩，自动优先局域网

两个人都打开原来的试玩网页。一方点「创建冒险」，另一方在同一网页填写邀请码。也可以复制原网页的邀请链接。连接主机所在的同一个 Wi-Fi，浏览器询问时允许访问本地网络。房间码下方的「双方已通过局域网直连」表示双方的游戏操作、位置、剧情和战斗帧都在走局域网。无需另开局域网进程。

房间服务由运行 `server.py` 的电脑提供。网页、资源加载、开房和席位保活仍使用原来的在线连接。两台设备需要能访问这台电脑所在的局域网，直连与否由每个席位独立决定。连不上、网络隔离、浏览器不支持或直连中断时，仍会沿用在线房间。没有可用网卡、存在多张候选网卡或未安装 WebRTC 依赖时，自动直连停用。切换 Wi-Fi 后可刷新原网页重试。

`direct.py` 通过原房间进行协商，仅公布随机的 mDNS 主机名，使用数据通道，不申请摄像头或麦克风。主机只接收来自选定子网的直连，不使用外部中继。`web/direct.js` 用快照和指令序号避免切换线路时的回滚或重复操作。任一席位直连后地图每 25 毫秒同步，战斗保持 75 毫秒一步。

## 备用方式 · 独立局域网房间

在同一个可信 Wi-Fi 下，Mac 主机可以双击 [start_lan.command](start_lan.command)。首次使用需先安装上文的依赖。也可在本目录运行以下命令。

```sh
python3 server.py --lan
```

1. 主机打开 [局域网首页](http://127.0.0.1:8870/)，选择「创建局域网房间」。普通试玩首页左上角「局域网优先」中的「备用入口」也可以打开已启动的本机服务。
2. 好友用手机相机扫描房间二维码。小屏幕先点「扫码邀请」。也可以打开二维码旁的主机地址，再输入 8 位房间码，或从普通试玩的局域网入口粘贴邀请链接。
3. 双方选择训练家并准备。主机需保持运行。刷新时用原来的浏览器和网址恢复自己的席位。关闭主机终端或按 Ctrl+C 后，本次局域网房间会被清除。

局域网进程只监听回环地址和一个本机私有 IPv4 地址，默认端口 8870。若有多个可用网卡，在 `--lan` 后写明当前电脑的 Wi-Fi 地址。切换路由器或地址变化后需重新启动。若手机连不上，检查访客网络的设备隔离和主机防火墙。局域网采用 HTTP 和 WebSocket，邀请二维码在主机上生成。请勿向公网转发此端口。公网试玩和局域网的房间码、席位及进度各自独立。

局域网地图每 25 毫秒同步一次，战斗仍按 75 毫秒推进。构建脚本中的 `web_audio.py` 为 Godot 4.7.2 的浏览器导出补上可选音频接口检查，兼容普通 HTTP 下的战斗。使用旧战斗包时请先运行一次 `python3 web_audio.py`。

## 故事与操作

序章界面只提示眼下需要做的事。首次选伙伴时显示名字和属性，招募时用三个位置表示队伍。谜题保留角色对白、当前分工与出错反馈，不在界面提前说明解法。只有自己确认后仍在等另一人时才显示等待状态。

- 各自选择训练家和名字。研究所从 18 种伙伴中各自领一只，两人可以选同种。第一场只带领到的这一只，达到所需等级后可以进化。
- 用摇杆、WASD、方向键或点击移动。点建筑、左上任务或右下目的地自动寻路，抵达后再点一次交互。轻点对话框、按空格或回车可继续，两人都确认后推进。
- 灯塔一人读谱发光，另一人用相同颜色回应。每次正确回应后交换分工。出发照及终章寄语可保存在本机。
- 劲敌战采用 1v1。救援采用同场 2v2，玩家控制 a1 和 a2，b1 和 b2 是 AI。救援前可以额外招募 0 至 2 只，点击左上队伍头像更换首发。有后备才会出现换人和伙伴牌。救援失败可重试。对局结果自动返回故事。战场齿轮切换声音。

## 实现与验收

- `story.py` 定义地图和分镜，`session.py` 校验位置、剧情版本、两人确认和分支，`server.py` 只提供白名单内的素材与 WebSocket 入口。
- `bridge.py` 将已授权的席位输入送入 `referee.gd`，按玩家隔离手牌和事件。复用 BattleSimFactory、BattleRunner、WsSchema、Serde，服务端判定胜负。
- `build_battle.sh` 在 build 目录暂存独立的主场景，`battle_client.gd` 将服务端快照送入 BattleScreen、BattleHud、ArenaView 和 SfxPlayer。修改战斗代码、音效或角色后需重建。编辑 `roster.py` 的 `FAMILIES` 后重新构建，脚本会从主项目数据收集这些路线的进化形态。
- 手动验收需要两份独立浏览器资料。走完选角、选伙伴、合影、劲敌战、分头找零件、六轮灯光、救援、寄语和出发。对战中刷新一个浏览器，核对是否保留双方血量和手牌。第三份资料应被已满的房间拒绝。
- 音乐、美术和精灵图来自本项目素材库。来源与使用范围参见 [素材清单](../../assets/ASSETS.md) 和 [音乐来源](../../assets/audio/music/SOURCES.md)。仅用于个人试玩。

可选的单人和双端自动验收需要本机 Chrome 和 Node.js。从本目录启动，对本地试玩服务器执行以下命令。截图放在 build/prologue-check 中。

```sh
npm install --prefix ../../build/prologue-check --no-save playwright-core@1.61.0 jsqr@1.4.0
NODE_PATH=../../build/prologue-check/node_modules node controls_smoke.cjs http://127.0.0.1:8867
NODE_PATH=../../build/prologue-check/node_modules node solo_smoke.cjs http://127.0.0.1:8867
NODE_PATH=../../build/prologue-check/node_modules node browser_smoke.cjs http://127.0.0.1:8867
# 使用同一网址验证双端直连、单边回退、丢包补发、重连，以及两场战斗的实际本地帧。
NODE_PATH=../../build/prologue-check/node_modules node direct_smoke.cjs http://127.0.0.1:8867
NODE_PATH=../../build/prologue-check/node_modules node browser_smoke.cjs http://127.0.0.1:8867 --direct
python3 -m unittest -v test_lan.py
# 开启局域网服务后可验证二维码、房间码、两台设备和重连。第三个参数可选，填写正在运行的普通试玩首页。
NODE_PATH=../../build/prologue-check/node_modules node lan_smoke.cjs http://127.0.0.1:8870 http://127.0.0.1:8867
```

## 序章人物

仅限非商业试玩。人物取自 LimeZu 的 [Modern Interiors Free v2.2](https://limezu.itch.io/moderninteriors/devlog/244045/free-version-overview-18042021-update)，使用范围见[随包许可](LIMEZU-LICENSE.txt)。商业发布前需另行获得相应授权。此目录由 `.gdignore` 隔离，人物图集不会进入 Godot 正式版。

作者的 Adam、Amelia、Bob、Alex 提供待机和跑步动画。0 至 3 是旅行装，4 至 7 为原装，8 和 9 留给林博士和船匠阿婆。八向移动保留，斜走时用对应侧身。角色外观在进入游戏时生成一次，选人、对话、地图和合照共用。

图集已内嵌在 `web/art.js` 中，日常开发无需重新打包。如需从原始文件重新打包，先按上文安装 Playwright，解压作者的免费包，在此目录执行以下命令。打包只读取 `Characters_free` 里的待机和移动图条。

```sh
NODE_PATH=../../build/prologue-check/node_modules node pack_trainers.cjs "/path/to/Modern tiles_Free/Characters_free"
```
