"""第二章原创伙伴（柿子巷、旧车站一带）的像素图生成器。

用法（仓库根目录）：
    python3 adventure/tools/art_gen/chapter2.py            # 生成全部 8 个形态 + 对照表
    python3 adventure/tools/art_gen/chapter2.py platcat    # 只生成一个

渲染器、姿势和动画节奏全部复用 creatures.py / render.py，这里只描述第二章的部件和物种表，
另写一份只认本章 SPECIES 的 build / write / main（creatures.py 里的同名函数绑定了第一章的物种表）。
输出 SpriteCollab 兼容的目录：assets/pokemon/<key>/{Idle,Walk,Attack,Pain,HitGround}-Anim.png、
AnimData.xml、credits.txt；对照表在 docs/art/chapter2_creatures.png（每只 3 倍）。
帧数和每帧时长沿用一只体型相近的现有角色（rig），画面全部由部件描述程序化生成，不读取也不描摹任何现有角色图。
"""
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from render import euler, transform, ramp, render, crop_frames, sheet  # noqa: E402
from creatures import (ASSETS, ANIMS, MIRROR, ROOT, E, mirror_pair, eyes, eyes_on, quad_legs,
                       biped_legs, # noqa: E402
                       read_rig, pose_for, posed, anim_xml, silhouette, contact_sheet,
                       record_silhouettes)

SHEET = ROOT / 'docs/art/chapter2_creatures.png'
CREDITS = '本形态为项目原创，由 adventure/tools/art_gen/chapter2.py 程序化生成（帧数与时长参照 {rig} 的 AnimData）。\n'


def _moving(p):
    return bool(p.swing or p.lift)


def face_eyes(head_c, head_r, yaw, rise, size, p, pal='eye', sink=0.25):
    """和 eyes_on 一样把眼睛贴在头部椭球上，但眼睛顺着表面法线转过去，侧脸上也是一整只圆眼而不是一道缝。"""
    a, b = math.radians(yaw), math.radians(rise)
    d = (math.sin(a) * math.cos(b), math.sin(b), math.cos(a) * math.cos(b))
    k = 1 / math.sqrt(sum((d[i] / head_r[i]) ** 2 for i in range(3)))
    c = [head_c[i] + d[i] * k for i in range(3)]
    n = np.array([(c[i] - head_c[i]) / head_r[i] ** 2 for i in range(3)])
    n /= np.linalg.norm(n)
    c = [c[i] - n[i] * sink for i in range(3)]
    rot = (-math.degrees(math.asin(n[1])), math.degrees(math.atan2(n[0], n[2])), 0)
    rr = (size[0], size[1] * max(0.18, p.blink), size[2])
    return mirror_pair(c[0], (c[1], c[2]), rr, pal, 'eyes', rot=rot,
                       mat='eye' if p.blink > 0.5 else 'flat')


# ---------------------------------------------------------------- 物种


