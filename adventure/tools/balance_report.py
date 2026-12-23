"""冒险数值核对：经验节奏、捕获率、经济，以及用真实战斗核心模拟的遭遇胜率。

python3 balance_report.py            只算公式部分（秒出）
python3 balance_report.py --battles  另外调用 Godot 跑 balance_probe.gd（数分钟）
python3 balance_report.py --battles --only=maple --seeds=24  只跑枫桥双人道馆（单人 + AI 第二席、合作）
python3 balance_report.py --battles --only=fog_swarm         只跑第四章的伙伴自愿战（只有初始伙伴）
"""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'server'))

from creatures.growth import REQUIREMENTS, MAX_LEVEL, SPECIES, LEGEND_TIERS, level_cap, scaled_xp
from battle.encounter import curve, member
from creatures.field_data import (POOLS, CATCH_BASE, CRUSH_GAP, DOWN_BONUS, FAMILY, LINES,
                                  START_STAGE, unit)
from field.journey import SPOTS, MAPLE_GYM
from battle.trials import GYM_RULES, POWER, opposing_side, opposing_teams
from field.wild import wild_health, ally_foe
from creatures.roster import PARTNERS, PROJECT

STARTERS = ['charmander', 'squirtle', 'bulbasaur', 'pichu', 'gastly', 'larvitar']


def stage_at(key, level):
    line = LINES[key]
    return line[min(len(line)-1, sum(n <= level for n in REQUIREMENTS))]


def mon(key, level):
    return dict(member(key, level, 0), form=stage_at(key, level))


def wild_yield(opponent_key, opponent_level, rank, level):
    base = SPECIES.get(opponent_key, (None, 50+5*rank))[1]
    return scaled_xp(base, opponent_level, level)


def xp_table():
    """Wins needed per level for a starter that only fights the local wild band."""
    rows = []
    for key in ('charmander', 'pichu', 'larvitar'):
        levels = curve(key)
        level, xp, wins, trail = 1, 0, 0, []
        while level < MAX_LEVEL and wins < 200:
            # 南部野生 2–5 级，北部 5–8 级。跟着自身等级去对应区域。
            band = 3.5 if level < 5 else 6.5
            gain = wild_yield('x', round(band), 1, level)
            cap = levels[level+1]-1 if level+1 < MAX_LEVEL else levels[-1]
            xp = min(xp+gain, cap)
            wins += 1
            while level < MAX_LEVEL and xp >= levels[level]:
                level += 1
                trail.append((level, wins))
        rows.append((key, trail))
    return rows


def catch_table():
    """每个稀有度：等级碾压直投（低 3 级 / 低 5 级，无准备 / 潜行+绕背）和打趴后投球（同级 / 野生高 1 级）。"""
    out = []
    for rank in range(7):
        row = []
        for gap in (-3, -5):
            crush = min(30, 15+3*(-gap-CRUSH_GAP))
            base = CATCH_BASE[rank]+crush
            row.append((max(2, min(85, base)), max(2, min(85, base+14+8))) if rank < 5 else (0, 0))
        for gap in (0, 1):
            down = CATCH_BASE[rank]+DOWN_BONUS-(5*gap if gap > 0 else 0)
            row.append((max(25, min(95, down)),)*2)
        out.append(row)
    return out


def team(lead, level, mates, mate_level):
    return [unit(mon(lead, level))] + [unit(mon(k, mate_level)) for k in mates]


def opponents(s, coop=False):
    """和 trials.Trial 同一套：单人是首领 + 后备；合作只有一只加强过的首领（2v1）。"""
    return opposing_side(s, s.get('power', POWER[s['kind']]), coop)


def teams(s, coop=False):
    """对手方的所有席位（枫桥双胞胎是两席），和 trials.Trial 一样。"""
    return opposing_teams(s, s.get('power', POWER[s['kind']]), coop)


