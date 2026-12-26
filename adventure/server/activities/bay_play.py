"""Small things to do in Shipwreck Bay that need more than a line or a seat: raking salt, turning the rope wheel,
digging on the flat and knocking on the great wreck. Where they stand is in world/maps/shipwreck_bay.py, their
drawing in web/maps/shipwreck_bay_life.js. Only the finished rope stays: it becomes the handrail of the boardwalk.
"""
from activities.map_play import HANDLERS, VIEWS

ROPE = 'bay_rope_done'  # shared flag: pieces of handrail, as a digit
PIECES, TURNS = 6, 4
HEAPS = 5
TOGETHER = 4  # seconds
SALT = ('水一退，盐就留下来了。', '再耙一下，白的都到这边来。', '堆起来了，像一座小雪山。', '尖尖上又滑下来一点。', '满一堆！晒两天，就能下锅。')
FINDS = ('一只蛤蜊，喷了你一脸水。', '半块蓝瓷片，边都磨圆了。', '一只小螃蟹。它把洞又填上了。', '一枚旧铜扣，上面有个船锚。')
ANSWERS = ('咚，咚。……里面也敲了两下。', '咚咚咚。里面也是三下，还多了一声笑。', '咚。……「没人！」里面有人说。')


def count(f):
    value = f.flags.get(ROPE)
    return min(PIECES, int(value)) if isinstance(value, str) and value.isdigit() else 0


def press(f, i, s):
    """Count a use; True when somebody else used it just before."""
    last = f.toys.get(s['id'], {})
    f.toys[s['id']] = dict(last, n=last.get('n', 0)+1, who=i)
    both = last.get('who', i) != i and f.now-f.play_at.get(s['id'], -99) < TOGETHER
    f.play_at[s['id']] = f.now
    return both


def rake(f, i, s):
    both = press(f, i, s)
    n = f.toys[s['id']]['n']
    f.share(i, '一个推，一个拢，盐堆一下子就高了。' if both else SALT[(n-1) % HEAPS])


def twist(f, i, s):
    if count(f) >= PIECES:
        press(f, i, s)
        return f.share(i, '栈道的扶手都装好了。这一根，留着修船。')
    both = press(f, i, s)
    toy = f.toys[s['id']]
    toy['turn'] = toy.get('turn', 0)+(2 if both else 1)
    if toy['turn'] < TURNS:
        return f.share(i, '三股麻绳拧到一起，吱呀，吱呀。')
    toy['turn'] = 0
    f.flags[ROPE] = str(count(f)+1)
    f.want_save = True
    f.share(i, '最后一段也搓好了。断桅栈道从头到尾都有扶手了！' if count(f) == PIECES else '搓好一段！栈道上又多了一截扶手。')


def dig(f, i, s):
    press(f, i, s)
    f.share(i, FINDS[(f.toys[s['id']]['n']-1) % len(FINDS)])


def hull(f, i, s):
    press(f, i, s)
    f.share(i, '咚。……咚。声音很轻，怕吵醒谁。' if f.life.night(f.now) else ANSWERS[(f.toys[s['id']]['n']-1) % len(ANSWERS)])


def view(f, row, s):
    row['n'] = f.toys.get(s['id'], {}).get('n', 0)


def view_rope(f, row, s):
    row['n'], row['turn'] = count(f), f.toys.get(s['id'], {}).get('turn', 0)


HANDLERS.update(rake=rake, twist=twist, dig=dig, hull=hull)
VIEWS.update(rake=view, twist=view_rope, dig=view, hull=view)