def platcat(p):
    """站台猫：在车站长椅上打盹的小猫，耳尖像被检票钳打过的缺口，脖子上系着列车员蓝的项圈。"""
    parts = [
        E((0, 6.0, -1.4), (4.2, 3.9, 5.6), 'cream', 'body'),
        E((0, 5.2, 1.6), (3.2, 3.0, 3.4), 'white', 'body'),
        # 背上两块灰斑
        E((0, 9.4, -2.6), (3.0, 0.8, 2.6), 'grey', 'body', mat='flat'),
        E((0, 11.4, 3.4), (4.7, 4.1, 4.0), 'cream', 'head'),
        E((0, 14.6, 2.6), (2.6, 1.2, 2.2), 'grey', 'head', mat='flat'),
        *mirror_pair(1.4, (9.8, 6.8), (1.5, 1.2, 1.2), 'white', 'head'),
        E((0, 10.6, 7.6), (0.7, 0.5, 0.5), 'nose', 'head', mat='flat'),
        *face_eyes((0, 11.4, 3.4), (4.7, 4.1, 4.0), 28, 6, (1.25, 1.75, 0.5), p),
        # 列车员蓝的项圈和铜牌
        E((0, 7.9, 2.6), (3.9, 1.1, 3.4), 'blue', 'collar'),
        E((0, 6.7, 6.0), (1.0, 1.0, 0.6), 'brass', 'tag'),
        *quad_legs(2.5, 2.6, -4.4, 1.6, (1.4, 1.7, 1.6), 'cream', p),
    ]
    # 检票钳耳：耳根一块，耳尖分成两瓣，中间留出 V 形缺口。
    for s in (1, -1):
        ear = [E((s * 3.0, 15.4, 3.0), (2.0, 2.2, 0.8), 'cream', 'ear', rot=(0, 0, -s * 14)),
               E((s * 3.0, 15.2, 3.5), (1.2, 1.4, 0.4), 'pink', 'ear', rot=(0, 0, -s * 14),
                 mat='flat'),
               E((s * 1.9, 17.9, 3.0), (0.75, 1.4, 0.7), 'grey', 'ear', rot=(0, 0, s * 4)),
               E((s * 4.3, 17.3, 3.0), (0.75, 1.4, 0.7), 'grey', 'ear', rot=(0, 0, -s * 38))]
        transform(ear, R=euler(0, 0, -s * 6 * p.sway), pivot=(s * 2.6, 13.6, 3.0))
        parts += ear
    # 尾巴：竖起后弯成问号，尾尖灰色。
    tail = [E((0, 8.0, -7.0), (0.9, 2.6, 0.9), 'cream', 'tail', rot=(-25, 0, 0)),
            E((0, 11.0, -7.8), (0.9, 1.8, 0.9), 'cream', 'tail', rot=(20, 0, 0)),
            E((0, 12.8, -7.0), (1.0, 1.2, 1.0), 'grey', 'tail')]
    transform(tail, R=euler(0, 0, 14 * p.sway), pivot=(0, 7, -6))
    return parts + tail