def battle_cases(seeds):
    cases = []
    # 野外：随行伙伴 + 1~2 只本地伙伴，对当地常见种。
    for lead in STARTERS[:3]:
        for lv, wild, wl in [(1, 'sentret', 2), (2, 'mareep', 3), (3, 'pichu', 4),
                             (4, 'machop', 6), (5, 'geodude', 7), (7, 'houndour', 8)]:
            mates = [] if lv < 3 else ['sentret'] if lv < 5 else ['sentret', 'mareep']
            p = team(lead, lv, mates, max(1, lv-1))
            cases.append(dict(name=f'wild {lead}{lv} vs {wild}{wl}', seeds=seeds, wild=True,
                              parties=[p, [unit(mon(wild, wl), wild_health(len(p)))]]))
            # 单人模式的 AI 同伴一起打：同伴低一级，队伍数量相同；野生伙伴按 wild.ally_foe 加强。
            pal = STARTERS[(STARTERS.index(lead)+1) % len(STARTERS)]
            cases.append(dict(name=f'wild+ally {lead}{lv} vs {wild}{wl}', seeds=seeds, wild=True,
                              partner_cards=False,
                              parties=[p, team(pal, max(1, lv-1), mates, max(1, lv-2)),
                                       [ally_foe(mon(wild, wl), len(p))]]))
    # 传说的徽章档位（progression.json legend_tiers）：按升档后的等级再跑一遍，随行等级取该档的上限。
    sites = list(SPOTS.items())
    for k, s in SPOTS.items():
        for need, level in LEGEND_TIERS.get(k, ()):
            sites.append((f'{k}@{need}b', dict(s, level=level, cap=level_cap(need))))
        # 第三章碑王：念过碑文以后（helped）倍率 ×0.75、没有开场沙暴、半血阶段换成 calm 的场地。
        if s.get('calm'):
            sites.append((f'{k}+glyph',
                          dict(s, power=s.get('power', POWER[s['kind']])*.75, terrain='',
                               phase=s['calm'])))
    for k, s in sites:
        if s['kind'] not in ('elite', 'boss', 'gym', 'legend'):
            continue
        # rec：地点自己写的推荐等级（第三章的道馆、精英、霸主、传说都在 10 级以上）。
        lv = s.get('rec') or min(s.get('cap', MAX_LEVEL), s['level'])
        if s.get('starter_only'):
            cases += starter_cases(k, s, lv, seeds)
            continue
        pool = POOLS[s['z']] if s['z'] < len(POOLS) else POOLS[9]
        mates = ['sentret', pool[0], pool[1]][:1 if lv < 4 else 2]  # 对战只出前三只
        for lead in STARTERS[:4]:
            p = team(lead, lv, mates, max(1, lv-1))
            cases.append(dict(name=f'{s["kind"]} {k} L{s["level"]} solo {lead}', seeds=seeds,
                              parties=[p, opponents(s)], terrain=s.get('terrain', ''),
                              gym=GYM_RULES.get(k, ''),
                              phase=s.get('phase', s.get('terrain', ''))
                              if s['kind'] in ('boss', 'legend') else ''))
        if s['kind'] in ('boss', 'legend', 'gym'):
            p = team('charmander', lv, mates, max(1, lv-1))
            q = team('squirtle', lv, mates, max(1, lv-1))
            cases.append(dict(name=f'{s["kind"]} {k} L{s["level"]} coop', seeds=seeds,
                              partner_cards=False, parties=[p, q, opponents(s, True)],
                              gym=GYM_RULES.get(k, ''), terrain=s.get('terrain', ''),
                              phase=s.get('phase', s.get('terrain', ''))
                              if s['kind'] in ('boss', 'legend') else ''))
    cases += maple_cases(seeds)
    cases += rival3_cases(seeds)
    return cases


