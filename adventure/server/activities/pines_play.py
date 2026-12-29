"""Small things to do in the Mist Pines that need more than a line or a seat: nine numbers to count along the road, needles
to rake into a heap one can jump into, a bed of pines to water, the white box that knows the weather, and the window
behind the school. Where they stand is in world/maps/mist_pines.py, their drawing in web/maps/mist_pines_live.js.
"""
from activities.map_play import HANDLERS, VIEWS
from world.sky import RAIN

WATER, CARE = 'mp_water', 8  # shared flag 'day:n', the last day somebody watered and on how many days
HEAP = 'mp_heap'  # shared flag 'day:n', how high the needles are today
TOP = 3
# Whole sentences, so that the catalogue holds each of them.
SPOKEN = ('「一。」', '「二。」', '「三。」', '「四。」', '「五。」', '「六。」', '「七。」', '「八。」', '「九。」')
RAKED = ('哗，哗。松针跟着耙子跑。', '有小腿那么高了。', '好大一堆！……好想跳进去。')
RAKED_BOTH = '一个往左耙，一个往右耙，堆在中间碰上了。'
SKIES = {'晴': '今天晴，风很小。', '薄雾': '今天有一点薄雾，走路看脚底下。', '小雨': '今天小雨。有人在旁边画了一把伞。',
         '阵雨': '今天阵雨，一会儿就停。', '雷雨': '今天打雷。旁边写着「不许站在树底下」。'}


def whole(text):
    """The number in a text of a save, or None when there is none."""
    try:
        return int(text)
    except ValueError:
        return None


def number(f, key):
    """(day, n) of a flag 'day:n'."""
    day, _, n = str(f.flags.get(key, '')).partition(':')
    return whole(day), max(0, whole(n) or 0)


def today(f, key):
    day, n = number(f, key)
    return n if day == f.life.day(f.now) else 0


def count(f, i, s):
    """One number a post. Whoever goes from one to nine without missing one hears the wood count along."""
    n, toy = s['n'], f.toys.setdefault('mp_count', {})
    f.play_at[s['id']] = f.now
    toy['next'] = n+1 if n == 1 or toy.get('next') == n else 0
    if n < 9 or not toy['next']:
        return f.share(i, SPOKEN[n-1])
    toy['next'] = 0
    f.share(i, '「九！」远处有谁跟着喊了一声：「十！」' if f.school_over() else '「九……」远处也有谁数到九。然后，停住了。')


def heap(f, i, s):
    n = today(f, HEAP)
    if n >= TOP:
        f.play_at[s['id']] = f.now
        return f.play_sit(i, s)
    who, at = f.play_by.get(s['id'], (i, -99))
    f.play_by[s['id']], f.play_at[s['id']] = (i, f.now), f.now
    f.flags[HEAP] = f'{f.life.day(f.now)}:{n+1}'
    f.want_save = True
    f.share(i, RAKED_BOTH if who != i and f.now-at < 4 and n+1 < TOP else RAKED[n])


def view_heap(f, row, s):
    row['n'] = today(f, HEAP)
    sits = any(r and r['id'] == s['id'] for r in f.rest)
    if sits:
        row['in'] = 1
    elif row['n'] >= TOP:
        row['verb'] = '跳进去'


def sprinkle(f, i, s):
    day, n = number(f, WATER)
    if f.sky in RAIN:
        return f.share(i, '雨已经在浇了。小松树张着叶子，喝得正高兴。')
    f.play_at[s['id']] = f.now
    if day == f.life.day(f.now):
        return f.share(i, '今天喝饱啦。再浇，它要打嗝了。')
    f.flags[WATER] = f'{f.life.day(f.now)}:{min(CARE, n+1)}'
    f.want_save = True
    f.share(i, '水渗下去了。小松树抖了抖，好像站直了一点。' if not n else '比上回多了一圈新针叶，嫩嫩的，不扎手。')


def view_water(f, row, s):
    day, n = number(f, WATER)
    row['n'], row['care'] = int(day == f.life.day(f.now)), n


def weather(f, i, s):
    f.play_at[s['id']] = f.now
    hour = f.life.hour(f.now)
    f.share(i, '本子上写着：「天黑了，明天再记。」' if f.life.night(f.now) else
            SKIES.get(f.sky, SKIES['晴'])+('草上的雾，太阳一高就散。' if hour < 8 and f.sky not in RAIN else ''))


def listen(f, i, s):
    f.play_at[s['id']] = f.now
    f.share(i, f.school_window())


HANDLERS.update(count=count, heap=heap, sprinkle=sprinkle, weather=weather, listen=listen)
VIEWS.update(heap=view_heap, sprinkle=view_water)
