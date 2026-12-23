"""第五章原创伙伴（雷鸣峡谷、断崖风道、废弃研究所）的像素图生成器。

用法（仓库根目录）：
    python3 adventure/tools/art_gen/chapter5.py            # 生成全部 11 个形态 + 对照表 + 剪影
    python3 adventure/tools/art_gen/chapter5.py labmouse   # 只生成一个

部件、渲染、动画姿势和输出格式全部沿用 creatures.py / render.py：这里只描述 11 个新形态，
运行时并入 creatures.SPECIES，再交给 build_species / write_species。
对照表写到 docs/art/chapter5_creatures.png；剪影尺寸并入 data/battle_sprite_silhouettes.json。
帧数和每帧时长沿用一只体型相近的现有角色（rig），画面全部程序化生成，不读取也不描摹任何现有角色图。
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import creatures  # noqa: E402
from creatures import E, mirror_pair, eyes, eyes_on, quad_legs, biped_legs  # noqa: E402
from render import euler, transform  # noqa: E402

SHEET = creatures.ROOT / 'docs/art/chapter5_creatures.png'
CREDITS = '本形态为项目原创，由 adventure/tools/art_gen/chapter5.py 程序化生成（帧数与时长参照 {rig} 的 AnimData）。\n'


def bolt(parts, x, y, z, size, pal, group, rot=0, mat='glow'):
    """一道小闪电：三段斜着错开的扁片拼成 Z 字。"""
    seg = []
    for k, (dx, dy, ang) in enumerate(((0.0, size * 1.1, -25), (size * 0.35, 0.0, 35),
                                       (0.0, -size * 1.1, -25))):
        seg.append(E((x + dx, y + dy, z), (size * 0.35, size * 0.75, 0.25), pal, group,
                     rot=(0, 0, ang), mat=mat))
    transform(seg, R=euler(0, 0, rot), pivot=(x, y, z))
    parts += seg


# ---------------------------------------------------------------- 电纹鼠 / 涌雷鼠


def _mouse(p, big=False):
    body_c, body_r = (0, 4.6, -0.6), (3.8, 3.6, 5.0)
    head_c, head_r = (0, 6.4, 4.4), (3.2, 3.0, 3.0)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 3.8, 1.0), (2.8, 2.6, 3.4), 'belly', 'body'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 5.6, 7.0), (1.4, 1.2, 1.4), 'fur', 'head'),
        E((0, 5.8, 8.3), (0.55, 0.5, 0.4), 'nose', 'nose'),
        *eyes_on(head_c, head_r, 36, 18, (0.75, 0.95, 0.5), p),
        *quad_legs(2.4, 2.8, -3.6, 1.3, (1.0, 1.3, 1.2), 'paw', p, stride=1.0),
    ]
    # 圆耳，内侧一圈发光的电纹
    for sx in (1, -1):
        ear = [E((sx * 2.6, 9.6, 3.6), (1.9, 2.1, 0.6), 'fur', 'ear', rot=(0, 0, -sx * 20)),
               E((sx * 2.6, 9.6, 3.9), (1.2, 1.4, 0.3), 'glow', 'ear', rot=(0, 0, -sx * 20),
                 mat='glow')]
        transform(ear, R=euler(0, 0, -sx * 6 * p.sway), pivot=(sx * 2.0, 8.4, 3.6))
        parts += ear
    # 背上的电纹：三道发光横条（实验留下的编号纹样）
    for k, z in enumerate((-2.6, -0.6, 1.4)):
        parts.append(E((0, body_c[1] + body_r[1] * 0.93, z), (2.2, 0.3, 0.45), 'glow', 'stripe',
                       mat='glow'))
    # 插头般的长尾：一节节弯上去，尾尖两根金属针
    tail = []
    for k in range(6):
        t = k / 5
        tail.append(E((0.6 * math.sin(2 * math.pi * (t - p.phase)) * 0.6, 3.6 + 4.4 * t * t,
                       -5.6 - 2.6 * t), (0.45, 0.45, 0.8), 'tail', 'tail'))
    tail += mirror_pair(0.35, (8.6, -8.6), (0.18, 0.9, 0.18), 'metal', 'plug')
    parts += tail
    if big:
        # 涌雷鼠：耳朵变成两片电极，颈上一圈金属环，背纹连成一整条发光脊
        parts.append(E((0, 7.8, 2.2), (3.0, 0.7, 2.4), 'metal', 'collar'))
        parts.append(E((0, 8.0, 3.0), (0.6, 0.5, 0.4), 'tag', 'tag', mat='flat'))
        parts.append(E((0, body_c[1] + body_r[1] * 0.96, -0.6), (0.9, 0.4, 4.0), 'glow', 'spine',
                       mat='glow'))
        for sx in (1, -1):
            parts.append(E((sx * 3.4, 11.4, 3.2), (0.4, 1.6, 0.4), 'metal', 'prong',
                           rot=(0, 0, -sx * 25)))
        bolt(parts, 0, 12.6, -9.6, 1.4, 'glow', 'spark', rot=20 * p.sway)
        transform(parts, scale=(1.3, 1.3, 1.3))
    else:
        transform(parts, scale=(1.08, 1.08, 1.08))
    return parts


def labmouse(p):
    """电纹鼠：灰白的小鼠，耳内和背上有发光的电纹，尾巴尖是两根插头似的金属针。"""
    return _mouse(p)


def surgemouse(p):
    """涌雷鼠：电纹鼠进化，耳朵变成电极，颈上套着一圈旧金属环，背上整条电脊。"""
    return _mouse(p, big=True)


# ---------------------------------------------------------------- 电羽雀 / 雷冠雀


def _finch(p, big=False):
    flap = p.flap
    parts = [
        E((0, 8.0, -0.4), (3.8, 4.2, 4.8), 'yellow', 'body', rot=(-18, 0, 0)),
        E((0, 7.4, 1.8), (2.8, 3.2, 2.6), 'cream', 'body'),
        E((0, 12.8, 2.0), (3.3, 3.1, 3.3), 'yellow', 'head'),
        E((0, 12.4, 5.8), (0.9, 0.7, 1.6), 'beak', 'beak'),
        *eyes_on((0, 12.8, 2.0), (3.3, 3.1, 3.3), 44, 14, (0.7, 1.0, 0.6), p),
        # 眼后一道黑色闪电纹
        *mirror_pair(2.9, (12.0, 1.2), (0.3, 0.5, 1.6), 'black', 'mask', rot=(0, 0, 0), mat='flat'),
        E((0, 5.2, -6.0), (1.6, 0.6, 3.0), 'black', 'tail', rot=(35, 0, 0)),
        *biped_legs(1.4, 2.2, 0.4, (0.5, 1.8, 0.5), 'leg', p, foot=(0.6, 0.9, (0.55, 0.4, 1.1))),
    ]
    # 头顶的冠羽：小雀是三根短羽，雷冠雀是一排竖起的闪电冠
    if big:
        for k, (z, h) in enumerate(((3.6, 2.4), (2.0, 3.4), (0.2, 3.0), (-1.6, 2.2))):
            parts.append(E((0, 16.0 + h * 0.5, z), (0.45, h, 0.9), 'crest' if k % 2 else 'glow',
                           'crest', rot=(-20 + 15 * k, 0, 0),
                           mat='glow' if k % 2 == 0 else 'shade'))
        parts.append(E((0, 5.0, -7.6), (2.6, 0.6, 3.8), 'black', 'tail', rot=(30, 0, 0)))
        bolt(parts, 0, 4.6, -10.4, 1.2, 'glow', 'tailbolt', rot=-30)
    else:
        for k, z in enumerate((2.6, 1.6, 0.6)):
            parts.append(E((0, 16.2, z), (0.35, 1.3, 0.6), 'crest', 'crest',
                           rot=(-25 + 18 * k, 0, 0)))
    for s in (1, -1):
        wing = [E((s * 4.0, 8.4, -1.2), (1.0, 3.2, 4.4), 'yellow', 'wing', rot=(-15, 0, 0)),
                E((s * 4.3, 7.2, -2.6), (0.6, 1.6, 2.6), 'black', 'wing', rot=(-15, 0, 0),
                  mat='flat'),
                E((s * 4.4, 9.4, -0.4), (0.5, 0.9, 1.6), 'glow', 'wing', rot=(-15, 0, 0),
                  mat='glow')]
        transform(wing, R=euler(0, 0, s * flap), pivot=(s * 3.2, 10.2, -1))
        parts += wing
    transform(parts, scale=(1.18, 1.18, 1.18) if big else (1.0, 1.0, 1.0))
    return parts


def voltfinch(p):
    """电羽雀：黄羽小雀，翼尖一抹电光，雷雨前成群停在峡谷的铁索上。"""
    return _finch(p)


def stormcrest(p):
    """雷冠雀：电羽雀进化，头顶竖起一排闪电冠羽，尾羽尖拖着一道电弧。"""
    return _finch(p, big=True)


# ---------------------------------------------------------------- 云鳐 / 雷云鳐


def _ray(p, big=False):
    h = 7.0 + p.bob
    span = 9.0 if big else 7.0
    parts = [
        E((0, h, 0), (3.0, 1.6, 4.6), 'top', 'body'),
        E((0, h - 0.6, 0.4), (2.6, 1.0, 4.0), 'belly', 'body'),
        *eyes(1.5, h + 1.1, 3.6, (0.6, 0.75, 0.4), p),
        # 头前两片小鳍角
        *mirror_pair(1.6, (h + 0.2, 4.8), (0.5, 0.4, 1.2), 'top', 'horn', rot=(0, 20, 0)),
    ]
    for s in (1, -1):
        fin = [E((s * (span * 0.55), h + 0.1, -0.6), (span * 0.55, 0.5, 3.6), 'top', 'fin',
                 rot=(0, s * 12, 0)),
               E((s * (span * 0.55), h - 0.2, -0.4), (span * 0.48, 0.35, 3.0), 'belly', 'fin',
                 rot=(0, s * 12, 0)),
               E((s * span * 0.85, h + 0.5, -1.2), (1.2, 0.3, 1.0), 'glow', 'finspot', mat='glow')]
        transform(fin, R=euler(0, 0, s * (10 + p.flap * 0.8)), pivot=(s * 2.2, h, 0))
        parts += fin
    # 尾巴：细长一条，尾尖一团小云
    for k in range(5):
        t = k / 4
        parts.append(E((0.8 * math.sin(2 * math.pi * (t - p.phase)) * t, h - 0.2 * k,
                        -4.6 - 2.0 * k), (0.45 - 0.05 * k, 0.45 - 0.05 * k, 1.2), 'top', 'tail'))
    # 身下托着的云团
    cloud = ((0, -2.6, 0, 2.6), (2.2, -2.8, -1.4, 1.9), (-2.2, -2.8, -1.0, 2.0),
             (0, -2.9, -2.6, 1.8))
    for k, (x, dy, z, r) in enumerate(cloud):
        parts.append(E((x, h + dy, z), (r, r * 0.62, r), 'cloud' if k % 2 else 'cloud2',
                       'cloud%d' % k, alpha=225))
    if big:
        # 雷云鳐：背上两道发光电纹，云团变成乌云，云里垂下两道小闪电
        for x in (1.0, -1.0):
            parts.append(E((x, h + 1.5, -0.2), (0.3, 0.25, 3.2), 'glow', 'stripe', mat='glow'))
        for x, z in ((1.6, -0.6), (-1.4, -1.8)):
            bolt(parts, x, h - 5.0, z, 0.9, 'glow', 'drop%d' % int(z * 10))
        transform(parts, scale=(1.15, 1.15, 1.15))
    return parts


def nimbray(p):
    """云鳐：浅蓝色的小鳐，身下托着一团云，雷雨天在峡谷风道里滑翔。"""
    return _ray(p)


def stormray(p):
    """雷云鳐：云鳐进化，鳍翼更宽，身下的云变成乌云，云里垂下细小的闪电。"""
    return _ray(p, big=True)


# ---------------------------------------------------------------- 缆线蛇


def cablesnake(p):
    """缆线蛇：深灰的蛇，身上一节节套着铜色接头，像一条活过来的旧电缆；舌尖是两股铜丝。"""
    moving = 1.0 if (p.swing or p.lift) else 0.35
    parts = []
    n = 11
    for k in range(n):
        t = k / (n - 1)
        z = 3.0 - t * 13.0
        x = 1.6 * math.sin(2 * math.pi * (t * 1.2 - p.phase)) * moving * (0.4 + t)
        rr = 1.7 - 0.9 * t
        parts.append(E((x, rr * 0.95, z), (rr, rr * 0.9, 1.6), 'cable', 'seg%d' % k))
        if k % 3 == 1:
            parts.append(E((x, rr * 0.95, z), (rr * 1.12, rr * 1.0, 0.45), 'copper', 'ring%d' % k))
    # 尾尖：一个插头
    tx = 1.6 * math.sin(2 * math.pi * (1.2 - p.phase)) * moving * 1.4
    parts.append(E((tx, 0.8, -10.6), (0.7, 0.6, 1.0), 'copper', 'plug'))
    parts += [E((tx + d, 0.8, -11.8), (0.15, 0.15, 0.6), 'metal', 'pin') for d in (0.3, -0.3)]
    sway = 0.7 * math.sin(2 * math.pi * p.phase) * moving
    head_c, head_r = (sway, 6.6, 6.0), (1.8, 1.4, 2.4)
    parts += [
        E((sway * 0.4, 3.2, 4.2), (1.5, 2.0, 1.5), 'cable', 'neck', rot=(25, 0, 0)),
        E((sway * 0.7, 5.4, 5.0), (1.3, 1.6, 1.3), 'cable', 'neck', rot=(10, 0, 0)),
        E(head_c, head_r, 'cable', 'head'),
        E((sway, 7.6, 5.4), (1.5, 0.5, 1.8), 'copper', 'cap'),
        *eyes_on(head_c, head_r, 40, 14, (0.5, 0.6, 0.4), p, pal='eye'),
        E((sway, 6.0, 8.6), (0.2, 0.15, 0.9), 'copper', 'tongue'),
        *[E((sway + d, 6.0, 9.6), (0.12, 0.12, 0.5), 'copper', 'tongue', rot=(0, d * 60, 0))
          for d in (0.25, -0.25)],
    ]
    bolt(parts, sway, 9.4, 5.0, 0.6, 'glow', 'spark', rot=15 * p.sway)
    transform(parts, scale=(1.18, 1.18, 1.18))
    return parts


# ---------------------------------------------------------------- 雷鬃狼 / 雷暴狼


def _wolf(p, big=False):
    body_c, body_r = (0, 7.0, -0.8), (3.6, 3.4, 6.4)
    head_c, head_r = (0, 9.6, 6.4), (2.8, 2.6, 3.0)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 5.8, 0.6), (2.6, 2.2, 4.4), 'belly', 'body'),
        E((0, 8.6, 4.2), (2.4, 2.6, 2.4), 'fur', 'neck'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 8.6, 9.2), (1.5, 1.2, 1.8), 'belly', 'snout'),
        E((0, 9.0, 10.8), (0.6, 0.5, 0.4), 'nose', 'nose'),
        *eyes_on(head_c, head_r, 34, 16, (0.65, 0.6, 0.45), p, pal='eye'),
        *quad_legs(2.2, 3.4, -5.0, 2.6, (1.1, 2.6, 1.2), 'leg', p, stride=1.6),
    ]
    # 三角耳
    parts += mirror_pair(1.7, (12.4, 5.6), (0.9, 1.9, 0.5), 'fur', 'ear', rot=(0, 0, -12))
    parts += mirror_pair(1.7, (12.3, 5.9), (0.5, 1.2, 0.2), 'glow', 'ear', rot=(0, 0, -12),
                         mat='glow')
    # 鬃毛：脖子到背上一排锯齿状的电光鬃
    n = 6 if big else 4
    for k in range(n):
        z = 4.6 - k * (2.0 if big else 2.4)
        hgt = (2.6 if big else 1.8) - 0.15 * k
        parts.append(E((0, body_c[1] + body_r[1] * 0.9 + hgt * 0.5 + (1.4 if k == 0 else 0), z),
                       (0.9, hgt, 0.9), 'mane' if k % 2 else 'glow', 'mane%d' % k, rot=(-30, 0, 0),
                       mat='glow' if k % 2 == 0 else 'shade'))
    # 尾巴：闪电形
    bolt(parts, 0, 9.0, -8.4, 1.4 if big else 1.0, 'glow', 'tail', rot=-35 + 10 * p.sway)
    parts.append(E((0, 7.4, -7.0), (0.8, 0.8, 1.6), 'fur', 'tailroot', rot=(30, 0, 0)))
    if big:
        # 雷暴狼：脸上两道深色纹，肩上一对发光的电纹，爪子包着金属色
        parts += mirror_pair(1.6, (10.4, 8.0), (0.3, 0.25, 1.4), 'dark', 'mark', mat='flat')
        parts += mirror_pair(3.2, (8.6, 2.0), (0.4, 1.6, 0.4), 'glow', 'shoulder', mat='glow',
                             rot=(0, 0, 20))
        for leg in [q for q in parts if q.group == 'leg']:
            parts.append(E((leg.c[0], leg.c[1] - 2.2, leg.c[2] + 0.6), (1.2, 0.5, 1.4), 'claw',
                           'claw'))
        transform(parts, scale=(1.22, 1.22, 1.22))
    return parts


def stormwolf(p):
    """雷鬃狼：灰蓝色的狼，脖子到背上一排电光鬃毛，尾巴是一道闪电；雷雨天成群下山。"""
    return _wolf(p)


def stormfang(p):
    """雷暴狼：雷鬃狼进化，鬃毛更长更亮，肩上发光的电纹，爪子像金属。"""
    return _wolf(p, big=True)


# ---------------------------------------------------------------- 噪点灵


def glitchling(p):
    """噪点灵：一团闪烁的方块像素，像旧显示器上跳出来的错误画面；没有固定的形状，只有两只眼睛总在。"""
    h = 7.0 + p.bob
    parts = [E((0, h, 0), (3.6, 3.6, 3.2), 'screen', 'core')]
    # 一圈错位的“像素块”，随动画相位跳动
    for k in range(10):
        a = 2 * math.pi * k / 10
        jitter = 0.6 * math.sin(7 * a + 2 * math.pi * p.phase * 3)
        x, y = (3.6 + jitter) * math.cos(a), h + (3.4 + jitter) * math.sin(a)
        pal = ('pix', 'pix2', 'pix3')[k % 3]
        parts.append(E((x, y, 0.6 * math.sin(a * 3)), (1.1, 1.1, 1.1), pal, 'pix%d' % k,
                       mat='flat'))
    # 两三条横向扫描线
    for k, dy in enumerate((-1.6, 0.4, 2.0)):
        parts.append(E((0.6 * math.sin(2 * math.pi * p.phase + k), h + dy, 3.0), (3.0, 0.22, 0.3),
                       'scan', 'scan', mat='glow'))
    blink = max(0.2, p.blink)
    parts += mirror_pair(1.4, (h + 0.6, 3.1), (0.8, 0.9 * blink, 0.3), 'eye', 'eyes', mat='glow')
    parts.append(E((0, h - 1.4, 3.1), (1.0, 0.25, 0.3), 'pix2', 'mouth', mat='flat'))
    # 底下拖着一条细细的“信号线”
    for k in range(4):
        parts.append(E((0.5 * math.sin(2 * math.pi * (k / 4 - p.phase)), h - 4.2 - 1.0 * k,
                        -0.4 * k), (0.35, 0.6, 0.35), 'pix3', 'tail', mat='flat'))
    transform(parts, scale=(1.05, 1.05, 1.05))
    return parts


# ---------------------------------------------------------------- 鸣霆（传说）


def thundrel(p):
    """鸣霆：雷雨里才现身的峡谷之主，像鹿又像鸟的四足兽，双翼是两片雷云，额上一对闪电形的角。"""
    body_c, body_r = (0, 10.2, -0.6), (4.4, 4.2, 7.0)
    head_c, head_r = (0, 15.6, 7.4), (2.8, 2.6, 3.2)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 9.0, 0.8), (3.4, 3.0, 5.0), 'belly', 'body'),
        E((0, 13.4, 5.0), (2.4, 3.4, 2.4), 'fur', 'neck', rot=(-25, 0, 0)),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 14.6, 10.2), (1.6, 1.3, 1.8), 'belly', 'snout'),
        *eyes_on(head_c, head_r, 32, 18, (0.7, 0.7, 0.5), p, pal='eye'),
        *quad_legs(2.6, 4.2, -5.4, 3.6, (1.1, 3.6, 1.2), 'leg', p, stride=1.6),
        # 胸前一块发光的雷纹
        E((0, 11.4, 5.6), (1.8, 1.8, 0.6), 'glow', 'chest', mat='glow', rot=(0, 0, 45)),
    ]
    for leg in [q for q in parts if q.group == 'leg']:
        parts.append(E((leg.c[0], leg.c[1] - 3.2, leg.c[2] + 0.4), (1.3, 0.6, 1.5), 'hoof', 'hoof'))
    # 闪电角
    for sx in (1, -1):
        horn = []
        bolt(horn, sx * 1.8, 20.0, 6.6, 1.3, 'horn', 'horn', rot=-sx * 20, mat='glow')
        parts += horn
    # 鬃：一条长长的白色云鬃
    for k in range(5):
        parts.append(E((0, 16.8 - k * 1.6, 5.4 - k * 1.8), (1.0, 1.4, 1.4), 'mane', 'mane%d' % k,
                       rot=(-30, 0, 0)))
    # 雷云双翼：几团云叠成翼形，翼下缘一道电光
    for s in (1, -1):
        wing = [E((s * 6.0, 15.6, -1.4), (4.0, 2.0, 3.6), 'cloud', 'wing', alpha=235),
                E((s * 9.6, 17.0, -2.6), (3.2, 1.7, 2.8), 'cloud2', 'wing', alpha=235),
                E((s * 12.4, 18.4, -3.6), (2.2, 1.3, 2.0), 'cloud', 'wing', alpha=235),
                E((s * 8.4, 14.0, -2.0), (5.2, 0.35, 0.6), 'glow', 'wingbolt', mat='glow',
                  rot=(0, 0, s * 12))]
        transform(wing, R=euler(0, 0, s * (12 + p.flap * 0.6)), pivot=(s * 3.6, 14.0, -1))
        parts += wing
    # 尾巴：一道长闪电
    bolt(parts, 0, 12.6, -9.0, 1.6, 'glow', 'tail', rot=-40 + 8 * p.sway)
    transform(parts, scale=(1.06, 1.06, 1.06))
    return parts


# ---------------------------------------------------------------- 物种表

CH5_SPECIES = {
    'labmouse': dict(build=labmouse, rig='rattata', pivot=5, length=12, kind='quad',
                     palette=dict(fur='#d4d8de', belly='#f2f2f0', nose='#f08aa0', paw='#e8b0b0',
                                  tail='#b8bcc4',
                                  metal='#8e98a6', glow='#7ae8ff', eye='#1e1a24')),
    'surgemouse': dict(build=surgemouse, rig='raticate', pivot=6, length=14, kind='quad',
                       palette=dict(fur='#9aa4b4', belly='#e0e4ea', nose='#e87a92', paw='#d89c9c',
                                    tail='#808898',
                                    metal='#c8a060', tag='#f2e6c0', glow='#8af0ff', eye='#1e1a24')),
    'voltfinch': dict(build=voltfinch, rig='natu', pivot=8, length=12, kind='bird',
                      palette=dict(yellow='#f2cc3a', cream='#fff2c0', beak='#e88a2a',
                                   black='#2a2830', crest='#f6e07a',
                                   leg='#c87a3a', glow='#fff6a0', eye='#1e1a24')),
    'stormcrest': dict(build=stormcrest, rig='pidgeot', pivot=10, length=12, kind='bird',
                       palette=dict(yellow='#e8b82a', cream='#fbe8a8', beak='#d8702a',
                                    black='#24222c', crest='#3a3a56',
                                    leg='#b86a32', glow='#fff4a0', eye='#1e1a24')),
    'nimbray': dict(build=nimbray, rig='zubat', pivot=7, length=10, kind='fly',
                    palette=dict(top='#9ab8e0', belly='#e6eef8', cloud='#f4f6fa', cloud2='#dce2ec',
                                 glow='#fff4a0',
                                 eye='#1e1a24')),
    'stormray': dict(build=stormray, rig='mantine', pivot=8, length=10, kind='fly',
                     palette=dict(top='#56709a', belly='#c8d4e6', cloud='#7a8294', cloud2='#5e6678',
                                  glow='#fff09a',
                                  eye='#1e1a24')),
    'cablesnake': dict(build=cablesnake, rig='ekans', pivot=5, length=16, kind='crawl',
                       palette=dict(cable='#3e3e48', copper='#c8783a', metal='#c0c4cc',
                                    glow='#9af0ff', eye='#ffd23a')),
    'stormwolf': dict(build=stormwolf, rig='growlithe', pivot=7, length=14, kind='quad',
                      palette=dict(fur='#6a7a98', belly='#c4ccda', nose='#24222c', leg='#56647e',
                                   mane='#3c4a66',
                                   glow='#fff07a', eye='#ffe04a')),
    'stormfang': dict(build=stormfang, rig='arcanine', pivot=9, length=16, kind='quad',
                      palette=dict(fur='#3e4a66', belly='#9aa6bc', nose='#1a1820', leg='#323c54',
                                   mane='#24304a',
                                   glow='#fff27a', dark='#1a1e2c', claw='#c0c6d2', eye='#ffe04a')),
    'glitchling': dict(build=glitchling, rig='zubat', pivot=7, length=8, kind='fly',
                       palette=dict(screen='#2a3a4a', pix='#7af0e0', pix2='#f07ad0', pix3='#e8f07a',
                                    scan='#c8fff6',
                                    eye='#ffffff')),
    'thundrel': dict(build=thundrel, rig='stantler', pivot=12, length=14, kind='quad',
                     palette=dict(fur='#e8e0c8', belly='#faf6ea', leg='#c8c0a8', hoof='#5a5a6a',
                                  horn='#ffe25a',
                                  mane='#ffffff', cloud='#8a92a6', cloud2='#6e768a', glow='#fff26a',
                                  eye='#3a68c8')),
}


def write_species(key, anims):
    creatures.write_species(key, anims)
    (creatures.ASSETS / key / 'credits.txt').write_text(CREDITS.format(rig=CH5_SPECIES[key]['rig']))


def main(keys):
    creatures.SPECIES.update(CH5_SPECIES)
    built = {}
    for key in keys:
        if key not in CH5_SPECIES:
            raise SystemExit('unknown chapter 5 form: %s' % key)
        anims = creatures.build_species(key)
        write_species(key, anims)
        built[key] = anims
        print(key, {n: (a['fw'], a['fh'], len(a['rows'][0])) for n, a in anims.items()},
              'silhouette', creatures.silhouette(anims))
    creatures.record_silhouettes({k: creatures.silhouette(a) for k, a in built.items()})
    if set(keys) == set(CH5_SPECIES):
        SHEET.parent.mkdir(parents=True, exist_ok=True)
        creatures.contact_sheet(built).convert('RGB').save(SHEET, optimize=True)
        print('contact sheet', SHEET.relative_to(creatures.ROOT))
    return built


if __name__ == '__main__':
    main(sys.argv[1:] or list(CH5_SPECIES))