def _hound(p, big=False):
    """巷尾犬 / 护巷犬共用的瘦长犬形骨架。"""
    parts = [
        E((0, 10.2, -1.0), (3.4, 3.4, 6.4), 'coat', 'body'),
        E((0, 8.6, 1.6), (2.4, 2.4, 3.6), 'smoke', 'body'),
        E((0, 13.2, 4.0), (2.0, 3.2, 2.2), 'coat', 'neck', rot=(-30, 0, 0)),
        E((0, 15.6, 5.6), (2.9, 2.7, 3.0), 'coat', 'head'),
        E((0, 14.6, 8.8), (1.5, 1.3, 2.3), 'smoke', 'head'),
        E((0, 15.0, 11.0), (0.8, 0.6, 0.5), 'nose', 'head', mat='flat'),
        *face_eyes((0, 15.6, 5.6), (2.9, 2.7, 3.0), 42, 16, (0.65, 0.9, 0.45), p, pal='eye'),
        *quad_legs(1.9, 4.0, -5.4, 3.8, (0.95, 3.8, 0.95), 'coatdark', p, stride=2.2),
    ]
    for leg in [q for q in parts if q.group == 'leg']:
        parts.append(E((leg.c[0], leg.c[1] - 3.3, leg.c[2] + 0.5), (1.0, 0.7, 1.3), 'coatdark',
                       'paw'))
    # 立耳；左耳尖折下来一截，显得野。
    for s in (1, -1):
        ear = [E((s * 1.9, 18.6, 4.8), (0.9, 1.9, 0.7), 'coat', 'ear', rot=(0, 0, -s * 12))]
        if s < 0 and not big:
            ear.append(E((-2.6, 19.6, 5.4), (0.7, 0.9, 0.6), 'coatdark', 'ear', rot=(40, 0, 30)))
        else:
            ear.append(E((s * 2.2, 20.2, 4.8), (0.5, 0.9, 0.5), 'rust', 'ear', rot=(0, 0, -s * 12)))
        transform(ear, R=euler(0, 0, -s * 4 * p.sway), pivot=(s * 1.8, 17, 4.8))
        parts += ear
    # 蓬乱的背毛：沿脊背几撮。
    for k, z in enumerate((2.4, 0.0, -2.4, -4.6)):
        parts.append(E((0.4 * (k % 2 * 2 - 1), 13.4 - 0.2 * k, z), (0.7, 1.1, 0.9), 'coatdark',
                       'tuft%d' % k, rot=(-35, 0, 0)))
    tail = [E((0, 11.0, -8.0), (0.9, 0.9, 2.6), 'coat', 'tail', rot=(25, 0, 0)),
            E((0, 9.8, -10.2), (1.1, 1.1, 1.4), 'rust', 'tail')]
    transform(tail, R=euler(0, 16 * p.sway, 0), pivot=(0, 11, -7))
    parts += tail
    if not big:
        # 磨破的绳结围巾：一圈绕颈，两条流苏甩在身后。
        parts += [E((0, 12.4, 3.6), (3.0, 1.5, 3.0), 'scarf', 'scarf', rot=(-25, 0, 0)),
                  E((1.2, 12.6, 6.2), (1.0, 1.0, 0.9), 'scarf2', 'scarf')]
        trail = [E((1.8, 12.6, 0.8), (0.8, 0.7, 2.6), 'scarf', 'scarfend', rot=(15, 20, 0)),
                 E((2.8, 12.0, -1.8), (0.7, 0.9, 1.0), 'scarf2', 'scarfend', rot=(15, 30, 0)),
                 E((2.6, 11.0, -1.4), (0.4, 0.8, 0.4), 'scarf2', 'scarfend', rot=(0, 0, 20))]
        transform(trail, R=euler(0, 0, 10 * p.sway), pivot=(1.4, 12.6, 2))
        parts += trail
        return parts
    # 护巷犬：宽胸、深色鬃毛领、灯笼琥珀色的眼睛和项下一盏小灯笼。
    for q in parts:
        if q.group == 'body' and q.pal == 'coat':
            q.r = q.r * np.array([1.3, 1.15, 1.0])
    parts += [E((0, 10.4, 3.8), (3.4, 3.0, 2.6), 'smoke', 'chest')]
    for k, (x, y, z, r, rz) in enumerate(((0, 14.6, 2.4, (4.2, 2.6, 2.6), 0),
                                          (3.0, 13.0, 3.2, (1.8, 2.6, 2.0), -15),
                                          (-3.0, 13.0, 3.2, (1.8, 2.6, 2.0), 15),
                                          (0, 16.2, 0.8, (3.0, 2.0, 2.2), 0),
                                          (3.6, 11.4, 2.4, (1.2, 2.2, 1.4), -25),
                                          (-3.6, 11.4, 2.4, (1.2, 2.2, 1.4), 25),
                                          (0, 14.6, -1.2, (2.6, 1.8, 2.2), 0))):
        parts.append(E((x, y, z), r, 'mane' if k % 2 else 'mane2', 'mane', rot=(-20, 0, rz)))
    parts += [E((0, 10.4, 6.6), (0.5, 0.8, 0.5), 'coatdark', 'lantern'),
              E((0, 8.8, 6.8), (1.1, 1.3, 1.1), 'amber', 'lantern', mat='glow'),
              E((0, 10.0, 6.8), (1.0, 0.35, 1.0), 'coatdark', 'lantern')]
    transform(parts, scale=(1.32, 1.32, 1.32))
    return parts


def alleyhound(p):
    """巷尾犬：腿长身瘦的野狗，炭灰毛夹着铁锈色，脖子上一条磨破的绳围巾。"""
    return _hound(p)


def lanewarden(p):
    """护巷犬：巷尾犬进化，胸膛更宽，颈后长出深色鬃毛，眼睛像巷口灯笼一样泛琥珀光。"""
    return _hound(p, big=True)


