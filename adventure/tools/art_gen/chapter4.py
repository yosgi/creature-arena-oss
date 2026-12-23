"""第四章原创伙伴（雾港古城、钟楼区、城外雾林）的像素图生成器。

用法（仓库根目录）：
    python3 adventure/tools/art_gen/chapter4.py              # 生成全部 10 个形态 + 对照表 + 剪影
    python3 adventure/tools/art_gen/chapter4.py lanternwisp  # 只生成一个

部件、渲染、动画姿势和输出格式全部沿用 creatures.py / render.py：这里只描述 10 个新形态，
运行时并入 creatures.SPECIES，再交给 build_species / write_species（做法和 chapter3.py 一样）。
对照表写到 docs/art/chapter4_creatures.png；剪影尺寸并入 data/battle_sprite_silhouettes.json。
帧数和每帧时长沿用一只体型相近的现有角色（rig），画面全部程序化生成，不读取也不描摹任何现有角色图。
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import creatures  # noqa: E402
from creatures import E, mirror_pair, eyes, eyes_on, quad_legs  # noqa: E402
from render import euler, transform  # noqa: E402

SHEET = creatures.ROOT / 'docs/art/chapter4_creatures.png'
CREDITS = '本形态为项目原创，由 adventure/tools/art_gen/chapter4.py 程序化生成（帧数与时长参照 {rig} 的 AnimData）。\n'


def ring(c, r, n, size, pal, group, y_off=0.0, phase=0.0, mat='shade'):
    """绕竖轴摆一圈小部件（灯笼的竹骨、齿轮的齿）。"""
    out = []
    for k in range(n):
        a = 2 * math.pi * k / n + phase
        out.append(E((c[0] + r * math.sin(a), c[1] + y_off, c[2] + r * math.cos(a)), size, pal,
                     group, rot=(0, math.degrees(a), 0), mat=mat))
    return out


def flame(c, s, p, pal_out='flame', pal_in='flamecore', group='flame'):
    """一朵小火苗：外焰 + 内芯，随 sway 轻轻晃（发光材质，不吃光照）。"""
    lean = 8 * p.sway
    f = [E((c[0], c[1] + s * 0.6, c[2]), (s * 0.55, s * 1.05, s * 0.5), pal_out, group, mat='glow'),
         E((c[0], c[1] + s * 0.45, c[2] + 0.1), (s * 0.3, s * 0.6, s * 0.3), pal_in, group,
           mat='glow')]
    transform(f, R=euler(0, 0, lean), pivot=c)
    return f


# ---------------------------------------------------------------- 提灯魂 / 宫灯魂


def _paper_lantern(h, rx, ry, ribs, p, cap=2.2):
    """竖着的椭圆纸灯笼：鼓肚纸身 + 一道道横向竹骨 + 上下两块深色木盖。"""
    parts = [E((0, h, 0), (rx, ry, rx), 'paper', 'body'),
             E((0, h + ry + 0.1, 0), (cap, 0.5, cap), 'cap', 'cap'),
             E((0, h - ry - 0.1, 0), (cap * 0.92, 0.55, cap * 0.92), 'cap', 'cap')]
    for k in range(1, ribs + 1):
        dy = ry * (2 * k / (ribs + 1) - 1)
        rr = rx * math.sqrt(max(0.0, 1 - (dy / ry) ** 2)) + 0.12
        parts += ring((0, h + dy, 0), rr, 24, (0.3, 0.5, 1.1), 'rib', 'rib', mat='flat')
    return parts


def _glow_face(h, z, w, hgt, eye_dx, eye_s, p):
    """纸里透出来的一团暖光就是脸，两朵小火苗是眼睛（眨眼时火苗缩小）。"""
    parts = [E((0, h + 0.8, z), (w, hgt, 0.9), 'glowface', 'face', mat='glow')]
    k = max(0.3, p.blink)
    for sx in (1, -1):
        # 火苗形的眼睛：深橙红的外焰压在亮黄的光上，才看得出是一双眼。
        eye = [E((sx * eye_dx, h + 0.9, z + 0.75), (eye_s * 0.5, eye_s * 0.9 * k, 0.3), 'flame',
                 'eye', mat='flat'),
               E((sx * eye_dx, h + 0.9 + eye_s * 0.7 * k, z + 0.75),
                 (eye_s * 0.2, eye_s * 0.35 * k, 0.3), 'flame', 'eye', mat='flat')]
        transform(eye, R=euler(0, 0, 10 * p.sway), pivot=(sx * eye_dx, h + 0.9, z))
        parts += eye
    return parts


def lanternwisp(p):
    """提灯魂：一盏自己飘着的竖椭圆纸灯笼。一道道竹骨勒出鼓肚，上下两块深色木盖，顶上一个提环，
    底下垂着红穗子；纸里透出的暖光就是脸，两朵小火苗是眼睛。"""
    h = 9.0 + p.bob
    parts = _paper_lantern(h, 3.6, 4.8, 3, p, cap=1.8)
    # 顶上的提环：一道细细的竹弓
    for k in range(9):
        a = math.pi * k / 8
        parts.append(E((1.5 * math.cos(a), h + 5.1 + 1.9 * math.sin(a), 0), (0.36, 0.36, 0.36),
                       'handle', 'handle', mat='flat'))
    # 正面一块旧补丁
    parts.append(E((2.0, h - 2.8, 2.9), (0.8, 0.7, 0.3), 'patch', 'patch', mat='flat',
                   rot=(0, 30, 12)))
    parts += _glow_face(h, 3.1, 2.7, 2.3, 1.25, 1.5, p)
    # 穗子：一根绳 + 一簇流苏，跟着摆
    tassel = [E((0, h - 6.2, 0), (0.25, 1.2, 0.25), 'tassel', 'tassel'),
              E((0, h - 8.0, 0), (0.85, 1.3, 0.85), 'tassel', 'tassel'),
              E((0, h - 7.0, 0), (0.55, 0.35, 0.55), 'cap', 'tassel')]
    transform(tassel, R=euler(10 * p.sway, 0, 14 * p.sway), pivot=(0, h - 5.2, 0))
    parts += tassel
    transform(parts, scale=(1.4, 1.4, 1.4))
    return parts


def lanternshade(p):
    """宫灯魂：提灯魂进化成一盏六角宫灯。同样的红纸竹骨和透光的脸，外面多了金色木框、翘角小屋顶和四角挂穗，
    纸袖一样的两只小手提着自己的灯火。"""
    h = 12.0 + p.bob
    parts = _paper_lantern(h, 4.6, 5.0, 3, p, cap=4.4)
    parts += [
        # 小屋顶 + 宝珠
        E((0, h + 6.6, 0), (4.6, 1.3, 4.6), 'roof', 'roof'),
        E((0, h + 8.3, 0), (0.9, 0.9, 0.9), 'gold', 'roof', mat='glow'),
    ]
    # 六根金色立柱（框）
    parts += ring((0, h, 0), 4.9, 6, (0.42, 5.0, 0.42), 'gold', 'post', phase=math.pi / 6)
    # 屋檐四角翘起的小钩，挂着穗子
    for k in range(4):
        a = 2 * math.pi * k / 4 + math.pi / 4
        x, z = 5.4 * math.sin(a), 5.4 * math.cos(a)
        parts.append(E((x, h + 6.2, z), (0.7, 0.45, 0.7), 'gold', 'eave'))
        tassel = [E((x, h + 3.8, z), (0.22, 1.8, 0.22), 'tassel', 'tassel%d' % k),
                  E((x, h + 1.4, z), (0.6, 1.0, 0.6), 'tassel', 'tassel%d' % k)]
        transform(tassel, R=euler(8 * p.sway, 0, 10 * p.sway), pivot=(x, h + 6.0, z))
        parts += tassel
    parts += _glow_face(h, 4.2, 3.0, 2.7, 1.45, 1.7, p)
    parts.append(E((0, h - 1.9, 4.7), (0.7, 0.4, 0.3), 'gold', 'mouth', mat='glow'))
    # 纸袖小手：从框边伸出来，跟着飘
    for sx in (1, -1):
        sleeve = [E((sx * 6.0, h - 1.0, 1.0), (1.8, 0.9, 1.0), 'paper2', 'sleeve',
                    rot=(0, 0, -sx * 25)),
                  E((sx * 7.4, h - 2.0, 1.4), (0.7, 0.7, 0.7), 'glowface', 'hand', mat='glow')]
        transform(sleeve, R=euler(0, 0, sx * (10 * p.sway + 0.3 * p.flap)),
                  pivot=(sx * 4.8, h - 0.6, 1.0))
        parts += sleeve
    return parts


# ---------------------------------------------------------------- 旧伞妖


def umbrellow(p):
    """旧伞妖：一把单脚跳的旧油纸伞。伞面补过好几块，一根伞骨断了翘在外面；伞面正中一只大眼，伞沿下吐着舌头。"""
    up = p.bob * 0.8 + max(0, p.swing) * p.lift * 0.6
    top = 13.0 + up
    parts = [
        # 伞面：一个压扁的穹顶 + 一圈伞褶，颜色交替
        E((0, top, 0), (7.6, 3.0, 7.6), 'canopy', 'canopy'),
        E((0, top + 2.6, 0), (1.0, 1.2, 1.0), 'wood', 'tip'),
    ]
    for k in range(8):
        a = 2 * math.pi * k / 8
        x, z = 6.6 * math.sin(a), 6.6 * math.cos(a)
        parts.append(E((x, top - 1.4, z), (2.6, 1.0, 2.0), ('canopy', 'canopy2')[k % 2],
                       'pleat%d' % k, rot=(0, math.degrees(a), 0)))
        parts.append(E((7.8 * math.sin(a), top - 2.2, 7.8 * math.cos(a)), (0.35, 0.35, 0.35),
                       'wood', 'ribtip'))
    # 断掉的伞骨
    parts.append(E((-7.0, top - 0.4, -3.4), (0.3, 0.3, 2.6), 'wood', 'broken', rot=(-30, -60, 25)))
    # 补丁
    parts.append(E((4.0, top + 1.2, -3.6), (1.6, 0.4, 1.3), 'patch', 'patch', rot=(0, 35, -15),
                   mat='flat'))
    parts.append(E((-3.4, top + 1.6, 3.0), (1.2, 0.4, 1.0), 'patch2', 'patch', rot=(0, -20, 15),
                   mat='flat'))
    # 正中的大眼（伞面前侧）和舌头
    parts += [E((0, top + 0.2, 7.0), (1.9, 1.7 * max(0.18, p.blink), 0.6), 'eyewhite', 'eye',
                mat='flat' if p.blink < 0.5 else 'shade'),
              E((0, top + 0.1, 7.5), (0.9, 1.0 * max(0.18, p.blink), 0.3), 'eye', 'pupil',
                mat='eye' if p.blink > 0.5 else 'flat')]
    tongue = [E((0, top - 3.6, 7.0), (1.0, 1.6, 0.4), 'tongue', 'tongue', rot=(20, 0, 0))]
    transform(tongue, R=euler(0, 0, 10 * p.sway), pivot=(0, top - 2.4, 7.0))
    parts += tongue
    # 伞柄就是腿：一根竹柄，底下是木屐似的脚
    parts += [E((0, (top - 2.6) / 2 + 1.4, 0), (0.6, (top - 2.6) / 2, 0.6), 'wood', 'leg'),
              E((0, 1.0 + max(0, p.swing) * p.lift * 0.6, 0.6), (1.5, 0.7, 2.2), 'geta', 'foot'),
              E((0, 3.6, 0), (0.8, 0.5, 0.8), 'cord', 'leg')]
    return parts


# ---------------------------------------------------------------- 钟摆猫 / 钟楼猫


def _pendulum(base, length, bob_r, p, pal_rod='brass', pal_bob='brass2', gear=False):
    """钟摆尾巴：一根细杆 + 末端的摆锤，按 phase 左右摆（走路时摆得更快）。"""
    swing = 32 * math.sin(2 * math.pi * p.phase) + 10 * p.sway
    x, y, z = base
    rod = [E((x, y - length / 2, z), (0.35, length / 2, 0.35), pal_rod, 'rod'),
           E((x, y - length, z), (bob_r, bob_r, bob_r * 0.45), pal_bob, 'bob')]
    if gear:
        rod += ring((x, y - length, z), bob_r * 1.05, 8, (0.45, 0.45, 0.4), pal_bob, 'cog')
        rod.append(E((x, y - length, z + bob_r * 0.42), (bob_r * 0.45, bob_r * 0.45, 0.2), 'dial',
                     'bob', mat='flat'))
    transform(rod, R=euler(0, 0, swing), pivot=base)
    return rod


def _dial(c, r, pal='dial', hands='hand'):
    """额头 / 胸前的小钟面：表盘 + 两根指针。"""
    x, y, z = c
    return [E(c, (r, r, 0.3), pal, 'dial', mat='flat'),
            E((x, y + r * 0.35, z + 0.15), (0.18, r * 0.42, 0.15), hands, 'hands', mat='flat'),
            E((x + r * 0.28, y + 0.05, z + 0.15), (r * 0.36, 0.16, 0.15), hands, 'hands',
              mat='flat', rot=(0, 0, 15))]


def pendulyn(p):
    """钟摆猫：灰蓝色的小猫，额头一枚小钟面，尾巴是一根黄铜摆杆，末端吊着摆锤，走路时一下一下地晃。"""
    body_c, body_r = (0, 5.6, -0.6), (3.2, 3.0, 4.8)
    head_c, head_r = (0, 9.0, 4.0), (3.3, 3.0, 2.9)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 4.8, 1.6), (2.4, 2.4, 2.6), 'cream', 'belly'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 8.0, 6.4), (1.6, 1.1, 0.9), 'cream', 'muzzle'),
        E((0, 8.5, 7.1), (0.4, 0.3, 0.3), 'nose', 'nose'),
        *eyes_on(head_c, head_r, 30, 8, (0.75, 0.95, 0.45), p),
        *mirror_pair(2.1, (11.8, 3.6), (1.0, 1.6, 0.6), 'fur', 'ear', rot=(0, 0, -18)),
        *mirror_pair(2.1, (11.6, 3.85), (0.55, 1.0, 0.3), 'pink', 'ear', rot=(0, 0, -18),
                     mat='flat'),
        # 胡须
        *mirror_pair(2.2, (8.0, 6.6), (1.4, 0.1, 0.1), 'cream', 'whisker', mat='flat',
                     rot=(0, 0, 8)),
        # 铃铛项圈
        E((0, 7.2, 3.0), (2.6, 0.55, 2.2), 'collar', 'collar'),
        E((0, 6.5, 4.9), (0.7, 0.7, 0.7), 'brass', 'bell'),
        *_dial((0, 10.6, 6.6), 0.9),
        *quad_legs(1.8, 2.4, -3.4, 1.6, (1.0, 1.6, 1.0), 'fur', p, stride=1.0),
    ]
    # 尾巴先翘起来，钟摆从尾尖垂下（侧面看得见在背后来回晃）
    parts += [E((0, 8.4, -5.0), (0.8, 2.2, 0.8), 'fur', 'tail', rot=(-25, 0, 0)),
              E((0, 11.0, -6.0), (0.9, 0.9, 0.9), 'brass2', 'tail')]
    parts += _pendulum((0, 11.4, -6.6), 4.6, 1.5, p)
    transform(parts, scale=(1.15, 1.15, 1.15))
    return parts


def horolynx(p):
    """钟楼猫：钟摆猫进化成的大山猫。耳尖一撮长毛，颈上一圈齿轮似的鬃毛，胸前一面钟，摆尾末端是一枚齿轮摆锤。"""
    body_c, body_r = (0, 8.6, -1.0), (4.4, 4.2, 7.0)
    head_c, head_r = (0, 13.2, 6.2), (4.0, 3.6, 3.4)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 7.4, 2.4), (3.2, 3.2, 3.4), 'cream', 'belly'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 12.0, 9.0), (2.0, 1.4, 1.1), 'cream', 'muzzle'),
        E((0, 12.6, 9.9), (0.5, 0.35, 0.35), 'nose', 'nose'),
        *eyes_on(head_c, head_r, 30, 10, (0.85, 1.0, 0.5), p),
        *mirror_pair(2.6, (16.8, 5.6), (1.2, 2.0, 0.7), 'fur', 'ear', rot=(0, 0, -15)),
        *mirror_pair(2.9, (19.4, 5.6), (0.35, 1.2, 0.3), 'furdark', 'tuft', rot=(0, 0, -25)),
        *mirror_pair(2.6, (16.6, 5.9), (0.6, 1.2, 0.3), 'pink', 'ear', rot=(0, 0, -15), mat='flat'),
        *_dial((0, 9.8, 5.6), 1.6),
        *quad_legs(2.8, 4.2, -5.6, 2.6, (1.5, 2.6, 1.5), 'fur', p, stride=1.4),
    ]
    # 齿轮鬃毛：颈后一圈黄铜齿
    for k in range(9):
        a = math.radians(-120 + 30 * k)
        parts.append(E((3.6 * math.sin(a), 12.0 + 2.6 * math.cos(a) * 0.4,
                        3.0 - 1.2 * abs(math.cos(a))), (0.9, 0.9, 0.9), ('brass', 'brass2')[k % 2],
                       'mane'))
    # 背上两道深色条纹
    for z in (0.0, -3.0):
        parts.append(E((0, 12.6, z), (2.6, 0.35, 0.6), 'furdark', 'stripe', mat='flat'))
    parts += [E((0, 12.0, -8.0), (1.1, 3.0, 1.1), 'fur', 'tail', rot=(-25, 0, 0)),
              E((0, 15.4, -9.4), (1.1, 1.1, 1.1), 'brass2', 'tail')]
    parts += _pendulum((0, 15.8, -10.0), 6.4, 2.2, p, gear=True)
    transform(parts, scale=(1.08, 1.08, 1.08))
    return parts


# ---------------------------------------------------------------- 碎镜蛾 / 万镜蛾


def _shard_wing(sx, base, shards, p, pals, group, crack='crack'):
    """一片由碎镜面拼成的翅膀：每块是一片扁平的小椭圆，块与块之间留一道深色裂缝。"""
    wing = []
    for k, (dx, dy, dz, w, hgt, ang) in enumerate(shards):
        wing.append(E((base[0] + sx * dx, base[1] + dy, base[2] + dz), (w, hgt, 0.25),
                      pals[k % len(pals)], group, rot=(0, 0, sx * ang), mat='flat'))
        wing.append(E((base[0] + sx * (dx + w * 0.55), base[1] + dy, base[2] + dz - 0.1),
                      (0.12, hgt * 0.9, 0.3), crack, group, rot=(0, 0, sx * ang), mat='flat'))
    transform(wing, R=euler(0, sx * 15, sx * (20 + p.flap)), pivot=(sx * 1.0, base[1], base[2]))
    return wing


def mirrormoth(p):
    """碎镜蛾：毛茸茸的灰白蛾子，翅膀是一块块碎掉的镜子，裂缝之间映着天光；羽状触角。"""
    h = 9.0 + p.bob
    parts = [
        E((0, h, -1.0), (1.8, 1.8, 3.6), 'fuzz', 'body'),
        E((0, h + 0.4, 2.4), (2.0, 1.9, 1.8), 'fuzz', 'head'),
        E((0, h + 0.2, 1.2), (2.4, 1.5, 1.2), 'fuzz2', 'collar'),
        *eyes(0.95, h + 0.6, 3.9, (0.7, 0.8, 0.4), p),
        E((0, h - 0.8, -4.2), (1.2, 1.0, 1.4), 'fuzz2', 'body'),
    ]
    for sx in (1, -1):
        ant = [E((sx * 0.9, h + 3.0, 3.2), (0.18, 1.6, 0.18), 'fuzz2', 'ant',
                 rot=(20, 0, -sx * 20)),
               E((sx * 1.4, h + 4.4, 3.6), (0.7, 1.0, 0.2), 'fuzz2', 'ant', rot=(20, 0, -sx * 20),
                 mat='flat')]
        parts += ant
        parts += _shard_wing(sx, (2.0, h + 1.2, 0.0),
                             [(2.0, 1.6, 0.0, 1.7, 1.9, 15), (4.4, 2.6, -0.2, 1.6, 1.6, 35),
                              (3.0, -1.2, -0.4, 1.6, 1.3, -20), (5.6, 0.2, -0.3, 1.2, 1.4, 5)], p,
                             ('mirror', 'mirror2', 'sky'), 'wing%d' % sx)
    transform(parts, scale=(1.35, 1.35, 1.35))
    return parts


def kaleidomoth(p):
    """万镜蛾：碎镜蛾进化，翅膀上的碎镜换成三种颜色的棱镜片，层层叠叠，转身时一片片闪光。"""
    h = 12.0 + p.bob
    parts = [
        E((0, h, -1.4), (2.4, 2.4, 4.6), 'fuzz', 'body'),
        E((0, h + 0.6, 3.0), (2.6, 2.4, 2.2), 'fuzz', 'head'),
        E((0, h + 0.2, 1.4), (3.2, 2.0, 1.6), 'fuzz2', 'collar'),
        *eyes(1.2, h + 0.9, 4.9, (0.85, 1.0, 0.45), p),
        E((0, h - 1.0, -5.6), (1.6, 1.3, 1.8), 'fuzz2', 'body'),
        # 额前一颗棱镜
        E((0, h + 2.6, 4.2), (0.8, 0.8, 0.5), 'gold', 'gem', mat='glow'),
    ]
    for sx in (1, -1):
        parts += [E((sx * 1.1, h + 4.0, 3.8), (0.2, 2.0, 0.2), 'fuzz2', 'ant',
                    rot=(20, 0, -sx * 22)),
                  E((sx * 1.8, h + 5.8, 4.2), (0.9, 1.3, 0.2), 'fuzz2', 'ant',
                    rot=(20, 0, -sx * 22), mat='flat')]
        parts += _shard_wing(sx, (2.4, h + 1.6, 0.0),
                             [(2.4, 2.2, 0.0, 2.0, 2.4, 15), (5.4, 3.6, -0.2, 2.0, 2.0, 35),
                              (8.0, 2.0, -0.3, 1.5, 1.8, 50), (3.6, -1.6, -0.4, 2.0, 1.6, -20),
                              (6.6, -0.8, -0.4, 1.6, 1.4, -5), (4.6, 0.8, 0.1, 1.2, 1.2, 10)], p,
                             ('prism1', 'prism2', 'prism3', 'mirror'), 'wing%d' % sx)
    transform(parts, scale=(1.2, 1.2, 1.2))
    return parts


# ---------------------------------------------------------------- 雾面狐


def hazefox(p):
    """雾面狐：浅紫色的瘦狐狸，脸被一层团着不散的雾遮住，只透出两点微光；尾巴尖化成几团雾。"""
    body_c, body_r = (0, 6.0, -0.8), (2.8, 2.8, 5.2)
    head_c, head_r = (0, 9.4, 4.4), (2.6, 2.4, 2.6)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 5.2, 1.6), (2.0, 2.2, 2.4), 'chest', 'chest'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 8.6, 6.8), (1.0, 0.9, 1.6), 'fur', 'snout'),
        *mirror_pair(1.7, (12.4, 3.6), (0.9, 2.0, 0.6), 'fur', 'ear', rot=(0, 0, -14)),
        *mirror_pair(1.7, (12.2, 3.85), (0.5, 1.3, 0.3), 'inner', 'ear', rot=(0, 0, -14),
                     mat='flat'),
        # 雾面具：一层半透明的雾盖住整张脸，雾里两点光
        E((0, 9.2, 6.0), (2.6, 2.3, 1.5), 'mist', 'mask', alpha=200),
        *eyes(0.95, 9.6, 7.3, (0.4, 0.45, 0.2), p, pal='glint'),
        *quad_legs(1.5, 2.6, -3.6, 1.6, (0.8, 1.6, 0.8), 'paw', p, stride=1.2),
    ]
    # 蓬松的尾巴，尾尖化成三团雾
    sway = 12 * p.sway
    tail = [E((0, 8.0, -6.6), (1.6, 1.8, 2.8), 'fur', 'tail', rot=(40, 0, 0)),
            E((0, 10.4, -8.4), (1.8, 1.8, 2.0), 'chest', 'tail', rot=(40, 0, 0))]
    for k, (dx, dy, dz, s) in enumerate(((0.0, 12.0, -9.4, 1.4), (1.0, 13.0, -8.4, 1.0),
                                         (-1.0, 13.2, -9.8, 0.9))):
        tail.append(E((dx, dy, dz), (s, s * 0.8, s), 'mist', 'puff%d' % k, alpha=190))
    transform(tail, R=euler(0, 0, sway), pivot=(0, 7.0, -5.0))
    parts += tail
    transform(parts, scale=(1.12, 1.12, 1.12))
    return parts


# ---------------------------------------------------------------- 纸灯鲤


def paperkoi(p):
    """纸灯鲤：纸扎的鲤鱼灯，红白相间的纸鳞被竹骨撑开，肚子里点着一盏小灯，夜里在运河上发光。"""
    h = 7.0 + p.bob
    wag = 14 * math.sin(2 * math.pi * p.phase) + 6 * p.sway
    parts = [
        E((0, h, 0), (2.8, 2.9, 5.6), 'paper', 'body', mat='glow'),
        E((0, h - 0.3, 4.6), (2.2, 2.2, 2.0), 'paper', 'head', mat='glow'),
        E((0, h - 0.8, 6.4), (1.0, 0.7, 0.5), 'red', 'mouth'),
        *eyes(1.5, h + 0.6, 5.6, (0.6, 0.7, 0.4), p),
        # 红色纸鳞斑
        E((0, h + 2.2, 1.0), (1.8, 0.8, 2.6), 'red', 'spot', mat='flat'),
        E((1.6, h + 0.8, -2.2), (1.2, 1.0, 1.6), 'red', 'spot', rot=(0, 20, 0), mat='flat'),
        E((-1.8, h + 0.2, 1.8), (1.0, 1.0, 1.4), 'red', 'spot', rot=(0, -20, 0), mat='flat'),
        # 背鳍
        E((0, h + 3.4, -0.8), (0.3, 1.4, 2.6), 'fin', 'fin', mat='flat'),
        # 腹下垂着的一小截灯穗
        E((0, h - 3.6, 0.6), (0.3, 0.9, 0.3), 'red', 'tassel'),
    ]
    # 竹骨：沿着身体的几道环
    for z, rr in ((2.6, 2.6), (0.0, 2.95), (-2.6, 2.5)):
        parts.append(E((0, h, z), (rr + 0.05, rr + 0.05, 0.25), 'rib', 'rib', mat='flat'))
    # 胸鳍
    for sx in (1, -1):
        fin = [E((sx * 2.8, h - 1.2, 2.0), (1.6, 0.25, 1.1), 'fin', 'pfin', mat='flat',
                 rot=(0, sx * 20, sx * 20))]
        transform(fin, R=euler(0, 0, sx * 12 * math.sin(2 * math.pi * p.phase)),
                  pivot=(sx * 2.2, h - 1.0, 2.0))
        parts += fin
    # 尾巴：大尾扇，绕尾柄左右摆
    tail = [E((0, h, -6.0), (1.0, 1.4, 1.2), 'paper', 'stalk', mat='glow'),
            E((0, h + 1.4, -8.2), (0.3, 2.2, 1.8), 'fin', 'tail', rot=(-25, 0, 0), mat='flat'),
            E((0, h - 1.4, -8.2), (0.3, 2.0, 1.8), 'red', 'tail', rot=(25, 0, 0), mat='flat')]
    transform(tail, R=euler(0, wag, 0), pivot=(0, h, -5.2))
    parts += tail
    transform(parts, scale=(1.1, 1.1, 1.1))
    return parts


# ---------------------------------------------------------------- 无名者


def faceless(p):
    """无名者：一个小小的身影，披着雾色的斗篷，兜帽里是一张光滑的、什么也没有的脸；脚下总有一团雾。"""
    h = 7.0 + p.bob
    parts = [
        # 斗篷：下摆宽、上身窄
        E((0, h - 1.2, 0), (3.6, 3.4, 3.2), 'cloak', 'cloak'),
        E((0, h + 2.4, 0), (2.6, 2.6, 2.4), 'cloak', 'cloak'),
        # 兜帽和兜帽里的脸
        E((0, h + 5.6, -0.2), (2.9, 2.9, 2.8), 'cloak2', 'hood'),
        E((0, h + 5.4, 1.4), (2.0, 2.2, 1.6), 'face', 'face'),
        E((0, h + 8.0, -1.4), (0.8, 1.2, 0.8), 'cloak2', 'hood', rot=(-35, 0, 0)),
        # 胸前一枚暗淡的圆扣
        E((0, h + 1.8, 2.3), (0.6, 0.6, 0.3), 'clasp', 'clasp', mat='glow'),
    ]
    # 小手从袖口伸出来
    for sx in (1, -1):
        arm = [E((sx * 2.8, h + 1.4, 0.6), (0.9, 1.6, 0.9), 'cloak2', 'sleeve',
                 rot=(0, 0, sx * 25)),
               E((sx * 3.4, h - 0.2, 1.2), (0.55, 0.55, 0.55), 'face', 'hand')]
        transform(arm, R=euler(10 * p.sway * sx, 0, 0), pivot=(sx * 2.4, h + 2.4, 0.4))
        parts += arm
    # 脚下的雾
    for k, (x, z, s) in enumerate(((0, 0, 2.6), (2.2, 1.0, 1.6), (-2.2, -0.6, 1.7),
                                   (0.8, -2.2, 1.4))):
        parts.append(E((x, 1.4, z), (s, s * 0.55, s), 'mist', 'mist%d' % k, alpha=180))
    transform(parts, scale=(1.35, 1.35, 1.35))
    return parts


# ---------------------------------------------------------------- 物种表

CH4_SPECIES = {
    'lanternwisp': dict(build=lanternwisp, rig='misdreavus', pivot=9, length=10, kind='fly',
                        palette=dict(paper='#d9482e', cap='#2a1a1e', handle='#8a5a3a',
                                     patch='#e8c890', rib='#5a1810',
                                     glowface='#ffe27a', flame='#8a1e08', flamecore='#ff9a3a',
                                     tassel='#f0c040', eye='#2a1a20')),
    'lanternshade': dict(build=lanternshade, rig='haunter', pivot=12, length=10, kind='fly',
                         palette=dict(paper='#c8382a', paper2='#e88a5a', cap='#2a1a1e',
                                      rib='#5a1810', roof='#3a1a22',
                                      gold='#e8c050', glowface='#ffe27a', flame='#8a1e08',
                                      flamecore='#ff9a3a',
                                      tassel='#e8c050', eye='#2a1a20')),
    'umbrellow': dict(build=umbrellow, rig='hoppip', pivot=10, length=8, kind='hop',
                      palette=dict(canopy='#8a5ab0', canopy2='#6a8ac0', wood='#7a5a3a',
                                   patch='#d8c08a', patch2='#c86a5a',
                                   eyewhite='#f4efe2', eye='#2a1a30', tongue='#e86a7a',
                                   geta='#5a3a2a', cord='#c8342a')),
    'pendulyn': dict(build=pendulyn, rig='vulpix', pivot=7, length=14, kind='quad',
                     palette=dict(fur='#7e8ab0', cream='#ece2cc', nose='#d27a8a', pink='#f0b0b8',
                                  collar='#3a4a7a',
                                  brass='#d8b04a', brass2='#b88a2e', dial='#f8f4e6', hand='#2a2a36',
                                  eye='#f0c048')),
    'horolynx': dict(build=horolynx, rig='espeon', pivot=11, length=18, kind='quad',
                     palette=dict(fur='#6a76a0', furdark='#3e4670', cream='#e8dcc4', nose='#c86a7a',
                                  pink='#e8a4ae',
                                  brass='#e0b84a', brass2='#b8902e', dial='#faf6ea', hand='#22222e',
                                  eye='#ffcc48')),
    'mirrormoth': dict(build=mirrormoth, rig='butterfree', pivot=9, length=8, kind='fly',
                       palette=dict(fuzz='#d8d4dc', fuzz2='#a8a2b4', mirror='#c8dceb',
                                    mirror2='#9ab8d0', sky='#e8f2fa',
                                    crack='#3a3a4a', eye='#3a2a5a')),
    'kaleidomoth': dict(build=kaleidomoth, rig='venomoth', pivot=12, length=10, kind='fly',
                        palette=dict(fuzz='#e0d8e8', fuzz2='#a89ac0', prism1='#f0a0c8',
                                     prism2='#8ad8e8', prism3='#f2d878',
                                     mirror='#d8e6f2', crack='#3a3048', gold='#f6d870',
                                     eye='#3a2a5a')),
    'hazefox': dict(build=hazefox, rig='vulpix', pivot=7, length=14, kind='quad',
                    palette=dict(fur='#b8a8d0', chest='#ece6f4', inner='#d8a8c8', paw='#8a7aa8',
                                 mist='#f2f4f8',
                                 glint='#a8f0ff')),
    'paperkoi': dict(build=paperkoi, rig='goldeen', pivot=7, length=12, kind='fly',
                     palette=dict(paper='#fbf2e2', red='#e04a3a', fin='#f6c8b0', rib='#b08a5a',
                                  eye='#2a1a20')),
    'faceless': dict(build=faceless, rig='mew', pivot=8, length=8, kind='fly',
                     palette=dict(cloak='#8a90a0', cloak2='#6a7080', face='#f2efe8',
                                  clasp='#c8d8f0', mist='#e8ecf2')),
}


def write_species(key, anims):
    creatures.write_species(key, anims)
    (creatures.ASSETS / key / 'credits.txt').write_text(CREDITS.format(rig=CH4_SPECIES[key]['rig']))


def main(keys):
    creatures.SPECIES.update(CH4_SPECIES)
    built = {}
    for key in keys:
        if key not in CH4_SPECIES:
            raise SystemExit('unknown chapter 4 form: %s' % key)
        anims = creatures.build_species(key)
        write_species(key, anims)
        built[key] = anims
        print(key, {n: (a['fw'], a['fh'], len(a['rows'][0])) for n, a in anims.items()},
              'silhouette', creatures.silhouette(anims))
    creatures.record_silhouettes({k: creatures.silhouette(a) for k, a in built.items()})
    if set(keys) == set(CH4_SPECIES):
        SHEET.parent.mkdir(parents=True, exist_ok=True)
        creatures.contact_sheet(built).convert('RGB').save(SHEET, optimize=True)
        print('contact sheet', SHEET.relative_to(creatures.ROOT))
    return built


if __name__ == '__main__':
    main(sys.argv[1:] or list(CH4_SPECIES))
