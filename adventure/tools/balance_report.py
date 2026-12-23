"""Check the numbers of the adventure: pace of experience, catch rates, economy, and win rates
simulated with the real battle core.

    python3 balance_report.py            formulas only (seconds)
    python3 balance_report.py --battles  also run balance_probe.gd in Godot (minutes)
    python3 balance_report.py --battles --only=maple --seeds=24  only the twin gym
    python3 balance_report.py --battles --only=fog_swarm         only the volunteer battle
    python3 balance_report.py --comeback --seeds=12  the same battles with and without evolving
                                                     at half health (battle/comeback.py)
    python3 balance_report.py --timing --seeds=12    the same battles without timed presses, and with
                                                     players who press 0%, 50% and 90% in time
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'server'))

from creatures.growth import REQUIREMENTS, MAX_LEVEL, SPECIES, LEGEND_TIERS, level_cap, scaled_xp
from battle.encounter import curve, member
from creatures.field_data import POOLS, CATCH_BASE, CRUSH_GAP, DOWN_BONUS, LINES, unit
from stories.home_gyms import MAPLE_GYM
from world.places import GYM_STAFF, SPOTS
from battle.trials import GYM_RULES, POWER, opposing_side, opposing_teams
from field.encounters import ally_foe, wild_health
from creatures.roster import PROJECT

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
            # The south has wild levels 2 to 5, the north 5 to 8. Go where the own level fits.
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
    """For every rank: direct throws with a level advantage (3 or 5 levels lower, without
    preparation or sneaking from behind) and throws after a win (same level, or one above).
    """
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
    """Same rules as trials.Trial: alone against the boss and its reserves, together against a
    single stronger boss (2v1).
    """
    return opposing_side(s, s.get('power', POWER[s['kind']]), coop)


def teams(s, coop=False):
    """Every opposing seat, as in trials.Trial (the twins of Maple Bridge use two)."""
    return opposing_teams(s, s.get('power', POWER[s['kind']]), coop)


def battle_cases(seeds):
    cases = []
    # In the wild: the follower and one or two local partners against common species of the zone.
    for lead in STARTERS[:3]:
        for lv, wild, wl in [(1, 'sentret', 2), (2, 'mareep', 3), (3, 'pichu', 4),
                             (4, 'machop', 6), (5, 'geodude', 7), (7, 'houndour', 8)]:
            mates = [] if lv < 3 else ['sentret'] if lv < 5 else ['sentret', 'mareep']
            p = team(lead, lv, mates, max(1, lv-1))
            cases.append(dict(name=f'wild {lead}{lv} vs {wild}{wl}', seeds=seeds, wild=True,
                              parties=[p, [unit(mon(wild, wl), wild_health(len(p)))]]))
            # Together with the AI companion of solo play: her partners are one level lower and
            # equally many, and the wild partner is made stronger as in wild.ally_foe.
            pal = STARTERS[(STARTERS.index(lead)+1) % len(STARTERS)]
            cases.append(dict(name=f'wild+ally {lead}{lv} vs {wild}{wl}', seeds=seeds, wild=True,
                              partner_cards=False,
                              parties=[p, team(pal, max(1, lv-1), mates, max(1, lv-2)),
                                       [ally_foe(mon(wild, wl), len(p))]]))
    # Badge tiers of legends (legend_tiers in progression.json): run once more with the raised
    # level, and partners at the cap of that tier.
    sites = list(SPOTS.items())+list(GYM_STAFF.items())
    for k, s in SPOTS.items():
        for need, level in LEGEND_TIERS.get(k, ()):
            sites.append((f'{k}@{need}b', dict(s, level=level, cap=level_cap(need))))
        # The stele king of chapter three: after reading the steles (helped) the factor is x0.75,
        # there is no sandstorm at the start, and the half-health phase uses the calm arena.
        if s.get('calm'):
            sites.append((f'{k}+glyph',
                          dict(s, power=s.get('power', POWER[s['kind']])*.75, terrain='',
                               phase=s['calm'])))
    for k, s in sites:
        if s['kind'] not in ('elite', 'boss', 'gym', 'legend', 'gym_staff') or s.get('stand'):
            continue
        # rec: the level recommended by the place itself (gyms, elites, bosses and legends of
        # chapter three are all above 10).
        lv = s.get('rec') or min(s.get('cap', MAX_LEVEL), s['level'])
        if s.get('starter_only'):
            cases += starter_cases(k, s, lv, seeds)
            continue
        pool = POOLS[s['z']] if s['z'] < len(POOLS) else POOLS[9]
        mates = ['sentret', pool[0], pool[1]][:1 if lv < 4 else 2]  # only the first three fight
        for lead in STARTERS[:4]:
            p = team(lead, lv, mates, max(1, lv-1))
            cases.append(dict(name=f'{s["kind"]} {k} L{s["level"]} solo {lead}', seeds=seeds,
                              parties=[p, opponents(s)], terrain=s.get('terrain', ''),
                              gym=GYM_RULES.get(k, ''),
                              phase=s.get('phase', s.get('terrain', ''))
                              if s['kind'] in ('boss', 'legend') else ''))
        for a, b in (('charmander', 'squirtle'), ('bulbasaur', 'pichu')):
            p = team(a, lv, mates, max(1, lv-1))
            q = team(b, lv, mates, max(1, lv-1))
            cases.append(dict(name=f'{s["kind"]} {k} L{s["level"]} coop', seeds=seeds,
                              partner_cards=False, parties=[p, q, opponents(s, True)],
                              gym=GYM_RULES.get(k, ''), terrain=s.get('terrain', ''),
                              phase=s.get('phase', s.get('terrain', ''))
                              if s['kind'] in ('boss', 'legend') else ''))
    cases += maple_cases(seeds)
    cases += rival3_cases(seeds)
    return cases


# The third rival battle of chapter five (solo): the player has the level recommended for the
# gorge (lead Lv21, others Lv20: Sentret and the first common species of the gorge) against the
# fixed three the rival trained there (chapter5.RIVAL_TEAM, factor 1, as in Field.ch5_rival_team).
# No arena effects.
def rival3_cases(seeds):
    from stories.chapter5 import RIVAL_TEAM
    from world.regions import Z
    from battle.trials import opponent
    pool = POOLS[Z('thunder_gorge')]
    foes = [unit(opponent(form, lv)) for form, lv in RIVAL_TEAM]
    return [dict(name=f'rival rival3 L21 solo {lead}', seeds=seeds, terrain='', phase='',
                 parties=[team(lead, 21, ['sentret', pool[0]], 20), foes]) for lead in STARTERS[:4]]


# The twin gym of Maple Bridge can only be fought together, so "alone" is 2v2 too, with the AI
# rival in the second seat. The assumptions are estimates:
# - The player arrives with the Tide and Wind badges, so the cap is 13; the lead is Lv12 and the
# others Lv11 (the recommended level is that of the leader's first partner). The others are
# Sentret and the first common species of the zone, as in other encounters.
# - In solo play the rival gets the experience of a wild Lv4 for one random partner each minute
# (Expedition.tick_trip), and with a cap of 10 stops at Lv9 to 10 after an hour or two. This uses
# Lv10 for her lead and Lv9 for the others.
# - Together the second seat is the friend's team (Lv12 and Lv11). The species are the same in
# both cases and only the level of the second seat differs, because the choice of species changes
# the win rate far more than two or three levels.
# - The four first partners take the first seat in turn, with the next one as partner. Look at the
# total: a single group says little, since fire has a natural advantage here.
MAPLE_MATES = ['sentret', 'nestkeeper']
RIVAL_LEVELS = (10, 9)


def maple_cases(seeds, site=None):
    s = dict(MAPLE_GYM, id='maple', **(site or {}))
    lv = min(level_cap(2), s['level'])
    # The twin gym is always shared: one partner for each twin, 2v2, without partner cards.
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


# The volunteer battle of chapter four (starter_only, only together): both sides have just their
# first partner. The player's has the recommended level. In solo play the second seat is the first
# partner of the AI rival, raised to the same level by trials.Trial.member, so the teams are the
# same alone and together and only the AI differs.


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


def comeback_cases(seeds):
    """Every battle whose recommended lead is at most one level past an evolution, played with
    leads that are one win short of it: once as they are, once allowed to evolve at half health.
    """
    out = []
    for case in battle_cases(seeds):
        human = 2 if 'coop' in case['name'] else 1
        parties = [[dict(m) for m in p] for p in case['parties']]
        for party in parties[:human]:
            key, gate = lead_of(party[0]), None
            for n, need in enumerate(REQUIREMENTS):
                if key and need-1 <= party[0]['level'] <= need+1 and n+1 < len(LINES[key]):
                    gate = n, need
            if gate:
                n, need = gate
                health = party[0]['health']
                party[0] = unit(dict(member(key, need-1, 0), form=LINES[key][n]), health)
                new = unit(dict(member(key, need, 0), form=LINES[key][n+1]))
                party[0]['comeback'] = dict(family=new['family'], stage=new['stage'])
        if any('comeback' in m for p in parties for m in p):
            plain = [[{k: v for k, v in m.items() if k != 'comeback'} for m in p]
                     for p in parties]
            out += [dict(case, name='without '+case['name'], parties=plain),
                    dict(case, name='with '+case['name'], parties=parties)]
    return out


TIMING = (('none', None), ('0%', 0), ('50%', .5), ('90%', .9))


def timing_cases(seeds):
    """Every battle, answered by simulated players of different skill (battle/timing.py)."""
    return [dict(case, name=f"{label} {case['name']}", people=2 if 'coop' in case['name'] else 1,
                 **({} if skill is None else dict(press=skill)))
            for case in battle_cases(seeds) for label, skill in TIMING]


def timing_report(results):
    groups = {}
    # The first ultimate is compared only where every kind of player got one.
    size = len(TIMING)
    for n in range(0, len(results), size):
        four = results[n:n+size]
        if len({r['charges'] for r in four}) > 1:
            for r in four:
                r['charged'] = r['charges'] = 0
    for r in results:
        label, kind = r['name'].split(' ')[:2]
        for name in (kind.split('+')[0]+(' coop' if 'coop' in r['name'] else ''), 'all'):
            g = groups.setdefault(name, {}).setdefault(label, dict(
                games=0, wins=0, asked=0, time=0, charged=0, charges=0))
            g['time'] += r['mean_time']*r['games']
            for k in ('games', 'wins', 'asked', 'charged', 'charges'):
                g[k] += r[k]
    groups['all'] = groups.pop('all')
    print('| battles | games | '+' | '.join('win rate '+label for label, _ in TIMING)
          + ' | prompts per battle | seconds | first ultimate ready 0% / 50% / 90% |')
    print('|---|---|'+'---|'*len(TIMING)+'---|---|---|')
    for name, g in groups.items():
        n = g['0%']['games']
        ready = ' / '.join(f"{g[k]['charged']/g[k]['charges']:.0f} s" if g[k]['charges'] else '-'
                           for k in ('0%', '50%', '90%'))
        print(f'| {name} | {n} | '+' | '.join(f"{g[k]['wins']/n:.0%}" for k, _ in TIMING)
              + f" | {g['0%']['asked']/n:.1f} | {g['0%']['time']/n:.0f} | {ready} |")
    # In the order of the cases: some have the same name.
    plain, silent = ([(r['wins'], round(r['mean_time'], 6)) for r in results
                      if r['name'].startswith(label)] for label in ('none ', '0% '))
    same = plain == silent
    print('0% is', 'exactly' if same else 'NOT', 'the battle without prompts')


def lead_of(member_):
    return next((k for k in STARTERS if unit(mon(k, 1))['family'] == member_['family']), None)


def comeback_report(results):
    groups = {}
    for r in results:
        which, kind = r['name'].split(' ')[:2]
        g = groups.setdefault(kind+(' coop' if 'coop' in r['name'] else ''), {}).setdefault(
            which, dict(games=0, wins=0, evolved=0, time=0))
        g['games'] += r['games']
        g['wins'] += r['wins']
        g['evolved'] += r['evolved']
        g['time'] += r['mean_time']*r['games']
    print('| battles | games | win rate without | with | evolved in | seconds without | with |')
    print('|---|---|---|---|---|---|---|')
    total = {w: dict(games=0, wins=0, evolved=0, time=0) for w in ('without', 'with')}
    for name, g in [*groups.items(), ('all', total)]:
        a, b = g['without'], g['with']
        if g is not total:
            for w in g:
                for k in g[w]:
                    total[w][k] += g[w][k]
        n = a['games']
        print(f"| {name} | {n} | {a['wins']/n:.0%} | {b['wins']/n:.0%} | {b['evolved']/n:.0%} "
              f"| {a['time']/n:.0f} | {b['time']/n:.0f} |")


def run_battles(seeds=6, only='', variants=False, make=None):
    wanted = [w for w in only.split(',') if w] or ['']
    make = make or (variant_cases if variants else battle_cases)
    cases = [c for c in make(seeds) if any(w in c['name'] for w in wanted)]
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = Path(tmp)/'cases.json', Path(tmp)/'out.json'
        src.write_text(json.dumps(cases))
        subprocess.run(['godot', '--headless', '--path', str(PROJECT), '-s',
                        'adventure/tools/balance_probe.gd', '--', str(src), str(dst)], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return json.loads(dst.read_text())


def main():
    if '--comeback' in sys.argv or '--timing' in sys.argv:
        only = next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--only=')), '')
        seeds = int(next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--seeds=')), 6))
        if '--timing' in sys.argv:
            timing_report(run_battles(seeds, only, make=timing_cases))
        else:
            comeback_report(run_battles(seeds, only, make=comeback_cases))
        return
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
            if parts[0] in ('elite', 'boss', 'gym', 'legend', 'rival', 'gym_staff'):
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