def _snail_body(p, s=1.0):
    """蜗牛的腹足和头：腹足随爬行前后伸缩，头上一对眼柄。"""
    wave = math.sin(2 * math.pi * p.phase) if _moving(p) else 0.0
    stretch = 1 + 0.08 * wave
    parts = [
        E((0, 2.2, -0.6), (3.2, 2.2, 7.0 * stretch), 'body', 'foot'),
        E((0, 1.0, -0.6), (3.4, 1.0, 7.2 * stretch), 'bodydark', 'foot'),
        E((0, 5.2, 6.4 * stretch), (2.6, 3.0, 2.4), 'body', 'head'),
        E((0, 4.0, 8.4 * stretch), (1.0, 0.35, 0.3), 'bodydark', 'head', mat='flat'),
    ]
    for side in (1, -1):
        stalk = [E((side * 1.3, 8.8, 6.6 * stretch), (0.45, 1.8, 0.45), 'body', 'stalk',
                   rot=(15, 0, -side * 15)),
                 E((side * 1.75, 10.6, 7.1 * stretch), (0.8, 0.8, 0.8), 'body', 'stalk')]
        transform(stalk, R=euler(0, 0, -side * 5 * p.sway), pivot=(side * 1.1, 7.2, 6.4))
        parts += stalk
        parts += [E((side * 1.75, 10.7, 7.75 * stretch), (0.5, 0.6 * max(0.2, p.blink), 0.3), 'eye',
                    'eyes', mat='eye' if p.blink > 0.5 else 'flat')]
    transform(parts, scale=(s, s, s))
    return parts


def _puffs(base, p, n=3, size=1.0):
    """烟囱口冒出的一串白汽：彼此相连地往上、往后飘，随动画相位翻滚。"""
    x, y, z = base
    out = []
    for k in range(n):
        t = (k + (p.phase * 2) % 1) / n
        r = (0.9 + 0.9 * t) * size
        out.append(E((x + 0.6 * math.sin(6 * t + k), y + (0.8 + 3.6 * t) * size,
                      z - 1.6 * t * size), (r, r * 0.9, r), 'steam' if k % 2 else 'steam2',
                     'steam'))
    return out


def steamsnail(p):
    """蒸汽蜗：火 / 钢蜗牛，铆钉铜壳上立着一根小烟囱，走一路冒一路白汽。"""
    parts = _snail_body(p)
    sc, sr = (0, 8.2, -2.4), (4.4, 5.0, 4.8)
    parts += [
        E(sc, sr, 'brass', 'shell', rot=(-10, 0, 0)),
        E((0, 8.0, -2.4), (4.65, 1.3, 5.05), 'iron', 'band', rot=(-10, 0, 0)),
        E((0, 9.0, 2.1), (2.2, 2.2, 0.5), 'irondark', 'spiral', mat='flat'),
        E((0, 9.0, 2.5), (1.0, 1.0, 0.4), 'brass', 'spiral', mat='flat'),
        # 烟囱：铁筒 + 加粗的口沿
        E((0.6, 13.6, -3.4), (0.9, 1.8, 0.9), 'iron', 'chimney'),
        E((0.6, 15.4, -3.4), (1.3, 0.5, 1.3), 'irondark', 'chimney'),
    ]
    # 铆钉：沿铁箍一圈
    for k in range(10):
        a = 2 * math.pi * k / 10
        parts.append(E((4.55 * math.sin(a), 8.0 + 0.8 * math.cos(a), -2.4 + 4.9 * math.cos(a)),
                       (0.4, 0.4, 0.4), 'rivet', 'rivet', mat='flat'))
    return parts + _puffs((0.6, 15.6, -3.4), p, size=1.15)


