"""One referee and one authoritative outcome, even when two browsers are playing."""
from battle.bridge import Match
from creatures.growth import REQUIREMENTS
from creatures.field_data import unit,ROOT
from battle.formation import rating
from battle.encounter import member


# Health multiplier for the featured opponent of each challenge kind.
# A spot may override it with 'power'; balance_report.py --battles checks the result.
POWER={'boss':2.3,'gym':1.35,'legend':1.9,'elite':3.0,'gym_staff':1.0}

# 合作挑战（两名训练家，含单人时的 AI 同伴、好友掉线时的 AI 代打）：对面只有一只首领。
# 不再有后备、不再有第二席帮手（玩家反馈：两人打首领时场上伙伴太多、太乱），改成把首领本身加强：
# - 生命：把原来合作时对面的整队折算进首领一只身上。预算 = 首领倍率（power，念过碑文等 ×0.75 之后）
#   + 每只后备记 1 + 原来第二席帮手的倍率（ally_power，缺省 1.4），再乘 COOP_HEALTH。地点可用 coop_health 换掉 COOP_HEALTH。
# - 攻击：场上从两三只对手变成一只，输出跟不上两名训练家，攻击 ×COOP_STRENGTH（地点可用 coop_strength 单独调）。
# 数值由 balance_report.py --battles 校准，合作胜率与单人落在同一档（约 45%–70%）。
COOP_HEALTH=1.5
COOP_STRENGTH=1.3
ALLY_POWER=1.4
# 各地点的 coop_health（代替 COOP_HEALTH）。单只首领对两支队伍时胜负很陡：同一个倍率下有的地点全输、有的全赢，
# 所以逐个地点按 balance_report.py --battles 的网格结果取到合作胜率约五到七成的位置（见提交说明里的数据）。
COOP_TUNING={
    'bay':1.4,'school':1.1,'bridge':1.45,'north_bird':2.0,'village':1.8,'road':0.9,'tide':1.55,'wind':1.7,
    'raikou':1.9,'entei':1.5,'suicune':1.35,'mew':1.55,'ho-oh':1.6,'maple':0.55,'sandstone':2.2,'deepwood':3.7,
    'stele':2.2,'elderheart':1.85,'fog_gym':1.95,'clocktower':2.5,'fog_swarm':1.75,'canyon_gym':1.2,'no07':2.35,
    'thundrel':1.95,'tower_owl':8.0,'switchyard':5.5,'hound':2.6,'tide_rematch':1.55,'wind_rematch':1.4,
}


# 馆主战的场地规则（scripts/battle/gym_rules.gd）：涨潮、换风、抢便当。只有这几场有，别的对战一律没有。
GYM_RULES={'tide':'tide','tide_rematch':'tide','wind':'wind','wind_rematch':'wind','maple':'bento'}
# 对面也是两个人一起上的道馆：第二席的伙伴、等级，以及两只各分到多少生命预算和攻击倍率。
# 枫桥的双胞胎一人一只（阿穗的炽枫鹿、阿麦的枫铃鼠），互相喂便当；数值由 balance_report.py --only=maple 校准。
TWINS={'maple':dict(form='mapleling',level=12,health=(.32,.32),strength=(1.0,1.0))}


def coop_budget(spot,power):
    """合作时首领的生命倍率预算（未乘 COOP_HEALTH）：首领自己 + 后备 + 原来的第二席帮手。"""
    return power+len(spot.get('bench',[]))+spot.get('ally_power',ALLY_POWER)


def opponent(form,level):
    return dict(member(ROOT[form],level,-1),form=form,rank=5)


def boss_unit(spot,power,coop):
    """首领这一只。合作时按 COOP_HEALTH / COOP_STRENGTH 加强（只加在首领身上，单人不变）。"""
    foe=opponent(spot['form'],spot['level'])
    if not coop:
        return unit(foe,power)
    health=coop_budget(spot,power)*spot.get('coop_health',COOP_TUNING.get(spot.get('id'),COOP_HEALTH))
    return dict(unit(foe,health),strength=spot.get('coop_strength',COOP_STRENGTH))


