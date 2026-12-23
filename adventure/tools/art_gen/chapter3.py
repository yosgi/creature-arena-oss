"""第三章原创伙伴（深林、砂岩遗迹、心木）的像素图生成器。

用法（仓库根目录）：
    python3 adventure/tools/art_gen/chapter3.py            # 生成全部 12 个形态 + 对照表 + 剪影
    python3 adventure/tools/art_gen/chapter3.py mossback   # 只生成一个

部件、渲染、动画姿势和输出格式全部沿用 creatures.py / render.py：这里只描述 12 个新形态，
运行时并入 creatures.SPECIES，再交给 build_species / write_species。
对照表写到 docs/art/chapter3_creatures.png；剪影尺寸并入 data/battle_sprite_silhouettes.json。
帧数和每帧时长沿用一只体型相近的现有角色（rig），画面全部程序化生成，不读取也不描摹任何现有角色图。
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import creatures  # noqa: E402
from creatures import E, mirror_pair, eyes_on, quad_legs, biped_legs  # noqa: E402
from render import euler, transform  # noqa: E402

SHEET = creatures.ROOT / 'docs/art/chapter3_creatures.png'
CREDITS = '本形态为项目原创，由 adventure/tools/art_gen/chapter3.py 程序化生成（帧数与时长参照 {rig} 的 AnimData）。\n'


def surf(c, r, az, el, out=0.0):
    """椭球表面上的点：az 为绕 y 轴偏离正前方的角度，el 为仰角（度）；out 沿径向再外推的比例。"""
    a, b = math.radians(az), math.radians(el)
    k = 1 + out
    return (c[0] + r[0] * k * math.cos(b) * math.sin(a),
            c[1] + r[1] * k * math.sin(b),
            c[2] + r[2] * k * math.cos(b) * math.cos(a))


def sleepy_lids(eye_parts, pal, drop=0.45):
    """半闭的眼皮：盖在每只眼睛上半部的扁片。"""
    out = []
    for e in eye_parts:
        x, y, z = e.c
        out.append(E((x, y + drop, z + 0.15), (e.r[0] * 1.25, e.r[1] * 0.55, e.r[2] * 1.1), pal,
                     'lid', mat='flat'))
    return out


# ---------------------------------------------------------------- 苔背龟 / 苔丘龟


def mossback(p):
    """苔背龟：圆顶龟壳上长满苔藓和小蕨，趴着不动时就是一块长苔的石头。"""
    shell_c, shell_r = (0, 5.8, -0.6), (6.2, 4.6, 7.2)
    head_c, head_r = (0, 5.0, 7.8), (3.0, 2.7, 2.8)
    # 头随走路轻轻点一下，待机时慢慢往下耷拉
    nod = 0.3 * p.sway
    head_c = (0, head_c[1] + nod, head_c[2])
    eye = eyes_on(head_c, head_r, 34, 20, (0.85, 1.0, 0.6), p)
    parts = [
        E(shell_c, shell_r, 'shell', 'shell'),
        E((0, 3.4, -0.6), (6.8, 1.3, 7.8), 'rim', 'rim'),
        E((0, 4.0, 5.4), (2.0, 1.8, 2.4), 'skin', 'head'),
        E(head_c, head_r, 'skin', 'head'),
        E((0, head_c[1] - 0.7, head_c[2] + 2.2), (1.4, 1.0, 0.8), 'skin', 'head'),
        E((0, head_c[1] - 1.0, head_c[2] + 2.6), (1.0, 0.2, 0.3), 'skindark', 'head', mat='flat'),
        *eye, *sleepy_lids(eye, 'skin'),
        E((0, 3.0, -8.4), (1.0, 0.9, 1.6), 'skin', 'tail', rot=(-15, 0, 0)),
        *quad_legs(4.4, 3.8, -4.8, 1.6, (1.7, 1.7, 1.8), 'skindark', p, stride=0.9),
    ]
    # 壳上的苔丛：在壳面上按经纬撒开，两种绿交错，各自一组好有内轮廓
    tufts = ((0, 80, 2.4), (40, 55, 2.0), (-45, 52, 2.1), (150, 50, 2.0), (-150, 55, 1.9),
             (95, 30, 1.7), (-95, 32, 1.7), (0, 40, 1.8), (180, 30, 1.7), (60, 20, 1.4),
             (-60, 18, 1.4))
    for k, (az, el, s) in enumerate(tufts):
        x, y, z = surf(shell_c, shell_r, az, el, -0.06)
        parts.append(E((x, y, z), (s, s * 0.62, s), ('moss', 'moss2')[k % 2], 'moss%d' % k))
    # 两小株蕨叶从壳顶偏后支出来
    for k, (x, z, lean) in enumerate(((1.4, -2.0, -20), (-1.8, -0.6, 25))):
        for j, spin in enumerate((-40, 40, 0)):
            parts.append(E((x + 0.9 * math.sin(math.radians(spin)), 11.4 + j * 0.3, z),
                           (0.55, 1.9, 0.35), 'fern', 'fern%d' % k,
                           rot=(0, spin, lean + spin * 0.6 + 6 * p.sway)))
    # 一颗嵌在苔里的小石子
    parts.append(E(surf(shell_c, shell_r, 120, 40, 0.0), (1.2, 0.8, 1.1), 'stone', 'stone'))
    return parts


def mossmound(p):
    """苔丘龟：龟壳长成一座小草丘，顶上一株小树苗，四条腿像石柱。"""
    shell_c, shell_r = (0, 9.0, -0.8), (8.8, 6.4, 10.2)
    head_c, head_r = (0, 7.6, 11.0), (3.6, 3.2, 3.3)
    eye = eyes_on(head_c, head_r, 34, 20, (1.0, 1.15, 0.7), p)
    parts = [
        E(shell_c, shell_r, 'soil', 'shell'),
        E((0, 10.6, -0.8), (8.3, 5.3, 9.6), 'grass', 'grass'),
        E((0, 5.0, -0.8), (9.4, 1.7, 10.8), 'rim', 'rim'),
        E((0, 6.6, 8.4), (2.8, 2.6, 2.6), 'skin', 'head'),
        E(head_c, head_r, 'skin', 'head'),
        # 额头一块石质护额
        E((0, head_c[1] + 2.0, head_c[2] + 0.4), (2.6, 1.0, 2.4), 'stone', 'brow', rot=(-15, 0, 0)),
        E((0, head_c[1] - 1.2, head_c[2] + 2.9), (1.6, 0.25, 0.3), 'skindark', 'head', mat='flat'),
        *eye, *sleepy_lids(eye, 'skin', drop=0.5),
        E((0, 4.4, -11.6), (1.4, 1.2, 2.0), 'skin', 'tail', rot=(-15, 0, 0)),
        *quad_legs(6.4, 5.4, -6.6, 2.8, (2.6, 3.0, 2.6), 'skindark', p, stride=1.1),
    ]
    # 柱子腿脚底一圈趾甲
    for leg in [q for q in parts if q.group == 'leg']:
        parts.append(E((leg.c[0], leg.c[1] - 2.2, leg.c[2] + 1.6), (1.8, 0.7, 0.9), 'nail', 'nail'))
    # 嵌在土坡侧面的几块石头
    for k, (az, el, r) in enumerate(((70, 8, (2.0, 1.5, 1.8)), (-75, 15, (1.7, 1.3, 1.6)),
                                     (160, 15, (2.2, 1.6, 1.9)), (-150, 5, (1.6, 1.3, 1.5)),
                                     (20, 5, (1.5, 1.1, 1.3)))):
        parts.append(E(surf(shell_c, shell_r, az, el, -0.04), r, ('stone', 'stone2')[k % 2],
                       'stone%d' % k))
    # 草丘上的草丛
    for k, (az, el) in enumerate(((30, 50), (-40, 45), (110, 40), (-120, 38), (180, 45), (0, 30),
                                  (75, 25), (-80, 28))):
        x, y, z = surf((0, 10.6, -0.8), (8.3, 5.3, 9.6), az, el, -0.04)
        parts.append(E((x, y, z), (1.9, 1.1, 1.9), ('grass2', 'moss')[k % 2], 'tuft%d' % k))
    # 小树苗：细干 + 三团叶冠，跟着摇
    sway = 5 * p.sway
    tree = [E((0.8, 18.4, -2.0), (0.75, 3.4, 0.75), 'bark', 'trunk'),
            E((1.9, 19.4, -2.0), (1.1, 0.35, 0.35), 'bark', 'trunk', rot=(0, 0, 35)),
            E((0.8, 23.0, -2.0), (2.8, 2.1, 2.6), 'leaf', 'crown'),
            E((3.0, 21.6, -1.4), (1.9, 1.6, 1.9), 'leaf2', 'crown2'),
            E((-1.2, 21.8, -2.8), (1.9, 1.6, 1.9), 'leaf2', 'crown3')]
    transform(tree, R=euler(0, 0, -sway), pivot=(0.8, 15.6, -2.0))
    parts += tree
    # 一丛蕨
    for j, spin in enumerate((-55, -15, 25, 65)):
        parts.append(E((-3.6 + 0.8 * math.sin(math.radians(spin)), 16.0, 2.0), (0.6, 2.0, 0.4),
                       'fern', 'fern', rot=(10, spin, spin * 0.5 + 4 * p.sway)))
    return parts


# ---------------------------------------------------------------- 沙铲鼹 / 掘砂鼹


def _mole(p, big=False):
    body_c, body_r = (0, 4.8, -0.8), (4.6, 4.2, 5.6)
    head_c, head_r = (0, 5.2, 4.0), (3.5, 3.2, 3.2)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 4.0, 1.2), (3.4, 3.0, 3.6), 'belly', 'body'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 4.4, 6.6), (1.7, 1.4, 1.8), 'fur', 'head'),
        *eyes_on(head_c, head_r, 34, 24, (0.55, 0.75, 0.4), p),
        E((0, 1.8, -6.4), (0.6, 0.6, 1.4), 'pink', 'tail', rot=(20, 0, 0)),
    ]
    # 星形鼻：一圈粉色小瓣围着鼻心
    nz = 8.3
    parts.append(E((0, 4.6, nz), (0.9, 0.8, 0.6), 'pink', 'nose'))
    for k in range(6):
        a = 2 * math.pi * k / 6 + math.pi / 6
        parts.append(E((1.05 * math.cos(a), 4.6 + 1.0 * math.sin(a), nz - 0.25), (0.55, 0.55, 0.45),
                       'pink2', 'nose'))
    # 铲子前爪：扁平的宽掌 + 三根爪尖，左右交替往前刨
    for sx, phase in ((1, 1), (-1, -1)):
        sw = p.swing * phase
        y = 2.0 + max(0, sw) * p.lift * 0.8
        z = 5.6 + sw * 1.4
        paw = [E((sx * 4.4, y + 1.6, z - 1.4), (1.4, 1.8, 1.4), 'fur', 'arm'),
               E((sx * 4.8, y + 0.6, z), (2.9, 0.8, 2.8), 'paw', 'paw', rot=(-40, 0, -sx * 30))]
        for dx in (-1.6, 0, 1.6):
            paw.append(E((sx * 4.8 + dx * 0.9, y - 0.5 - abs(dx) * 0.25, z + 2.4), (0.6, 0.5, 1.0),
                         'claw', 'claw', rot=(-30, 0, 0)))
        if big:
            # 掘砂鼹：掌缘包一圈石刃
            paw.append(E((sx * 4.8, y - 0.2, z + 1.4), (3.1, 0.6, 1.8), 'stone', 'edge',
                         rot=(-40, 0, -sx * 30)))
        parts += paw
        parts.append(E((sx * 2.8, 1.3 + max(0, -sw) * p.lift, -4.4 - sw), (1.2, 1.2, 1.5), 'paw',
                       'leg'))
    if big:
        # 背上一块砂岩甲 + 头顶砂岩盔，带深色的层理条纹
        for k, (az, el, r, rot) in enumerate(((180, 60, (4.0, 1.6, 3.4), (20, 0, 0)),
                                              (0, 70, (3.6, 1.5, 3.0), (-5, 0, 0)),
                                              (90, 35, (1.6, 2.4, 3.6), (0, 0, -40)),
                                              (-90, 35, (1.6, 2.4, 3.6), (0, 0, 40)))):
            parts.append(E(surf(body_c, body_r, az, el, 0.02), r, 'sandstone', 'plate%d' % k,
                           rot=rot))
        parts.append(E((0, 7.8, 3.6), (3.2, 1.4, 2.8), 'sandstone', 'helm', rot=(-10, 0, 0)))
        parts.append(E((0, 8.4, 4.4), (0.6, 0.8, 1.4), 'stone', 'helm', rot=(-20, 0, 0)))
        for y, z, w in ((8.6, -1.2, 3.3), (7.6, -3.4, 3.4)):
            parts.append(E((0, y, z), (w, 0.3, 0.5), 'stonedark', 'band', mat='flat',
                           rot=(-15 if z > -2 else 25, 0, 0)))
        transform(parts, scale=(1.32, 1.32, 1.32))
    else:
        transform(parts, scale=(1.12, 1.12, 1.12))
    return parts


def dunemole(p):
    """沙铲鼹：前爪是两把扁铲子，平时只露出鼻子和爪子。"""
    return _mole(p)


def dunedelver(p):
    """掘砂鼹：沙铲鼹进化，铲爪包上石刃，背上长出砂岩甲。"""
    return _mole(p, big=True)


# ---------------------------------------------------------------- 陶俑兵 / 陶俑将


def _cracks(parts, spots, pal, mat='flat'):
    for k, (x, y, z, ln, ang) in enumerate(spots):
        parts.append(E((x, y, z), (0.28, ln, 0.25), pal, 'crack', rot=(0, 0, ang), mat=mat))


def terracot(p):
    """陶俑兵：半埋在土里的陶俑，被碰到才醒；铜盔、单边铜肩甲、缝隙似的眼睛透着微光。"""
    arm_sw = 0.8 * p.swing
    parts = [
        E((0, 9.4, 0), (4.2, 4.4, 3.0), 'clay', 'torso'),
        E((0, 11.6, 0.2), (4.6, 2.0, 3.2), 'clay', 'torso'),
        # 陶甲片：胸前两排鳞甲
        E((0, 9.6, 2.4), (3.4, 3.0, 0.9), 'armor', 'armor'),
        E((0, 6.4, 0), (4.4, 1.9, 3.2), 'clay2', 'skirt'),
        E((0, 7.6, 0), (4.5, 0.5, 3.3), 'bronze', 'belt'),
        E((0, 14.0, 0.4), (1.6, 1.0, 1.4), 'clay', 'neck'),
        E((0, 16.4, 0.6), (3.6, 3.2, 3.2), 'clay', 'head'),
        # 铜盔：盔顶 + 盔沿 + 顶上的小钮；整体偏后，盔沿不挡脸
        E((0, 18.6, -0.3), (3.5, 1.8, 3.1), 'bronze', 'helm'),
        E((0, 17.9, -0.2), (3.8, 0.5, 3.2), 'bronze2', 'helm'),
        E((0, 20.6, -0.4), (0.7, 0.7, 0.7), 'bronze2', 'helm'),
        # 单边铜肩甲
        E((4.2, 12.6, 0.0), (2.2, 1.3, 2.4), 'bronze', 'pauldron', rot=(0, 0, -25)),
        *biped_legs(2.0, 2.8, 0.0, (1.7, 2.8, 1.8), 'clay2', p, stride=0.7),
    ]
    # 缝隙眼：两道发光的横缝
    blink = max(0.3, p.blink)
    parts += mirror_pair(1.35, (16.6, 3.4), (1.25, 0.75, 0.35), 'socket', 'socket', mat='flat')
    parts += mirror_pair(1.35, (16.6, 3.6), (1.0, 0.55 * blink, 0.35), 'slot', 'slot', mat='glow')
    parts.append(E((0, 15.0, 3.5), (0.8, 0.25, 0.3), 'clay2', 'mouth', mat='flat'))
    for sx, phase in ((1, -1), (-1, 1)):
        sw = arm_sw * phase
        arm = [E((sx * 5.0, 10.0, 0.4), (1.3, 3.0, 1.4), 'clay', 'arm'),
               E((sx * 5.1, 7.2, 0.9), (1.1, 1.0, 1.1), 'clay2', 'arm')]
        transform(arm, R=euler(-20 * sw, 0, 0), pivot=(sx * 5.0, 12.4, 0.4))
        parts += arm
    _cracks(parts, ((-1.6, 10.6, 3.2, 1.3, 25), (2.0, 8.6, 3.2, 1.0, -30),
                    (-2.0, 17.2, 3.0, 0.8, 10)), 'crack')
    transform(parts, scale=(1.12, 1.12, 1.12))
    return parts


def terrarch(p):
    """陶俑将：高大的陶俑将军，铜冠带缨、铜胸甲，手持短铜戟，裂缝透着微光。"""
    arm_sw = 0.6 * p.swing
    parts = [
        E((0, 11.2, 0), (4.8, 5.0, 3.4), 'clay', 'torso'),
        E((0, 13.6, 0.2), (5.4, 2.2, 3.6), 'clay', 'torso'),
        # 铜胸甲 + 护心圆镜
        E((0, 11.8, 1.4), (4.3, 3.8, 2.6), 'bronze', 'breast'),
        E((0, 12.0, 3.9), (1.3, 1.3, 0.4), 'bronze2', 'mirror'),
        E((0, 7.6, 0), (5.0, 2.4, 3.6), 'clay2', 'skirt'),
        E((0, 6.0, 0), (5.2, 1.0, 3.8), 'armor', 'skirt2'),
        E((0, 9.2, 0), (5.1, 0.6, 3.7), 'bronze2', 'belt'),
        E((0, 16.6, 0.2), (1.8, 1.0, 1.6), 'clay', 'neck'),
        E((0, 18.9, 0.8), (3.6, 3.2, 3.2), 'clay', 'head'),
        # 铜冠：盔体 + 护颊 + 冠脊 + 红缨；盔体偏后，不挡脸
        E((0, 21.2, -0.4), (3.6, 1.9, 3.2), 'bronze', 'helm'),
        E((0, 20.5, -0.3), (3.9, 0.5, 3.3), 'bronze2', 'helm'),
        *mirror_pair(3.4, (18.4, -0.2), (0.6, 1.6, 1.6), 'bronze2', 'cheek'),
        E((0, 23.2, -0.2), (0.9, 1.5, 2.8), 'bronze2', 'crest'),
        E((0, 24.6, -1.6), (0.9, 1.4, 1.6), 'tassel', 'tassel', rot=(35, 0, 0)),
        E((0, 23.8, -3.4), (0.7, 1.2, 1.2), 'tassel', 'tassel', rot=(60, 0, 0)),
        # 双肩铜甲
        *mirror_pair(5.0, (14.8, 0.0), (2.4, 1.4, 2.6), 'bronze', 'pauldron', rot=(0, 0, -25)),
        *biped_legs(2.3, 3.0, 0.0, (1.9, 3.0, 2.0), 'clay2', p, stride=0.7,
                    foot=(0.8, 0.6, (1.9, 0.8, 2.3))),
    ]
    blink = max(0.3, p.blink)
    parts += mirror_pair(1.35, (19.1, 3.6), (1.25, 0.75, 0.35), 'socket', 'socket', mat='flat')
    parts += mirror_pair(1.35, (19.1, 3.8), (1.0, 0.55 * blink, 0.35), 'slot', 'slot', mat='glow')
    # 左臂自然摆
    left = [E((-5.8, 11.8, 0.4), (1.5, 3.4, 1.6), 'clay', 'arm'),
            E((-5.9, 8.6, 0.8), (1.3, 1.2, 1.3), 'clay2', 'arm')]
    transform(left, R=euler(-18 * arm_sw, 0, 0), pivot=(-5.8, 14.4, 0.4))
    # 右手握短铜戟：戟杆竖着，顶上戈刃 + 矛尖
    right = [E((5.8, 11.8, 1.0), (1.5, 3.4, 1.6), 'clay', 'arm'),
             E((5.9, 8.8, 2.2), (1.3, 1.2, 1.3), 'clay2', 'arm'),
             E((6.0, 14.0, 2.8), (0.5, 9.6, 0.5), 'shaft', 'shaft'),
             E((6.0, 24.6, 2.8), (0.55, 1.7, 0.55), 'bronze2', 'blade'),
             E((6.0, 22.0, 4.4), (0.45, 0.9, 1.8), 'bronze2', 'blade', rot=(-15, 0, 0)),
             E((6.0, 22.6, 2.8), (0.9, 0.45, 0.9), 'tassel', 'blade')]
    transform(right, R=euler(10 * arm_sw, 0, 0), pivot=(5.8, 14.4, 0.6))
    parts += left + right
    _cracks(parts, ((-2.0, 7.4, 3.4, 1.4, 25), (2.4, 6.8, 3.4, 1.1, -30),
                    (-2.2, 19.6, 3.2, 0.8, 10), (1.8, 17.8, 2.4, 0.7, -20)), 'glowcrack',
            mat='glow')
    transform(parts, scale=(1.06, 1.06, 1.06))
    return parts


# ---------------------------------------------------------------- 碑文蛇 / 碑王蛇


def _glyph_marks(parts, c, r, k, pal_carve, pal_glow):
    """在一节身体顶上刻一道横向刻痕；每隔三节换成发光的青色符纹。"""
    glow = k % 3 == 1
    parts.append(E((c[0], c[1] + r[1] * 0.86, c[2]),
                   (r[0] * 0.62, 0.32, 0.38 if not glow else 0.55), pal_glow if glow else pal_carve,
                   'glyph', mat='glow' if glow else 'flat'))
    if not glow:
        parts.append(E((c[0], c[1] + r[1] * 0.80, c[2] - r[2] * 0.45), (0.3, 0.3, 0.3), pal_carve,
                       'glyph', mat='flat'))


def glyphsnake(p):
    """碑文蛇：砂岩色细蛇，背鳞排成一行行刻纹，有几道泛着青光；扁冠头，额上第三只眼。"""
    moving = 1.0 if (p.swing or p.lift) else 0.35
    parts = []
    n = 10
    for k in range(n):
        t = k / (n - 1)
        z = 3.2 - t * 13.0
        x = 1.6 * math.sin(2 * math.pi * (t * 1.1 - p.phase)) * moving * (0.4 + t)
        rr = 1.9 - 1.1 * t
        c, r = (x, rr * 0.95, z), (rr, rr * 0.9, 1.7)
        parts.append(E(c, r, 'scale' if k % 2 else 'scale2', 'seg%d' % k))
        parts.append(E((x, rr * 0.45, z + 0.2), (rr * 0.8, rr * 0.5, 1.5), 'belly', 'seg%d' % k))
        _glyph_marks(parts, c, r, k, 'carve', 'teal')
    # 抬起的颈和头：随走动微微左右摆
    sway = 0.8 * math.sin(2 * math.pi * p.phase) * moving
    neck = [E((sway * 0.4, 3.6, 4.4), (1.6, 2.2, 1.6), 'scale', 'neck', rot=(25, 0, 0)),
            E((sway * 0.7, 6.4, 5.4), (1.4, 2.0, 1.4), 'scale2', 'neck', rot=(10, 0, 0)),
            E((sway * 0.7, 6.0, 6.3), (1.0, 1.9, 0.6), 'belly', 'neck', rot=(10, 0, 0))]
    head_c, head_r = (sway, 9.2, 6.4), (1.9, 1.4, 2.5)
    head = [
        # 扁冠：头后一片向两侧张开的薄片，正面刻着符纹
        E((sway, 8.8, 5.0), (4.2, 3.2, 0.8), 'scale2', 'hood', rot=(-12, 0, 0)),
        E((sway, 8.7, 5.6), (3.1, 2.4, 0.3), 'hoodin', 'hood', rot=(-12, 0, 0), mat='flat'),
        *mirror_pair(2.0, (8.8, 5.9), (0.4, 1.4, 0.2), 'carve', 'hood', mat='flat',
                     rot=(-12, 0, 0)),
        *mirror_pair(3.2, (9.0, 5.5), (0.35, 0.8, 0.2), 'teal', 'hood', mat='glow',
                     rot=(-12, 0, 0)),
        E(head_c, head_r, 'scale', 'head'),
        E((sway, 8.7, 8.4), (1.3, 0.8, 1.2), 'scale', 'head'),
        *eyes_on(head_c, head_r, 42, 12, (0.55, 0.65, 0.45), p, pal='eye'),
        # 第三只眼：额上发光的菱形符
        E((sway, 10.5, 7.4), (0.55, 0.7, 0.3), 'teal', 'third', mat='glow', rot=(-30, 0, 45)),
    ]
    parts += neck + head
    transform(parts, scale=(1.15, 1.15, 1.15))
    return parts


def stelewyrm(p):
    """碑王蛇：沉睡的碑王，盘起的蛇身上竖起一截碑石般的上身，刻满发光符纹，头顶石冠。"""
    moving = 1.0 if (p.swing or p.lift) else 0.4
    parts = []
    # 底下两圈盘绕：外圈大、内圈叠在上面
    n = 14
    for k in range(n):
        a = 2 * math.pi * k / n + 0.25 * math.sin(2 * math.pi * p.phase) * moving
        rr = 2.6 - 0.04 * k
        c, r = (6.4 * math.sin(a), 2.5, 6.4 * math.cos(a) - 1.0), (rr, 2.4, 2.6)
        parts.append(E(c, r, 'scale' if k % 2 else 'scale2', 'coil%d' % k,
                       rot=(0, math.degrees(a) + 90, 0)))
        _glyph_marks(parts, c, (rr, 2.4, 2.6), k, 'carve', 'teal')
    for k in range(9):
        a = 2 * math.pi * k / 9 + 0.6
        c, r = (3.6 * math.sin(a), 6.0, 3.6 * math.cos(a) - 1.4), (2.2, 2.0, 2.4)
        parts.append(E(c, r, 'scale2' if k % 2 else 'scale', 'coilb%d' % k,
                       rot=(0, math.degrees(a) + 90, 0)))
    # 尾尖从外圈伸出来
    parts.append(E((-6.0, 1.4, -7.6), (1.2, 1.1, 2.4), 'scale', 'tailtip', rot=(0, -40, 0)))
    # 碑身：一节节方正的石段往上收，正面刻符带
    sway = 1.0 * math.sin(2 * math.pi * p.phase) * moving
    pillar = []
    for k, (y, w, d) in enumerate(((9.4, 3.0, 2.8), (12.6, 2.8, 2.6), (15.8, 2.6, 2.4),
                                   (19.0, 2.5, 2.3))):
        pillar.append(E((0, y, 0.0), (w, 2.0, d), 'stele' if k % 2 else 'stele2', 'pillar%d' % k))
        pillar.append(E((0, y, d - 0.5), (w * 0.75, 1.4, 0.6), 'belly', 'pillar%d' % k))
        # 符带：每段正面一道刻纹，隔段发光
        glow = k % 2 == 0
        pillar.append(E((0, y + 0.4, d + 0.05), (w * 0.55, 0.35, 0.3), 'teal' if glow else 'carve',
                        'band%d' % k, mat='glow' if glow else 'flat'))
        pillar.append(E((0, y - 0.6, d + 0.05), (0.32, 0.5, 0.3), 'carve', 'band%d' % k,
                        mat='flat'))
    head_c, head_r = (0, 23.0, 1.0), (2.6, 1.9, 3.0)
    pillar += [
        # 扁冠背板（碑额）
        E((0, 22.6, -0.6), (4.6, 3.4, 0.9), 'stele2', 'hood', rot=(-10, 0, 0)),
        E((0, 22.5, 0.1), (3.4, 2.5, 0.3), 'hoodin', 'hood', rot=(-10, 0, 0), mat='flat'),
        *mirror_pair(2.0, (22.4, 0.4), (0.4, 1.4, 0.2), 'teal', 'hoodglyph', mat='glow',
                     rot=(-10, 0, 0)),
        E(head_c, head_r, 'scale', 'head'),
        E((0, 22.4, 3.6), (1.7, 1.0, 1.4), 'scale', 'head'),
        *eyes_on(head_c, head_r, 40, 14, (0.6, 0.7, 0.5), p, pal='eye'),
        E((0, 24.6, 2.8), (0.6, 0.7, 0.3), 'teal', 'third', mat='glow', rot=(-30, 0, 45)),
    ]
    # 石冠：五根向上的冠齿
    for k, (x, h, lean) in enumerate(((0, 2.0, 0), (1.6, 1.6, -18), (-1.6, 1.6, 18),
                                      (3.0, 1.2, -35), (-3.0, 1.2, 35))):
        pillar.append(E((x, 25.4 + h * 0.6, -0.6), (0.6, h, 0.6), 'crown', 'crown%d' % k,
                        rot=(-10, 0, lean)))
    transform(pillar, R=euler(4 * sway, 0, -3 * sway), pivot=(0, 7.0, 0))
    parts += pillar
    transform(parts, scale=(1.18, 1.18, 1.18))
    return parts


# ---------------------------------------------------------------- 古木偶 / 林守偶


def _limb(a, b, r, pal, group, joint_pal=None):
    """两点之间的一截肢体：把长轴为 y 的椭球转到 a→b 方向；可选在 b 端加关节球。"""
    d = [b[i] - a[i] for i in range(3)]
    ln = math.sqrt(sum(v * v for v in d)) or 1e-6
    n = [v / ln for v in d]
    # euler 先绕 z 再绕 x：y 轴变为 (-sin z, cos z·cos x, cos z·sin x)
    rz = math.degrees(math.asin(max(-1.0, min(1.0, -n[0]))))
    rx = math.degrees(math.atan2(n[2], n[1]))
    mid = tuple((a[i] + b[i]) / 2 for i in range(3))
    out = [E(mid, (r, ln / 2 + r * 0.4, r), pal, group, rot=(rx, 0, rz))]
    if joint_pal:
        out.append(E(b, (r * 1.15, r * 1.15, r * 1.15), joint_pal, group))
    return out


def barkling(p):
    """古木偶：树皮做的小木偶，关节一节一节，空心的树结眼透着幽光，头顶一撮叶子，上方飘着一截藤蔓提线。"""
    sw = p.swing
    tilt = 8 * p.sway  # 好奇地歪头
    parts = [
        E((0, 8.4, 0), (2.5, 2.9, 2.1), 'bark', 'torso'),
        E((0, 6.0, 0), (2.2, 1.2, 1.9), 'bark2', 'hip'),
        E((0, 8.8, 1.9), (0.9, 1.3, 0.3), 'ring', 'torso', mat='flat'),
    ]
    head_c, head_r = (0, 13.8, 0.6), (3.4, 3.1, 3.0)
    head = [
        E((0, 11.0, 0.2), (0.9, 0.8, 0.9), 'joint', 'neck'),
        E(head_c, head_r, 'bark', 'head'),
        # 树结眼：深色空洞 + 洞里的幽光；眼位偏上，俯视时落在脸中间
        *mirror_pair(1.35, (14.8, 3.0), (1.05, 1.3, 0.45), 'hollow', 'eyehole', mat='flat'),
        *mirror_pair(1.35, (14.7, 3.2), (0.6, 0.75 * max(0.25, p.blink), 0.35), 'ghost', 'eyeglow',
                     mat='glow'),
        E((0.5, 12.8, 3.2), (0.55, 0.35, 0.3), 'hollow', 'mouth', mat='flat'),
        E((-2.8, 15.2, 1.8), (0.5, 0.45, 0.3), 'bark2', 'knot', mat='flat'),
    ]
    # 头顶的叶子
    for k, (x, rz, pal) in enumerate(((0.0, 0, 'leaf'), (1.2, -35, 'leaf2'), (-1.2, 35, 'leaf2'))):
        head.append(E((x, 17.6, 0.0), (0.8, 1.8, 0.45), pal, 'leaf%d' % k, rot=(-10, 0, rz)))
    transform(head, R=euler(0, 0, tilt), pivot=(0, 11.0, 0.2))
    parts += head
    # 手臂：上臂 + 关节 + 前臂，走路时前后摆
    for sx, phase in ((1, -1), (-1, 1)):
        s = sw * phase
        sh = (sx * 2.9, 10.0, 0.0)
        el = (sx * 3.7, 7.9, 0.6 * s)
        hd = (sx * 3.9, 5.8, 0.6 + 1.2 * s)
        parts += _limb(sh, el, 0.6, 'bark', 'arm', 'joint')
        parts += _limb(el, hd, 0.55, 'bark2', 'arm', 'joint')
        parts.append(E(sh, (0.8, 0.8, 0.8), 'joint', 'arm'))
    # 腿
    for sx, phase in ((1, 1), (-1, -1)):
        s = sw * phase
        up = max(0, s) * p.lift
        hip = (sx * 1.2, 5.4, 0)
        kn = (sx * 1.3, 3.2 + up, 0.5 * s)
        ft = (sx * 1.3, 0.8 + up, 0.9 * s)
        parts += _limb(hip, kn, 0.65, 'bark', 'leg', 'joint')
        parts += _limb(kn, ft, 0.6, 'bark2', 'leg')
        parts.append(E((ft[0], 0.6 + up, ft[2] + 0.5), (0.8, 0.6, 1.1), 'bark2', 'leg'))
    # 飘在头顶的藤蔓提线：一根横杆 + 两片小叶 + 垂下的线
    fy = 22.4 + 0.6 * math.sin(2 * math.pi * p.phase)
    parts += [
        E((0, fy, 0.0), (5.6, 0.5, 0.5), 'vine', 'bar', rot=(0, 10, 4 * p.sway)),
        E((5.0, fy + 0.6, 0.2), (1.0, 0.4, 0.7), 'leaf', 'bar', rot=(0, 0, -30)),
        E((-4.8, fy - 0.5, -0.2), (0.9, 0.4, 0.7), 'leaf2', 'bar', rot=(0, 0, 25)),
        E((0, (fy + 18.4) / 2, 0.0), (0.35, (fy - 18.4) / 2, 0.35), 'string', 'string', alpha=210),
        E((3.9, (fy + 6.4) / 2, 0.2), (0.3, (fy - 6.4) / 2, 0.3), 'string', 'string2', alpha=140),
        E((-3.9, (fy + 6.4) / 2, -0.2), (0.3, (fy - 6.4) / 2, 0.3), 'string', 'string2', alpha=140),
    ]
    transform(parts, scale=(1.02, 1.02, 1.02))
    return parts


def groveward(p):
    """林守偶：高大的林间守护木偶，披着苔藓斗篷，穿树皮甲，头顶鹿角般的枝杈，树结眼像点着的灯笼。"""
    sw = p.swing
    parts = [
        E((0, 14.0, 0), (3.6, 4.2, 2.8), 'bark', 'torso'),
        E((0, 14.4, 1.6), (3.0, 3.4, 1.6), 'armor', 'plate'),
        E((0, 15.6, 3.1), (2.0, 0.4, 0.3), 'bark2', 'plate', mat='flat'),
        E((0, 13.4, 3.1), (1.8, 0.4, 0.3), 'bark2', 'plate', mat='flat'),
        E((0, 10.0, 0), (3.0, 1.6, 2.4), 'bark2', 'hip'),
        # 苔藓斗篷：搭在双肩，从背后垂到膝
        E((0, 17.4, -0.4), (5.0, 1.8, 3.6), 'moss', 'mantle'),
        E((0, 12.0, -2.4), (4.4, 6.0, 1.6), 'moss2', 'cloak', rot=(8, 0, 0)),
        E((0, 7.4, -3.0), (3.8, 1.8, 1.2), 'moss', 'cloak', rot=(8, 0, 0)),
    ]
    head_c = (0, 21.6, 0.6)
    head = [
        E((0, 19.2, 0.3), (1.2, 1.0, 1.2), 'joint', 'neck'),
        E(head_c, (2.9, 2.9, 2.6), 'bark', 'head'),
        E((0, 22.2, 2.6), (2.4, 0.8, 0.8), 'bark2', 'brow'),
        *mirror_pair(1.3, (21.4, 2.8), (0.95, 1.1, 0.4), 'hollow', 'eyehole', mat='flat'),
        *mirror_pair(1.3, (21.3, 2.95), (0.6, 0.75 * max(0.25, p.blink), 0.3), 'lantern', 'eyeglow',
                     mat='glow'),
        E((0, 19.8, 2.6), (0.8, 0.3, 0.3), 'hollow', 'mouth', mat='flat'),
    ]
    # 鹿角枝：每侧一根主枝两根分杈，杈尖挂一点苔
    for x, y, z, r, rot, pal in ((1.8, 25.0, 0.0, (0.5, 2.0, 0.5), (0, 0, -25), 'antler'),
                                 (3.4, 27.6, -0.2, (0.45, 1.8, 0.45), (-10, 0, -15), 'antler'),
                                 (4.4, 25.8, 0.0, (0.4, 1.2, 0.4), (0, 0, -70), 'antler'),
                                 (2.0, 28.0, 0.4, (0.4, 1.3, 0.4), (10, 0, 15), 'antler'),
                                 (5.4, 26.4, 0.0, (0.9, 0.7, 0.7), (0, 0, 0), 'moss')):
        head += mirror_pair(x, (y, z), r, pal, 'antler', rot=rot)
    transform(head, R=euler(0, 0, 3 * p.sway), pivot=(0, 19, 0))
    parts += head
    for sx, phase in ((1, -1), (-1, 1)):
        s = sw * phase
        sh = (sx * 4.2, 17.0, 0.0)
        el = (sx * 4.9, 13.2, 0.8 * s)
        hd = (sx * 5.0, 9.6, 1.0 + 1.6 * s)
        parts += _limb(sh, el, 0.9, 'bark', 'arm', 'joint')
        parts += _limb(el, hd, 0.8, 'bark2', 'arm')
        parts.append(E((hd[0], hd[1] - 0.6, hd[2]), (1.0, 1.0, 1.0), 'bark2', 'hand'))
        # 肩甲：一块翘起的树皮
        parts.append(E((sx * 4.4, 18.2, 0.0), (1.8, 0.9, 2.0), 'armor', 'pauldron',
                       rot=(0, 0, -sx * 20)))
    for sx, phase in ((1, 1), (-1, -1)):
        s = sw * phase
        up = max(0, s) * p.lift
        hip = (sx * 1.8, 9.2, 0)
        kn = (sx * 2.0, 5.4 + up, 0.8 * s)
        ft = (sx * 2.0, 1.2 + up, 1.2 * s)
        parts += _limb(hip, kn, 1.0, 'bark', 'leg', 'joint')
        parts += _limb(kn, ft, 0.9, 'bark2', 'leg')
        # 根须似的脚
        parts.append(E((ft[0], 0.8 + up, ft[2] + 0.8), (1.2, 0.8, 1.6), 'bark2', 'foot'))
    transform(parts, scale=(1.2, 1.2, 1.2))
    return parts


# ---------------------------------------------------------------- 心木幼株 / 千年心木


def _heart_core(c, r, front, pal_core, pal_grain, glow=False, group='core'):
    """木纹心核：圆核 + 正面两圈深色年轮 + 中心一点。"""
    mat = 'glow' if glow else 'shade'
    z = c[2] + r * 0.92 * front
    return [E(c, (r, r, r), pal_core, group, mat=mat),
            E((c[0], c[1], z), (r * 0.72, r * 0.72, 0.25), pal_grain, group + 'g', mat='flat'),
            E((c[0], c[1], z + 0.12), (r * 0.52, r * 0.52, 0.25), pal_core, group + 'g', mat=mat),
            E((c[0], c[1], z + 0.24), (r * 0.26, r * 0.26, 0.25), pal_grain, group + 'g',
              mat='flat')]


def heartsprout(p):
    """心木幼株：会走的小树苗，两条根做腿，树干带金属色的环纹，叶子中间托着一颗木纹心核。"""
    sw = p.swing
    body_c, body_r = (0, 7.2, 0), (3.0, 3.6, 2.7)
    eye = eyes_on(body_c, body_r, 30, 24, (0.9, 1.45, 0.5), p, sink=0.2)
    parts = [
        E(body_c, body_r, 'bark', 'trunk'),
        E((0, 11.0, 0), (1.4, 1.4, 1.3), 'bark', 'trunk'),
        *eye,
        *mirror_pair(2.1, (7.0, 2.2), (0.6, 0.4, 0.3), 'blush', 'trunk', mat='flat'),
        E((0, 7.4, 2.7), (0.45, 0.25, 0.2), 'barkdark', 'trunk', mat='flat'),
    ]
    # 金属环纹：铜色箍和钢色箍交替
    for k, (y, rr) in enumerate(((4.2, 2.5), (10.0, 1.9))):
        parts.append(E((0, y, 0), (rr + 0.25, 0.4, rr + 0.05), ('ring', 'ring2')[k % 2],
                       'ring%d' % k))
    # 小细枝手
    for sx, phase in ((1, -1), (-1, 1)):
        s = sw * phase
        arm = [E((sx * 3.2, 7.6, 0.2), (1.2, 0.35, 0.35), 'bark', 'arm', rot=(0, 0, sx * 25)),
               E((sx * 4.2, 8.4, 0.2), (0.6, 0.3, 0.45), 'leaf2', 'arm', rot=(0, 0, sx * 40))]
        transform(arm, R=euler(-20 * s, 0, 0), pivot=(sx * 2.4, 7.4, 0.2))
        parts += arm
    # 根腿：两条短根，脚尖分出两根须
    for sx, phase in ((1, 1), (-1, -1)):
        s = sw * phase
        up = max(0, s) * p.lift
        parts.append(E((sx * 1.4, 2.4 + up, 0.6 * s), (0.75, 1.6, 0.75), 'root', 'leg'))
        parts.append(E((sx * 1.6, 0.8 + up, 0.6 * s + 0.6), (0.9, 0.5, 1.2), 'root', 'leg',
                       rot=(0, sx * 20, 0)))
        parts.append(E((sx * 2.3, 0.6 + up, 0.6 * s - 0.4), (0.7, 0.4, 0.5), 'root', 'leg',
                       rot=(0, sx * 60, 0)))
    # 顶上三片叶子托着心核
    lean = 6 * p.sway
    top = []
    for k, (az, pal) in enumerate(((0, 'leaf'), (120, 'leaf2'), (240, 'leaf'))):
        a = math.radians(az + 30)
        top.append(E((2.3 * math.sin(a), 13.0, 2.3 * math.cos(a) - 0.3), (1.3, 0.45, 2.4), pal,
                     'leaf%d' % k, rot=(-28, az + 30, 0)))
    top += _heart_core((0, 14.2, 0.5), 2.0, 1, 'core', 'grain')
    transform(top, R=euler(0, 0, -lean), pivot=(0, 11, 0))
    parts += top
    transform(parts, scale=(1.18, 1.18, 1.18))
    return parts


def elderheart(p):
    """千年心木：会走的古树，宽阔树冠，树干里露出发光的木纹心核，金属色的老根当腿慢慢挪动。"""
    sw = p.swing
    parts = [
        E((0, 6.6, 0), (5.0, 3.0, 4.4), 'bark', 'base'),
        E((0, 12.0, 0), (3.9, 6.8, 3.5), 'bark', 'trunk'),
        E((0, 17.0, 0), (3.3, 2.6, 3.0), 'bark2', 'trunk'),
        # 树皮纵纹
        *mirror_pair(2.6, (11.0, 2.4), (0.35, 4.0, 0.3), 'barkdark', 'trunk', mat='flat',
                     rot=(0, 30, 0)),
        E((0, 7.4, 4.2), (0.3, 1.6, 0.3), 'barkdark', 'base', mat='flat'),
    ]
    # 树干正面的心核：一圈深色树洞边框里嵌着发光的木纹核
    parts.append(E((0, 12.2, 2.9), (2.3, 2.6, 1.0), 'barkdark', 'hollowrim'))
    parts += _heart_core((0, 12.2, 3.0), 1.8, 1, 'core', 'grain', glow=True)
    # 心核上方一对古老的眼
    blink = max(0.2, p.blink)
    parts += mirror_pair(1.6, (16.8, 3.0), (0.75, 0.38 * blink, 0.3), 'eyeglow', 'eye', mat='glow')
    parts += mirror_pair(1.7, (17.4, 3.1), (1.1, 0.35, 0.4), 'barkdark', 'brow', mat='flat',
                         rot=(0, 0, 0))
    # 金属色的根腿：四条粗根向外伸，对角同步抬起往前挪
    for k, (az, phase) in enumerate(((40, 1), (-40, -1), (140, -1), (-140, 1))):
        s = sw * phase
        a = math.radians(az)
        up = max(0, s) * p.lift * 0.8
        fz = 0.7 * s
        r1 = (3.4 * math.sin(a), 3.0 + up * 0.5, 3.0 * math.cos(a) + fz * 0.5)
        r2 = (6.0 * math.sin(a), 1.2 + up, 5.4 * math.cos(a) + fz)
        parts.append(E(r1, (1.5, 1.4, 2.6), 'root', 'root%d' % k, rot=(30, az, 0)))
        parts.append(E(r2, (1.2, 1.0, 2.2), 'root2', 'root%d' % k, rot=(10, az, 0)))
        parts.append(E((r2[0] * 1.18, 0.7 + up, r2[2] * 1.18), (0.8, 0.6, 1.2), 'root',
                       'root%d' % k, rot=(0, az, 0)))
    # 两根粗枝伸向树冠
    for sx in (1, -1):
        parts.append(E((sx * 4.2, 19.8, -0.4), (0.9, 3.2, 0.9), 'bark2', 'branch',
                       rot=(0, 0, -sx * 50)))
    # 树冠：几团叶簇，前后左右错开，深浅三种绿；整体随 sway 轻晃
    crown = []
    blobs = ((0, 27.0, -0.8, 6.4, 'leaf'), (6.6, 24.6, 0.0, 5.0, 'leaf2'),
             (-6.6, 24.6, -0.4, 5.0, 'leaf2'), (3.2, 25.0, 4.0, 4.2, 'leaf'),
             (-3.4, 25.4, 3.8, 4.0, 'leaf3'), (0, 24.4, -5.6, 4.6, 'leaf3'),
             (3.6, 30.0, -2.0, 3.8, 'leaf3'), (-3.8, 29.8, -1.0, 3.8, 'leaf'),
             (9.4, 22.6, -1.6, 2.8, 'leaf'), (-9.4, 22.8, 0.8, 2.8, 'leaf3'))
    for k, (x, y, z, r, pal) in enumerate(blobs):
        crown.append(E((x, y, z), (r, r * 0.72, r), pal, 'crown%d' % k))
    # 树冠里点缀几颗铜色小果
    for k, (x, y, z) in enumerate(((4.6, 26.8, 4.6), (-5.2, 25.0, 4.0), (1.0, 30.2, 3.0),
                                   (8.6, 24.4, 2.4))):
        crown.append(E((x, y, z), (0.7, 0.7, 0.7), 'ring', 'fruit%d' % k))
    transform(crown, R=euler(0, 0, -2.0 * p.sway), pivot=(0, 18, 0))
    parts += crown
    transform(parts, scale=(1.12, 1.12, 1.12))
    return parts


# ---------------------------------------------------------------- 物种表

CH3_SPECIES = {
    'mossback': dict(build=mossback, rig='swinub', pivot=5, length=14, kind='quad',
                     palette=dict(shell='#6d6a52', rim='#4e4a3a', skin='#9caa6e',
                                  skindark='#6e7c4c', moss='#5e9a3c',
                                  moss2='#86b84a', fern='#4f8c3a', stone='#9a958a', eye='#1e1a24')),
    'mossmound': dict(build=mossmound, rig='donphan', pivot=9, length=22, kind='quad',
                      palette=dict(soil='#7a5c40', grass='#5f9c3e', grass2='#7cb64c',
                                   moss='#4c8636', rim='#4a3a2c',
                                   skin='#b4a27a', skindark='#7c6a4c', stone='#a39e92',
                                   stone2='#7d7a72', nail='#e0d6b8',
                                   bark='#6a4a32', leaf='#6cbc4a', leaf2='#4e9a3a', fern='#3f8a40',
                                   eye='#1e1a24')),
    'dunemole': dict(build=dunemole, rig='sandshrew', pivot=5, length=14, kind='quad',
                     palette=dict(fur='#d8b47a', belly='#f0dcb0', paw='#eaa2a0', claw='#f4ecd8',
                                  pink='#f08aa0',
                                  pink2='#f6b2c0', eye='#1e1a24')),
    'dunedelver': dict(build=dunedelver, rig='sandslash', pivot=7, length=18, kind='quad',
                       palette=dict(fur='#c49a62', belly='#e8d0a2', paw='#d88c8a', claw='#f0e6cc',
                                    pink='#e87a92',
                                    pink2='#f2a6b6', stone='#8e8a84', sandstone='#d6a868',
                                    stonedark='#8a6038',
                                    eye='#1e1a24')),
    'terracot': dict(build=terracot, rig='machoke', pivot=10, length=10, kind='hop',
                     palette=dict(clay='#c8714a', clay2='#a0553a', armor='#b8663e',
                                  bronze='#8e8a5a', bronze2='#66623e',
                                  slot='#fff2b0', socket='#3a1c14', crack='#6a3424')),
    'terrarch': dict(build=terrarch, rig='tyranitar', pivot=11, length=12, kind='hop',
                     palette=dict(clay='#b05e3a', clay2='#86442c', armor='#9c5434',
                                  bronze='#d6b456', bronze2='#9a7a30',
                                  shaft='#5a3a26', tassel='#c8322a', slot='#fff2b0',
                                  socket='#3a1c14', glowcrack='#ffc65a')),
    'glyphsnake': dict(build=glyphsnake, rig='ekans', pivot=5, length=16, kind='crawl',
                       palette=dict(scale='#d8b884', scale2='#c4a070', belly='#f0e0b8',
                                    hoodin='#e8d2a0',
                                    carve='#6a4a2e', teal='#4ee0c8', eye='#2a1a30')),
    'stelewyrm': dict(build=stelewyrm, rig='arbok', pivot=10, length=14, kind='crawl',
                      palette=dict(scale='#c2a878', scale2='#a88c60', belly='#e2d2aa',
                                   stele='#b4a68e', stele2='#9a8c74',
                                   hoodin='#d4c6a4', carve='#5a4430', teal='#46e6d0',
                                   crown='#d8b04a', eye='#2a1a30')),
    'barkling': dict(build=barkling, rig='smeargle', pivot=8, length=10, kind='hop',
                     palette=dict(bark='#9a6e48', bark2='#7a5236', joint='#5a3a28', ring='#c49a6a',
                                  hollow='#24161e',
                                  ghost='#a6f0e0', leaf='#7cc85a', leaf2='#5aa646', vine='#4e8a3a',
                                  string='#b8f4d8')),
    'groveward': dict(build=groveward, rig='sceptile', pivot=15, length=12, kind='hop',
                      palette=dict(bark='#7e5a3c', bark2='#5e402a', joint='#46301f',
                                   armor='#9a7a54', moss='#5e9a48',
                                   moss2='#467a3a', hollow='#1e1218', lantern='#ffd86a',
                                   antler='#6a4c34')),
    'heartsprout': dict(build=heartsprout, rig='sunkern', pivot=7, length=10, kind='hop',
                        palette=dict(bark='#a49c94', barkdark='#4a4650', ring='#c0904a',
                                     ring2='#b8c0cc', root='#8a6a4e',
                                     leaf='#7ccc5a', leaf2='#5ab04a', core='#d6a05a',
                                     grain='#8a5a2c', blush='#e8a0a0',
                                     eye='#1e1a24')),
    'elderheart': dict(build=elderheart, rig='exeggutor', pivot=14, length=10, kind='quad',
                       palette=dict(bark='#6e5038', bark2='#5a4030', barkdark='#33241c',
                                    core='#ffc85a', grain='#a0602a',
                                    eyeglow='#ffe8a0', root='#b08a4a', root2='#8a9096',
                                    leaf='#4f9a44', leaf2='#3c7e3a',
                                    leaf3='#6cb450', ring='#d0a050')),
}


def write_species(key, anims):
    creatures.write_species(key, anims)
    (creatures.ASSETS / key / 'credits.txt').write_text(CREDITS.format(rig=CH3_SPECIES[key]['rig']))


def main(keys):
    creatures.SPECIES.update(CH3_SPECIES)
    built = {}
    for key in keys:
        if key not in CH3_SPECIES:
            raise SystemExit('unknown chapter 3 form: %s' % key)
        anims = creatures.build_species(key)
        write_species(key, anims)
        built[key] = anims
        print(key, {n: (a['fw'], a['fh'], len(a['rows'][0])) for n, a in anims.items()},
              'silhouette', creatures.silhouette(anims))
    creatures.record_silhouettes({k: creatures.silhouette(a) for k, a in built.items()})
    if set(keys) == set(CH3_SPECIES):
        SHEET.parent.mkdir(parents=True, exist_ok=True)
        creatures.contact_sheet(built).convert('RGB').save(SHEET, optimize=True)
        print('contact sheet', SHEET.relative_to(creatures.ROOT))
    return built


if __name__ == '__main__':
    main(sys.argv[1:] or list(CH3_SPECIES))