def locoshell(p):
    """机车螺：蒸汽蜗进化，壳长成一节小机车锅炉：前有烟囱和头灯，两侧是车轮似的轮缘。"""
    parts = _snail_body(p, 1.3)
    spin = p.phase * 360 if _moving(p) else 0
    parts += [
        # 锅炉横卧在背上，前端是深色烟箱，后端是红色司机室。
        E((0, 11.2, -2.0), (4.2, 4.2, 6.6), 'iron', 'boiler'),
        E((0, 11.2, 0.4), (4.35, 4.35, 0.8), 'brass', 'bandA'),
        E((0, 11.2, -4.2), (4.35, 4.35, 0.8), 'brass', 'bandB'),
        E((0, 11.2, 4.0), (3.4, 3.4, 1.4), 'irondark', 'smokebox'),
        E((0, 11.2, 5.3), (2.4, 2.4, 0.3), 'iron', 'smokebox', mat='flat'),
        E((0, 14.0, 5.4), (1.2, 1.1, 0.8), 'lamp', 'lamp', mat='glow'),
        E((0, 14.0, 4.8), (1.5, 1.4, 0.8), 'brass', 'lampring'),
        E((0, 12.8, -8.0), (3.8, 3.8, 2.4), 'cab', 'cab'),
        E((0, 16.4, -8.2), (4.2, 0.6, 2.8), 'irondark', 'roof'),
        *mirror_pair(3.2, (13.6, -8.0), (0.8, 1.0, 1.4), 'window', 'window', mat='flat'),
        # 烟囱 + 汽室圆顶
        E((0, 16.8, 2.2), (1.1, 2.0, 1.1), 'irondark', 'chimney'),
        E((0, 18.8, 2.2), (1.6, 0.7, 1.6), 'irondark', 'chimney'),
        E((0, 15.8, -3.0), (1.4, 1.0, 1.4), 'brass', 'dome'),
    ]
    # 轮缘：每侧三只，轮毂上一根辐条随爬行转动。
    for z in (4.2, -0.4, -5.0):
        for sx in (1, -1):
            parts.append(E((sx * 4.2, 3.4, z), (0.6, 2.1, 2.1), 'irondark', 'wheel'))
            parts.append(E((sx * 4.7, 3.4, z), (0.3, 1.3, 1.3), 'brass', 'hub', mat='flat'))
            spoke = [E((sx * 4.85, 3.4, z), (0.2, 1.7, 0.35), 'irondark', 'hub', mat='flat')]
            transform(spoke, R=euler(sx * spin + z * 30, 0, 0), pivot=(sx * 4.85, 3.4, z))
            parts += spoke
    return parts + _puffs((0, 19.0, 2.2), p, n=3, size=1.2)


def tinbeetle(p):
    """铁皮甲虫：虫 / 钢甲虫，背甲是一块块铆起来的铁皮，额前一只钝头撞角。"""
    parts = [
        E((0, 4.6, 5.4), (3.2, 2.8, 2.8), 'black', 'head'),
        # 钝撞角：粗短的角柱向前上方顶出，端头是一块黄铜钝帽
        E((0, 7.0, 7.4), (1.5, 2.6, 1.5), 'tin2', 'horn', rot=(38, 0, 0)),
        E((0, 9.0, 9.0), (1.9, 1.3, 1.9), 'brass', 'horncap', rot=(38, 0, 0)),
        *face_eyes((0, 4.6, 5.4), (3.2, 2.8, 2.8), 48, 8, (0.6, 0.75, 0.4), p, pal='glow'),
        *mirror_pair(1.3, (3.2, 8.0), (0.5, 0.5, 1.1), 'black', 'mandible', rot=(0, 20, 0)),
    ]
    # 背甲：前胸一块深色铁皮，后面左右两片鞘翅各是一块浅色铁皮，片与片之间自然描出接缝。
    parts.append(E((0, 6.8, 2.6), (4.2, 3.2, 2.4), 'tin', 'pronotum'))
    parts.append(E((0, 6.4, 2.6), (4.4, 0.8, 2.6), 'tindark', 'pronotum'))
    for side in (1, -1):
        c, r = (side * 2.35, 6.4, -2.0), (2.75, 4.0, 5.0)
        parts.append(E(c, r, 'tin2', 'elytron%d' % side, rot=(0, side * 4, side * -6)))
        # 鞘翅外缘一排铆钉
        for zz in (0.8, -1.8, -4.4):
            for xx in (1.2, 3.4):
                u, t = (xx - 2.35) / r[0], (zz - c[2]) / r[2]
                yy = c[1] + r[1] * math.sqrt(max(0.05, 1 - u * u - t * t))
                parts.append(E((side * xx, yy, zz), (0.42, 0.42, 0.42), 'rivet', 'elytron%d' % side,
                               mat='flat'))
    for x in (-2.4, -0.8, 0.8, 2.4):
        parts.append(E((x, 9.7 - 0.12 * x * x, 3.4), (0.4, 0.4, 0.4), 'rivet', 'pronotum',
                       mat='flat'))
    parts += [E((-2.4, 9.4, -3.6), (1.1, 0.4, 1.0), 'rust', 'elytron-1', mat='flat',
                rot=(0, 0, 25))]
    for z, phase in ((3.4, 1), (0.0, -1), (-3.6, 1)):
        for sx in (1, -1):
            sw = p.swing * phase * sx
            parts.append(E((sx * 4.9, 1.8 + max(0, sw) * p.lift * 0.6, z + sw * 1.2),
                           (2.0, 0.7, 0.7), 'black', 'leg', rot=(0, 0, sx * 35)))
    return parts


