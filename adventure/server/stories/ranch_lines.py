"""What Amu, Qinghe and the shop girl Bohe say in passing: by hour, by weather, and by what the two
players have done on the ranch. Their stories are in ranch.py and ranch_life.py.
"""
from i18n import listing
from stories.ranch_stage import LAKE_NET
from world.sky import RAIN


def rains(f):
    return f.sky in RAIN


def amu(f, when, usual):
    """Slow and gentle; he talks about sheep as if they were neighbours."""
    return greeted(f, amu_says(f, when, usual))


def greeted(f, rows):
    """Whoever comes riding up is greeted before anything else."""
    # Who is speaking to him: the talk that was opened last (activities/life.py: speak).
    if not any(q and q['id'] == f.life.ticket and f.now-f.steed_landed[i] < 4 for i, q in enumerate(f.life.talk)):
        return rows
    hello = '哟，骑着马来的！慢点下，不着急。'
    return [listing([hello, row], '') for row in rows]


def amu_says(f, when, usual):
    if rains(f):
        return ['下雨天它们挤成一团，谁是谁都分不清。反正都湿。',
                '铃铛一沾水就哑了。我听脚步，也认得出是哪一只。']
    if when == 'home':
        if f.farm_settled():
            return ['大麦搬去草药房后头了。傍晚我替它数，数到十一，总想再找一只。', '傍晚最好听。铃铛一路响过来，每只都不一样。']
        return ['羊不用我数。大麦在路口点着头呢，它比我准。', '傍晚最好听。铃铛一路响过来，每只都不一样。']
    if when == 'night':
        return [usual, '小声点。最边上那只耳朵灵，它一醒，全醒。']
    out = [usual, '刚梳完一只，还有十只排着队。都装没看见我。']
    if any(row.get('wind') == '胜利' for row in f.seen):
        out.append('铃野又说起你们了。她平时只记得住马的名字。')
    return out


def qinghe(f, when, usual):
    """Brisk and dry; she sees through everybody, above all Old Du."""
    home = f.farm_settled()
    if rains(f):
        return ['下雨天，腿疼的都来了。羊一只，老杜一个。他还不承认。']
    if when == 'home':
        return ['老杜端来两只碗，搁下就走。走得可比来的时候慢。' if home
                else '老杜每天傍晚来看白糖，说是路过。草药房后头，哪有路。']
    if when == 'night':
        return [usual, '柜台上的别乱闻。上回有人闻完，打了一夜喷嚏。']
    out = [usual, '白糖的药一天换三回。早上，中午，还有它不肯的时候。']
    if 'ranch_fraud' in f.flags:
        out.append('有人说我卖八十金币的药？真卖得出去，我这屋顶早就不漏了。')
    if f.flags.get('farm_blanket') == 'ewe':
        out.append('那条毯子，白糖踩了三圈才肯躺下。现在谁碰一下，它跟谁急。')
    return out


def bohe(f, when, usual):
    """The youngest; she knows the world by its smells."""
    if rains(f):
        return ['下雨的时候薄荷最香！不是说我，是窗台上那盆。']
    if when != 'day':
        return ['青禾姐快回来了。快帮我闻闻，哪一瓶放错了？']
    out = [usual, '我闻得出你们从哪儿来。草，奶酪……咦，你踩到什么了？']
    if f.farm_settled():
        out.append('大麦搬来以后，屋里全是狗味。……我喜欢。')
    if any(row.get('wind') == '胜利' for row in f.seen) and LAKE_NET not in f.flags:
        out.append('东边吹来的风里，有个我不认识的味道。不好闻。')
    return out


LINES = {'阿牧': amu, '青禾': qinghe, '薄荷': bohe}


def line(f, name, usual):
    """The words of today, or None for everybody else. usual: the line in activities/life.py."""
    if name not in LINES or not f.tide_story['active']:
        return None
    rows = LINES[name](f, f.farm_time(), usual)
    today, (day, said) = f.life.day(f.now), f.lines_said.get(name, (None, 0))
    said = said+1 if day == today else 0  # whoever asks again hears the next one
    f.lines_said[name] = today, said
    return rows[(today+said) % len(rows)]
