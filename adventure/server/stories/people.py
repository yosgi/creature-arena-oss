"""手记里的人物卡片：遇到过的人和伙伴，各一张小卡，写着口头禅和一起做过的事。

卡片只从已有的进度里推出来，不写任何新存档，所以老存档打开就有。每个剧情模块自己放一份：

    CARDS = {
        '编号': dict(name='乔叔', look=10, zone=TOWN, line='口头禅', moments=[
            (flag, '一起做过的事'),                 # 有这个进度就写上
            (flag, 'give', '……'),                  # 进度正好是这个值（或 'give:3' 这种带尾巴的值）
            (flag, ('0', '1'), '……'),              # 几个值里的任何一个
        ]),
    }

- look：人物外观号；换了衣服的写 (外观号, 衣服)；伙伴写形态名，比如 'ampharos'。
- zone：野外区域，写区域 ID（'ranch'）或 regions.Z(...) 给的下标都行，决定卡片排在哪儿。
- flag：flags 里的键，或 facts() 里另外推出来的几种（见下）。
模块只要有一个类是 wild.Field 的父类，CARDS 就会被收进来，不用在这里登记。
几个模块写同一个编号：卡片用先收到的那份，moments 接在一起。第一件事发生后卡片才出现。
"""
import sys
from functools import lru_cache

from world.regions import Z

# 卡片按旅途的先后排：先是故事走过的地图，其余照区域下标。
ROUTE = [Z(k) for k in ('tide_town', 'windmill_meadow', 'ranch', 'starfall_lake', 'fog_woods', 'shipwreck_bay',
                         'red_rock_valley', 'mist_pines', 'north_wind', 'maple_bridge')]


def collect(modules):
    cards = {}
    for module in modules:
        for key, card in getattr(module, 'CARDS', {}).items():
            if key in cards:
                cards[key]['moments'] += list(card['moments'])
            else:
                zone = card['zone']
                cards[key] = dict(card, zone=Z(zone) if isinstance(zone, str) else zone, moments=list(card['moments']))
    def order(item):
        zone = item[1]['zone']
        return (0, ROUTE.index(zone)) if zone in ROUTE else (1, zone)
    return dict(sorted(cards.items(), key=order))


@lru_cache(maxsize=1)
def cards():
    from field.wild import Field
    return collect(dict.fromkeys(sys.modules[c.__module__] for c in Field.__mro__ if c is not object))


def catalog():
    """开局发给客户端一次的静态内容；之后快照里只报哪几件事发生了。"""
    return {key: dict(name=c['name'], look=c['look'], zone=c['zone'], line=c['line'],
                      moments=[m[-1] for m in c['moments']]) for key, c in cards().items()}


def facts(field, i):
    """已有的进度，统一成 {键: 值}：flags 原样；另外还有
    keepsake:<编号>（自己的纪念册）、seen:<地点>（任一位在那里的结果，比如 '胜利'）、
    tide:accepted / tide:met / tide:heard / tide:give / tide:keep（潮汐镇的进度不在 flags 里）。"""
    out = dict(field.flags)
    out.update({'keepsake:'+str(page.get('id')): '1' for page in field.keepsakes[i]})
    for seat in ([i] if field.solo else [1-i, i]):
        out.update({'seen:'+key: value for key, value in field.seen[seat].items()})
    story = field.tide_story
    out.update({'tide:'+key: '1' for key in ('accepted', 'met', 'heard') if story[key]})
    out.update({'tide:'+choice: '1' for choice in story['choice'] if choice})
    return out


def happened(known, moment):
    flag, *want, _ = moment
    if flag not in known:
        return False
    if not want:
        return True
    value = str(known[flag])
    return any(value == w or value.startswith(w+':') for w in ((want[0],) if isinstance(want[0], str) else want[0]))


def met(field, i):
    """{编号: [发生过的事的序号]}，只列见过的。"""
    known = facts(field, i)
    found = {key: [n for n, m in enumerate(c['moments']) if happened(known, m)] for key, c in cards().items()}
    return {key: rows for key, rows in found.items() if rows}