def clockowl(p):
    """钟表鸮：超能 / 飞行猫头鹰，脸盘是一面车站挂钟，两根指针就是它的眉毛。"""
    hc, hr = (0, 16.8, 0.0), (5.4, 4.8, 3.8)
    dc, dr = (0, 16.8, 3.9), (4.1, 3.9, 1.6)
    def on_dial(x, y, lift=0.0):
        # 表盘球面上 (x, y) 处的 z，用来把刻度、眼睛、指针贴在表面上
        k = max(0.0, 1 - (x / dr[0]) ** 2 - ((y - dc[1]) / dr[1]) ** 2)
        return dc[2] + dr[2] * math.sqrt(k) + lift
    parts = [
        E((0, 9.2, -0.6), (4.8, 5.8, 4.8), 'navy', 'body', rot=(-10, 0, 0)),
        E((0, 8.4, 2.2), (3.4, 4.2, 2.6), 'cream', 'belly'),
        E(hc, hr, 'navy', 'head'),
        # 表盘：黄铜表圈 + 微微鼓起的白色表面
        E((0, 16.8, 3.3), (5.0, 4.8, 1.6), 'brass', 'rim'),
        E(dc, dr, 'dial', 'dial', mat='flat'),
        E((0, 14.2, on_dial(0, 14.2, 0.3)), (0.6, 0.7, 0.7), 'beak', 'beak'),
        *eyes(1.6, 16.2, on_dial(1.6, 16.2, 0.15), (0.75, 1.0, 0.4), p),
        # 耳羽
        *mirror_pair(3.6, (21.0, 0.2), (1.2, 2.0, 0.9), 'navy', 'tuft', rot=(0, 0, -25)),
        E((0, 5.4, -5.4), (2.4, 0.8, 2.6), 'navydark', 'tail', rot=(30, 0, 0)),
        *biped_legs(1.6, 1.6, 0.8, (0.7, 1.5, 0.7), 'brass', p, foot=(0.5, 0.8, (0.8, 0.4, 1.0))),
    ]
    # 刻度：只留 12、3、9 点（6 点被喙挡住），读起来就是一面钟。
    for x, y, r in ((0, 20.0, (0.35, 0.6, 0.2)), (3.45, 16.8, (0.6, 0.35, 0.2)),
                    (-3.45, 16.8, (0.6, 0.35, 0.2))):
        parts.append(E((x, y, on_dial(x, y, 0.2)), r, 'mark', 'mark', mat='flat'))
    # 指针眉毛：从表心向两侧斜上方伸出，压在两眼上方，像 10 点 10 分。
    parts.append(E((0, 17.6, on_dial(0, 17.6, 0.2)), (0.45, 0.45, 0.2), 'brass', 'hands',
                   mat='flat'))
    for s, ln in ((1, 1.6), (-1, 1.3)):
        for k in range(3):
            # 每根指针拆成三段，逐段贴着鼓起的表面，不会一头埋进表盘里
            t = (k + 0.5) / 3
            x, y = s * ln * 1.85 * t * math.cos(math.radians(22)), 17.6 + ln * 1.85 * t * math.sin(
                math.radians(22))
            parts.append(E((x, y, on_dial(x, y, 0.25)), (ln * 0.4, 0.32, 0.3), 'hand', 'hands',
                           mat='flat', rot=(0, 0, s * 22)))
    for s in (1, -1):
        wing = [E((s * 4.7, 9.6, -1.0), (1.3, 4.6, 4.0), 'navydark', 'wing', rot=(-10, 0, 0)),
                E((s * 5.0, 7.0, -1.6), (0.6, 1.6, 2.4), 'brass', 'wing', rot=(-10, 0, 0),
                  mat='flat')]
        transform(wing, R=euler(0, 0, s * p.flap), pivot=(s * 4.0, 12.0, -1))
        parts += wing
    return parts