# 第五章第三次劲敌战（单人）：玩家按峡谷推荐等级（首发 Lv21、队友 Lv20，队友是哨兵鼠 + 峡谷第一只常见种），
# 对劲敌在峡谷练出来的固定三只（chapter5.RIVAL_TEAM，倍率 1，和 Field.ch5_rival_team 一样）。没有场地效果。
def rival3_cases(seeds):
    from stories.chapter5 import RIVAL_TEAM
    from world.regions import Z
    from battle.trials import opponent
    pool = POOLS[Z('thunder_gorge')]
    foes = [unit(opponent(form, lv)) for form, lv in RIVAL_TEAM]
    return [dict(name=f'rival rival3 L21 solo {lead}', seeds=seeds, terrain='', phase='',
                 parties=[team(lead, 21, ['sentret', pool[0]], 20), foes]) for lead in STARTERS[:4]]


# 枫桥双人道馆：只能两人一起打，所以「单人」也是 2v2，第二席是 AI 劲敌。
# 口径（推算，写明假设）：
# - 玩家带着潮汐、牧风两枚徽章来，上限 13；首发 Lv12，队友 Lv11（推荐等级 = 道馆首发等级）。
#   队友沿用其他遭遇的写法：哨兵鼠 + 本区第一只常见种（枫桥镇是孵巢鸟）。
# - 单人时第二席是 AI 劲敌。按 journey.tick_trip 推算：劲敌每分钟随机一只拿 Lv4 野生的经验，
#   上限 10 时一两个小时后停在 Lv9～10。这里取首发 Lv10、队友 Lv9。
# - 合作时第二席换成好友的队伍（Lv12 + Lv11）。两种情况的物种完全一样，只差第二席的等级：
#   成分对胜率的影响比两三级大得多（试过换劲敌的队友，单人反而比合作高），固定成分才比得出差别。
# - 4 组首发轮流坐第一席，搭档是下一位初始伙伴；看合计，单看一组没有意义（火系打炽枫鹿天然占优）。
MAPLE_MATES = ['sentret', 'nestkeeper']
RIVAL_LEVELS = (10, 9)


def maple_cases(seeds, site=None):
    s = dict(MAPLE_GYM, id='maple', **(site or {}))
    lv = min(level_cap(2), s['level'])
    # 双人道馆永远是合作（对面双胞胎各一只，2v2，不发伙伴牌）。
    foes = teams(s, True)
    common = dict(seeds=seeds, gym=GYM_RULES['maple'], terrain=s.get('terrain', ''), phase='',
                  partner_cards=False)
    cases = []
    for n, lead in enumerate(STARTERS[:4]):
        friend = STARTERS[(n+1) % 4]
        me = team(lead, lv, MAPLE_MATES, lv-1)
        cases.append(dict(name=f'gym maple L{s["level"]} solo {lead}+ai-{friend}', **common,
                          parties=[me, team(friend, RIVAL_LEVELS[0], MAPLE_MATES, RIVAL_LEVELS[1]),
                                   *foes]))
        cases.append(dict(name=f'gym maple L{s["level"]} coop {lead}+{friend}', **common,
                          parties=[me, team(friend, lv, MAPLE_MATES, lv-1), *foes]))
    return cases


# 第四章的伙伴自愿战（starter_only，只能合作）：两边都只有初始伙伴。
# 口径：玩家的初始伙伴取推荐等级；单人时第二席是 AI 劲敌的初始伙伴，trials.Trial.member
# 会把它这一场抬到和玩家的初始伙伴同级，所以单人和双人的阵容一样，只是第二席换成 AI 操作。