def opposing_side(spot,power,coop):
    """对手方的整队。单人：首领 + 地点的后备（bench）。合作：只有加强过的首领一只。"""
    out=[boss_unit(spot,power,coop)]
    if not coop:
        for form in spot.get('bench',[]):
            out.append(unit(opponent(form,spot.get('bench_level',spot['level']))))
    return out


def opposing_teams(spot,power,coop):
    """对手方的所有席位：平时只有一席；双胞胎道馆合作时一人一席、各出一只。"""
    twin=TWINS.get(spot.get('id')) if coop else None
    if not twin:
        return [opposing_side(spot,power,coop)]
    budget=coop_budget(spot,power)
    return [[dict(unit(opponent(form,level),budget*twin['health'][n]),strength=twin['strength'][n])]
            for n,(form,level) in enumerate(((spot['form'],spot['level']),(twin['form'],twin['level'])))]


def set_parties(game,parties):
    game.spec['parties']=parties
    game.spec['picks']=[[m['family'] for m in team] for team in parties[:2]]
    game.spec['opponents']=[[m['family'] for m in team] for team in parties[2:]]
    game.spec['gates']=[list(REQUIREMENTS) for _ in parties]


# Like the arena, a battle uses three: the lead and the next two in the party order.
# The rest of the six travel along but sit out, so choosing who goes first matters.
BATTLE_SIZE=3


def active_slots(field,i):
    first=field.players[i]['slot']
    return ([first]+[n for n in field.party[i] if n!=first])[:BATTLE_SIZE]


def difficulty(field, i, form, level, *, health=1, strength=1, site=None, coop=False, ally=False):
    """Estimate matchup danger using the active three, type matchups, and opponent health."""
    slots = [0] if site and site.get('starter_only') else active_slots(field, i)
    teams = [field.books[i][n] for n in slots]
    lead = teams[0]['form']
    if ally:
        # 单人模式的 AI 同伴会一起打这场野外对战。
        teams += [field.books[1-i][n] for n in active_slots(field, 1-i)]
    foes = [(form, level, health)]
    if site:
        power = site.get('power', POWER[site['kind']])
        if field.helped(site['id']):
            power *= .75
        if coop:
            teams += [field.books[1-i][n] for n in active_slots(field, 1-i)]
            health = coop_budget(site, power) * site.get('coop_health', COOP_TUNING.get(site['id'], COOP_HEALTH))
            strength = site.get('coop_strength', COOP_STRENGTH)
            foes = [(form, level, health)]
            twin = TWINS.get(site['id'])
            if twin:
                budget = coop_budget(site, power)
                strength = max(twin['strength'])
                foes = [(form, level, budget*twin['health'][0]), (twin['form'], twin['level'], budget*twin['health'][1])]
        else:
            foes = [(form, level, power)] + [(m, site.get('bench_level', level), 1) for m in site.get('bench', [])]
    own = sum(rating(mon, form) * (1 if n == 0 else .55) for n, mon in enumerate(teams))
    enemy = sum(rating(dict(form=m, level=lv), lead) * hp ** .5 * strength ** .5 for m, lv, hp in foes)
    ratio = enemy / max(own, .01)
    return 'weak' if ratio < .72 else 'strong' if ratio > 1.18 else 'medium'


