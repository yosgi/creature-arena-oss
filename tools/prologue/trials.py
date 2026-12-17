"""One referee and one authoritative outcome, even when two browsers are playing."""
from bridge import Match
from growth import REQUIREMENTS
from field_data import unit,ROOT
from encounter import member


# Health multiplier for the featured opponent of each challenge kind.
# A spot may override it with 'power'; balance_report.py --battles checks the result.
POWER={'boss':2.3,'gym':1.35,'legend':1.9,'elite':3.0}


def opponent(form,level):
    return dict(member(ROOT[form],level,-1),form=form,rank=5)


def ally_unit(spot):
    """合作战里对手方的第二席。默认与地点同级、1.4 倍生命；地点可用 ally_level / ally_power 改（如枫桥的阿麦）。"""
    return unit(opponent(spot.get('ally','eevee'),spot.get('ally_level',spot['level'])),spot.get('ally_power',1.4))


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


class Trial:
    def __init__(self,field,host,spot,team):
        self.site=spot
        self.host=host
        self.duel=spot['kind']=='duel'
        self.coop=not self.duel and team
        self.seats=[host,1-host] if team else [host]
        # 第四章的伙伴自愿战（starter_only）：只有初始伙伴出战，就是伙伴册第 0 只。队伍本身不改。
        self.slots={i:[0] if spot.get('starter_only') else active_slots(field,i) for i in self.seats}
        parties=[[unit(self.member(field,i,n)) for n in self.slots[i]] for i in self.seats]
        if self.duel:
            self.foe=field.books[1-host][self.slots[1-host][0]]
        else:
            self.foe=opponent(spot['form'],spot['level'])
            power=spot.get('power',POWER[spot['kind']])
            if field.helped(spot['id']):power*=.75
            opponents=[unit(self.foe,power)]
            for form in spot.get('bench',[]):
                opponents.append(unit(opponent(form,spot.get('bench_level',spot['level']))))
            parties.append(opponents)
            if team:
                parties.append([ally_unit(spot)])
        self.game=Match([],field.solo or not team,opponents=['coop'] if self.coop else [],
                        gates=[],retry_balls=0)
        set_parties(self.game,parties)
        if not self.duel:
            if spot.get('terrain') and not field.helped(spot['id']):
                self.game.spec['terrain']=spot['terrain']
            if spot['kind'] in ('boss','legend'):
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
        return dict(kind='wildFight',trial=self.site['name'],key=self.foe['form'],
                    duel=self.duel,phase=self.game.phase,coop=self.coop,ending=self.outcome)

    def act(self,i,action,value):
        if self.outcome or self.retreated is not None or self.game.winner:return
        if action=='retreat':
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
