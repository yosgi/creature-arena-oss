# 界面、孵化与地面反馈（2026-10-23）

这轮把《进化！伙伴远征队》的夜色面板、暖金描边和高对比文字用于竞技场的菜单、通用控件及战斗 HUD。布局继续适配 720×1280 逻辑竖屏，较短屏幕仍可滚动；桌面宽屏的画布两侧改为同色渐变与边框。孵蛋背包按稀有度描边，选中后高亮；空背包有蛋形插画；揭晓有摇晃、逐步开裂、光晕和星光，可跳过。解锁写入成功之后才播放揭晓，存档规则未变。

战场新添脚步、冲刺、重击、木桶着陆与破坏后的地面痕迹。沙地是尘点，水面是涟漪，冰面是裂线；普通技能命中会按火、电、草、水、冰、毒、地、岩属性留下不同短暂图形。痕迹在 2.4 秒后消失，最多 32 个；低特效模式最多 16 个，且脚步采样更稀疏。传送和网络位置校正不会划出长痕。所有图形直接由 Godot 绘制，不新增贴图解码或常驻动画。

## 素材调查

- [Kenney Particle Pack](https://kenney.nl/assets/particle-pack)：CC0。本仓库已收录在 `asset_library/packs/particle-pack.zip`，常用贴图在 `assets/effects/particles/`；适合命中尘云和碎屑。
- [Kenney Roguelike RPG Pack](https://kenney.nl/assets/roguelike-rpg-pack)：CC0，现有地形图集已接入，适合继续扩展地面细节。
- [Foozle Pixel Magic Effects](https://foozlecc.itch.io/pixel-magic-sprite-effects)：发布页标注 CC0，10 组 32×32 像素技能特效。后续可挑选与具体招式一致的序列帧，逐组压缩并在真机测内存。
- [Dust Animation / OpenGameArt](https://opengameart.org/content/dust-animation)：发布页标注 CC0，仅 GIF，需先转换为精灵表并检查画风与尺寸。

本轮优先复用已入库的 CC0 素材与轻量绘制。新素材包只登记候选，没有把完整 ZIP 加入网页构建。iPhone 对战中曾出现页面前台中断，因此特效扩展须逐组量测 WebAssembly 和浏览器内存峰值。