class Trial:
    def __init__(self,field,host,spot,team):
        self.site=spot
        self.locked_gym = spot['kind']=='gym'
        self.host=host
        self.duel=spot['kind']=='duel'
        self.coop=not self.duel and team
        self.seats=[host,1-host] if team else [host]
        # 第四章的伙伴自愿战（starter_only）：只有初始伙伴出战，就是伙伴册第 0 只。队伍本身不改。
        self.slots={i:[0] if spot.get('starter_only') else active_slots(field,i) for i in self.seats}
        parties=[[unit(self.member(field,i,n)) for n in self.slots[i]] for i in self.seats]
        if self.duel:
            self.foe=field.books[1-host][self.slots[1-host][0]]
            # 受邀方面对的是发起方的首发（只给过场画面用；结算仍按 foe）。
            self.challenger=field.books[host][self.slots[host][0]]
        else:
            self.foe=opponent(spot['form'],spot['level'])
            power=spot.get('power',POWER[spot['kind']])
            if field.helped(spot['id']):power*=.75
            # 合作时对面只有这一只首领（2v1），不再加后备和第二席帮手；双胞胎道馆例外，两人各出一只（2v2）。
            parties.extend(opposing_teams(spot,power,self.coop))
        self.game=Match([],field.solo or not team,opponents=['coop'] if self.coop else [],
                        gates=[])
        set_parties(self.game,parties)
        if self.coop:
            # 两名训练家已经互相支援：不发伙伴牌，场上每人只有一只主战（换人照常）。
            self.game.spec['partner_cards']=False
        if spot['id'] in GYM_RULES:
            self.game.spec['gym']=GYM_RULES[spot['id']]
        if spot.get('stand'):
            # 剧情战：打不倒对面，撑到援军来一起把它逼退（scripts/battle/story_stand.gd）。援军不进任何人的队伍。
            form,level=spot['stand']
            self.game.spec['stand']=unit(opponent(form,level))
        if not self.duel:
            if spot.get('terrain') and not field.helped(spot['id']):
                self.game.spec['terrain']=spot['terrain']
            if spot['kind'] in ('boss','legend') and not spot.get('stand'):
                self.game.spec['phase']=spot['terrain']
                # 第三章碑王：念过碑文（helped）以后，半血阶段换成 calm 的场地（neutral = 晴天，不再起沙暴）。
                if spot.get('calm') and field.helped(spot['id']):
                    self.game.spec['phase']=spot['calm']
        self.game.meta['count']=2
        self.loading=0
        self.outcome=None
        self.retreated=None
        self.used={i:{self.slots[i][0]} for i in self.seats}

    def member(self,field,i,n):
        """出战的那一只。第四章伙伴自愿战（starter_only）在单人模式里由 AI 劲敌坐第二席：
        它的初始伙伴这一场至少和玩家的初始伙伴同级（只改这场的副本，不动它存下来的伙伴册）。"""
        mon=field.books[i][n]
        if self.site.get('starter_only') and field.solo and i!=self.host:
            level=max(mon['level'],field.books[self.host][0]['level'])
            if level!=mon['level']:mon=dict(mon,level=level)
        return mon

    def meta(self,i):
        m=self.game.meta.copy()
        if i!=self.host:
            m.update(loaded=m['loaded'][::-1],mounted=m['mounted'][::-1])
        return m

    def scene(self,i):
        foe=self.challenger if self.duel and i!=self.host else self.foe
        return dict(kind='wildFight',trial=self.site['name'],key=foe['form'],
                    duel=self.duel,phase=self.game.phase,coop=self.coop,ending=self.outcome,canRetreat=not self.locked_gym)

    def act(self,i,action,value):
        if self.outcome or self.retreated is not None or self.game.winner:return
        if action=='retreat' and not self.locked_gym:
            self.retreated=i
        elif action in ('card','load','mount'):
            self.game.action(self.seats.index(i),action,value)

    async def tick(self,rng):
        if self.retreated is not None:
            return 'retreat'
        if not all(self.game.meta['mounted']):
            self.loading+=.075
            if self.loading>90:return 'error'
        else:self.loading=0
        await self.game.tick()
        for j,i in enumerate(self.seats):
            frame=self.game.frame(j)
            if frame:
                uid=frame['state']['active'].get(frame['side'])
                if uid:self.used[i].add(self.slots[i][frame['state']['units'][uid]['slot']])
        if self.game.winner:
            self.outcome=self.game.winner
            return self.outcome
