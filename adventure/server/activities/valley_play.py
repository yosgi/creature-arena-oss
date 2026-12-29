"""Small things to do in Red Rock Valley that need a state of their own: boiling an egg in the spring, putting a
wooden horse back on its feet, filling a bottle with coloured sand, five singing stones, and a scarecrow with a loose
arm. Where they stand is in world/maps/red_rock_valley.py, their drawing in web/maps/red_rock_valley_live.js. The
horse, the scarecrow and the bottles stay as one left them.
"""
from activities.map_play import HANDLERS, VIEWS

HORSE, ARM = 'rr_horse', 'rr_arm'  # shared flags: '1', and the day the arm was mended
BOTTLE = 'rr_bottle%d'  # shared flag for each trainer: the layers from the bottom up, as digits
FULL, COLOURS = 5, 7
SOFT, HARD, GONE = 5, 14, 60  # seconds in the water: until an egg is done, until it bursts, until the basket is empty again
TOGETHER = 4  # seconds
SONG = ('咚。', '嗡……', '叮。', '叮——', '当！')
LAYERS = ('铺了一层砖红的。', '倒进去一层橘黄的，沙沙响。', '一层奶白的，像云。', '一层粉橙的，像傍晚。', '一层紫的！不知道是从哪块石头上掉下来的。',
          '一层金黄的，会发亮。', '一层青绿的，凉凉的颜色。')


def press(f, i, s):
    """Count a use; True when somebody else used it just before."""
    last = f.toys.get(s['id'], {})
    f.toys[s['id']] = dict(last, n=last.get('n', 0)+1, who=i)
    both = last.get('who', i) != i and f.now-f.play_at.get(s['id'], -99) < TOGETHER
    f.play_at[s['id']] = f.now
    return both


def cooking(f):
    """Seconds since the basket went into the water, or None."""
    since = f.toys.get('rr_boil', {}).get('down')
    return f.now-since if since is not None and f.now-since < GONE else None


def boil(f, i, s):
    done = cooking(f)
    press(f, i, s)
    toy = f.toys[s['id']]
    if done is None:
        toy['down'] = f.now
        return f.share(i, '篮子「咕咚」一声下去了，里面有几颗蛋。数到十再提上来。')
    toy.update(down=None, egg=0 if done < SOFT else 1 if done < HARD else 2)
    f.share(i, ('提早了！蛋黄还是稀的，得用吸的。', '刚刚好！蛋黄像小太阳。每人一颗，烫得直吹气。', '煮久了，蛋壳全裂开了，倒是更入味。')[toy['egg']])


def view_boil(f, row, s):
    done = cooking(f)
    if done is not None:
        row['down'], row['verb'] = round(done, 1), '提上来'
    elif f.toys.get(s['id'], {}).get('egg') is not None:
        row['egg'] = f.toys[s['id']]['egg']


def upright(f, i, s):
    if f.flags.get(HORSE):
        press(f, i, s)
        return f.share(i, '轻轻一推，它就前后摇了起来。')
    press(f, i, s)
    f.flags[HORSE], f.want_save = '1', True
    f.share(i, '一只小木马，大概是从搬家的车上掉下来的。你把它扶起来，拍掉了沙子。')


def view_upright(f, row, s):
    if f.flags.get(HORSE):
        row['n'], row['verb'] = 1, '推一推'


def layers(f, n):
    value = f.flags.get(BOTTLE % n)
    return value if isinstance(value, str) and value.isdigit() and len(value) <= FULL and max(value) < str(COLOURS) else ''


def sand(f, i, s):
    both, own = press(f, i, s), layers(f, i)
    if len(own) >= FULL:
        return f.share(i, '两瓶沙子并排站在架子上，没有一层是一样的。' if len(layers(f, 1-i)) >= FULL else '你的沙瓶装满了，就摆在架子上。谁来了都看得见。')
    # The next colour, one further for the second trainer, so that no two bottles are alike.
    colour = (int(own[-1])+1+i if own else i*3) % COLOURS
    f.flags[BOTTLE % i], f.want_save = own+str(colour), True
    f.share(i, '最后一层！塞上木塞，摆回架子上。' if len(own) == FULL-1 else '一人一勺，谁也不等谁。' if both else LAYERS[colour])


def view_sand(f, row, s):
    row['jars'] = [layers(f, n) for n in (0, 1)]
    if all(len(q) >= FULL for q in row['jars']):
        row['verb'] = '看看'


def lith(f, i, s):
    x = f.players[i]['pos'][0]
    both = press(f, i, s)
    toy = f.toys[s['id']]
    # The stone one stands in front of sounds; whoever stays and strikes again goes on to the next.
    here = min(4, max(0, int(x//24)-16))
    toy['k'] = (toy['k']+1) % 5 if toy.get('at') == (i, here) else here
    toy['at'] = i, here
    f.share(i, '一高一低，两个音正好合上。整面石壁都跟着哼了一声。' if both else SONG[toy['k']])


def view_lith(f, row, s):
    if 'k' in f.toys.get(s['id'], {}):
        row['k'] = f.toys[s['id']]['k']


def hat(f):
    """The morning after, somebody has given it a hat (Auntie Pomegranate, stories/valley_folk.py)."""
    day = f.flags.get(ARM, '')
    return isinstance(day, str) and day.lstrip('-').isdigit() and f.life.day(f.now) > int(day)


def mend(f, i, s):
    press(f, i, s)
    if f.flags.get(ARM):
        return f.share(i, '不知道谁给它戴了顶新帽子。它看起来神气多了。' if hat(f) else '两只胳膊都平平的。它站得可认真了。')
    f.flags[ARM], f.want_save = str(f.life.day(f.now)), True
    f.share(i, '你把它耷拉下来的那只胳膊扶平，又用草绳绕了三圈。好啦，站直。')


def view_mend(f, row, s):
    if f.flags.get(ARM):
        row['n'], row['verb'] = 2 if hat(f) else 1, '看看'


HANDLERS.update(boil=boil, upright=upright, sand=sand, lith=lith, mend=mend)
VIEWS.update(boil=view_boil, upright=view_upright, sand=view_sand, lith=view_lith, mend=view_mend)