def origrane(p):
    """纸鹤灵：一只自己会飞的折纸鹤，纸面带一点柿子橙，翅上盖着一枚邮戳。"""
    h = 9.0 + p.bob
    parts = [
        # 身体：左右两片纸面折出背脊，腹下一条柿子橙的折边
        E((1.1, h, -0.4), (1.5, 2.2, 5.0), 'paper', 'bodyL', rot=(0, 0, -32), mat='flat'),
        E((-1.1, h, -0.4), (1.5, 2.2, 5.0), 'paper2', 'bodyR', rot=(0, 0, 32), mat='flat'),
        E((0, h - 1.6, -0.4), (1.0, 0.9, 4.2), 'persim', 'belly', mat='flat'),
        # 颈和头：一根纸条斜向前上，头尖向前折下
        E((0, h + 3.6, 5.2), (0.8, 4.6, 0.9), 'paper', 'neck', rot=(38, 0, 0), mat='flat'),
        E((0, h + 7.2, 8.0), (0.9, 1.1, 2.1), 'paper2', 'head', rot=(20, 0, 0), mat='flat'),
        E((0, h + 6.5, 9.8), (0.5, 0.5, 1.0), 'persim', 'head', rot=(40, 0, 0), mat='flat'),
        *eyes(0.75, h + 7.5, 8.0, (0.45, 0.6, 0.4), p),
        # 尾：同样的纸条，向后上方翘起
        E((0, h + 3.4, -5.8), (0.8, 4.4, 0.9), 'paper2', 'tail', rot=(-44, 0, 0), mat='flat'),
        E((0, h + 6.6, -8.8), (0.6, 1.0, 0.7), 'persim', 'tail', rot=(-44, 0, 0), mat='flat'),
    ]
    for s in (1, -1):
        wing = [E((s * 4.6, h + 0.6, 0.0), (4.4, 0.4, 3.4), 'paper' if s > 0 else 'paper2',
                  'wingA%d' % s, rot=(0, s * 8, 0), mat='flat'),
                E((s * 4.0, h + 0.3, -2.6), (3.4, 0.4, 2.2), 'paper2' if s > 0 else 'paper',
                  'wingB%d' % s, rot=(0, -s * 16, 0), mat='flat'),
                E((s * 8.2, h + 0.7, -0.6), (1.6, 0.42, 2.0), 'persimlight', 'wingA%d' % s,
                  rot=(0, s * 30, 0), mat='flat')]
        if s > 0:
            # 邮戳：柿红方印 + 浅色内框 + 中心一点
            wing += [E((5.0, h + 1.0, 0.6), (1.5, 0.3, 1.5), 'stamp', 'stamp', rot=(0, 45, 0),
                       mat='flat'),
                     E((5.0, h + 1.2, 0.6), (0.9, 0.3, 0.9), 'paper', 'stamp', rot=(0, 45, 0),
                       mat='flat'),
                     E((5.0, h + 1.35, 0.6), (0.4, 0.3, 0.4), 'stamp', 'stamp', mat='flat')]
        # 翅膀上扬成 V 形，扇动时绕肩部转
        transform(wing, R=euler(0, 0, s * (30 + p.flap)), pivot=(s * 1.0, h + 0.4, 0))
        parts += wing
    return parts


# ---------------------------------------------------------------- 物种表