def starter_cases(k, s, lv, seeds):
    foes = [opponents(s, True)]
    common = dict(seeds=seeds, terrain=s.get('terrain', ''), phase=s.get('terrain', ''),
                  partner_cards=False)
    cases = []
    for n, lead in enumerate(STARTERS[:4]):
        friend = STARTERS[(n+1) % 4]
        me = [unit(mon(lead, lv))]
        cases.append(dict(name=f'{s["kind"]} {k} L{s["level"]} solo {lead}+ai-{friend}', **common,
                          parties=[me, [unit(mon(friend, lv))], *foes]))
        cases.append(dict(name=f'{s["kind"]} {k} L{s["level"]} coop {lead}+{friend}', **common,
                          parties=[me, [unit(mon(friend, lv))], *foes]))
    return cases


def variant_cases(seeds):
    """Early wild fights under candidate rules: wild health multiplier and per-level stat step."""
    cases = []
    for health, step in [(1, .02), (.8, .02), (.7, .02)]:
        for lead in STARTERS:
            for lv, wild, wl in [(1, 'sentret', 2), (1, 'mareep', 2), (1, 'mareep', 3),
                                 (1, 'pichu', 3), (2, 'pichu', 4), (2, 'meowth', 3)]:
                mates = [] if lv < 3 else ['sentret'] if lv < 5 else ['sentret', 'mareep']
                cases.append(dict(name=f'h{health} s{step} {lead}{lv}-{wild}{wl}', seeds=seeds,
                                  level_step=step,
                                  parties=[team(lead, lv, mates, max(1, lv-1)),
                                           [unit(mon(wild, wl), health)]]))
    return cases


def run_battles(seeds=6, only='', variants=False):
    wanted = [w for w in only.split(',') if w] or ['']
    cases = [c for c in (variant_cases(seeds) if variants else battle_cases(seeds))
             if any(w in c['name'] for w in wanted)]
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = Path(tmp)/'cases.json', Path(tmp)/'out.json'
        src.write_text(json.dumps(cases))
        subprocess.run(['godot', '--headless', '--path', str(PROJECT), '-s',
                        'adventure/tools/balance_probe.gd', '--', str(src), str(dst)], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return json.loads(dst.read_text())


def main():
    print('## 升级节奏（只打当地野生，单场最多升一级）')
    for key, trail in xp_table():
        print(key, ' '.join(f'Lv{lv}@{w}胜' for lv, w in trail))
    print('\n## 捕获率 [碾压低3级, 碾压低5级]（无准备/潜行+绕背）  [打趴后 同级, 打趴后 野生高1级]')
    for rank, row in enumerate(catch_table()):
        print('稀有度', rank, ' '.join(f'{a}%/{b}%' for a, b in row))
    if '--battles' in sys.argv:
        only = next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--only=')), '')
        seeds = int(next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--seeds=')), 6))
        print('\n## 遭遇胜率（双方战术 AI）')
        results = run_battles(seeds, only, '--variants' in sys.argv)
        if '--variants' in sys.argv:
            groups = {}
            for r in results:
                key = r['name'].split(' ')[0]+' '+r['name'].split(' ')[1]
                g = groups.setdefault(key, [0, 0])
                g[0] += r['wins']
                g[1] += r['games']
            for key, (w, n) in groups.items():
                print(f'{key}: 野战胜率 {w/n:.0%} ({w}/{n})')
        spots = {}
        for r in results:
            parts = r['name'].split(' ')
            if parts[0] in ('elite', 'boss', 'gym', 'legend', 'rival'):
                g = spots.setdefault(parts[1], {'solo': [0, 0], 'coop': [0, 0]})[parts[3]]
                g[0] += r['wins']
                g[1] += r['games']
        for k, g in spots.items():
            solo, coop = g['solo'], g['coop']
            print(f"{k:<10} 单人 {solo[0]/max(1, solo[1]):.0%}"
                  + (f"  合作 {coop[0]/coop[1]:.0%}" if coop[1] else ''))
        for r in results:
            print(f"{r['name']:<44} {r['wins']}/{r['games']}  平局{r['draws']}  {r['mean_time']:.0f}s  剩余体力{r['hp_left']:.0%} {r['issue']}")


if __name__ == '__main__':
    main()