SPECIES = {
    'platcat': dict(build=platcat, rig='meowth', pivot=7, length=14, kind='quad',
                    palette=dict(cream='#efdcb6', white='#faf4e6', grey='#8e8c94', pink='#eeb0a8',
                                 nose='#d27a7a',
                                 blue='#2f5fa8', brass='#e0b448', eye='#2a2030')),
    'alleyhound': dict(build=alleyhound, rig='houndour', pivot=10, length=16, kind='quad',
                       palette=dict(coat='#5e5c68', coatdark='#3a3842', smoke='#9a96a2',
                                    rust='#b4643c', nose='#1e1a1e',
                                    scarf='#c8502c', scarf2='#e8a060', eye='#f0c65a')),
    'lanewarden': dict(build=lanewarden, rig='houndoom', pivot=14, length=22, kind='quad',
                       palette=dict(coat='#6a6874', coatdark='#3a3842', smoke='#a29eaa',
                                    rust='#a85c3a', nose='#1e1a1e',
                                    mane='#24212a', mane2='#33303a', amber='#ffb43c',
                                    eye='#ffbe48')),
    'steamsnail': dict(build=steamsnail, rig='slugma', pivot=6, length=12, kind='crawl',
                       palette=dict(body='#f08a3c', bodydark='#c0602a', brass='#c47c3a',
                                    iron='#5e5a66', irondark='#3e3a46',
                                    rivet='#f0dca0', steam='#f4f4f0', steam2='#d8dee6',
                                    eye='#2a2030')),
    'locoshell': dict(build=locoshell, rig='magcargo', pivot=9, length=16, kind='crawl',
                      palette=dict(body='#ec7a34', bodydark='#b85626', brass='#d0a24a',
                                   iron='#5c5a66', irondark='#3a3842',
                                   cab='#b0402e', window='#f6d88a', lamp='#fff0a0', steam='#f4f4f0',
                                   steam2='#d8dee6',
                                   eye='#2a2030')),
    'tinbeetle': dict(build=tinbeetle, rig='shuckle', pivot=5, length=14, kind='crawl',
                      palette=dict(tin='#6c7c8a', tin2='#a2b0bc', tindark='#4a5664', rust='#c0703a',
                                   black='#2f2a3a',
                                   brass='#d6aa4a', rivet='#3e4854', glow='#f2d24b')),
    'clockowl': dict(build=clockowl, rig='noctowl', pivot=10, length=12, kind='bird',
                     palette=dict(navy='#34427a', navydark='#26305a', cream='#d8cba8',
                                  brass='#d4a640', dial='#f8f6ee',
                                  mark='#2a2a36', hand='#1e1e2a', beak='#e0b04a', eye='#1e1a24')),
    'origrane': dict(build=origrane, rig='butterfree', pivot=10, length=10, kind='fly',
                     palette=dict(paper='#f6f0e2', paper2='#e2d8c6', persim='#f2b48a',
                                  persimlight='#f8d2b4',
                                  stamp='#d8543a', eye='#2a2030')),
}


# ---------------------------------------------------------------- 生成


def build_species(key):
    spec = SPECIES[key]
    pal = {k: ramp(v) for k, v in spec['palette'].items()}
    rig = read_rig(spec['rig'])
    out = {}
    for anim in ANIMS:
        info = rig[anim]
        n = len(info['durations'])
        raw = {d: [] for d in range(5)}
        for i in range(n):
            pose = pose_for(anim, i, info, spec['kind'])
            for d in range(5):
                raw[d].append(render(posed(spec, pose), d, pal))
        flat = [f for d in range(5) for f in raw[d]]
        fw, fh, cropped = crop_frames(flat)
        rows = [cropped[d * n:(d + 1) * n] for d in range(5)] + [None, None, None]
        for d, src in MIRROR.items():
            rows[d] = [np.ascontiguousarray(f[:, ::-1]) for f in rows[src]]
        out[anim] = dict(fw=fw, fh=fh, rows=rows, info=info)
    return out


def write_species(key, anims):
    folder = ASSETS / key
    folder.mkdir(parents=True, exist_ok=True)
    for name, a in anims.items():
        sheet(a['rows'], a['fw'], a['fh']).save(folder / f'{name}-Anim.png', optimize=True)
    (folder / 'AnimData.xml').write_text(anim_xml(anims))
    (folder / 'credits.txt').write_text(CREDITS.format(rig=SPECIES[key]['rig']))


def main(keys):
    built = {}
    for key in keys:
        anims = build_species(key)
        write_species(key, anims)
        built[key] = anims
        print(key, {n: (a['fw'], a['fh'], len(a['rows'][0])) for n, a in anims.items()},
              'silhouette', silhouette(anims))
    record_silhouettes({k: silhouette(a) for k, a in built.items()})
    if set(keys) == set(SPECIES):
        SHEET.parent.mkdir(parents=True, exist_ok=True)
        contact_sheet(built).convert('RGB').save(SHEET, optimize=True)
        print('contact sheet', SHEET.relative_to(ROOT))
    return built


if __name__ == '__main__':
    main(sys.argv[1:] or list(SPECIES))
