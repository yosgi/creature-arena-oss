from world.regions import outside, MEADOW_COLUMNS, MEADOW_ROWS, START, ROOM_POS, REGION_IDS
import math
import unittest
from collections import deque
from world.gym_plans import PLANS
from activities.gyms import OPEN
from unittest.mock import patch

from world.regions import REGION_INDEX, UPSTAIRS, ZONES
from rooms.session import Adventure
from field.wild import (Field, HOME, MAPS, SITES, POOLS, TILE, WORLD, center, cell,
                  TOWN, OUTDOORS, OUTDOOR_COMPANION_GAP, POPULATION, GATES, ROOMS,
                  clear, neighbours, route, visible)


class FieldTest(unittest.TestCase):
    def setUp(self):
        self.field = Field([dict(partner=0),dict(partner=1)],False,seed=7)
        self.a,self.b = self.field.players
        # Combat mechanics use a known low-level encounter; wild generation is tested separately.
        self.field.wild[max(self.field.wild)-1].update(key='meowth',rank=0,level=1)
        # 这些动作测试在镇中心的固定野生伙伴附近布置。
        self.a['pos'] = HOME.copy()
        self.b['pos'] = [HOME[0]+30,HOME[1]]

    def test_layout_reachable_and_complete(self):
        self.assertEqual(OUTDOORS,len(WORLD['zones']))
        self.assertEqual(len(ROOMS),len(WORLD['rooms']))
        # 所有区域的野生物种去重后共 125 种（传说伙伴不在普通野外刷新）。
        self.assertEqual(125,len(set().union(*POOLS)))
        self.assertTrue({m['key'] for m in self.field.wild.values()} <= set().union(*POOLS,{'scyther'}))
        self.assertTrue(set(WORLD['names']).issuperset(set().union(*POOLS)))
        connected={TOWN}
        todo=deque(connected)
        while todo:
            z=todo.popleft()
            self.assertGreaterEqual(len(GATES[z]),2 if z<OUTDOORS else 1)
            gym=PLANS.get(REGION_IDS[z])  # 有机关的道馆：从门口走，要走得到馆主跟前。
            reached={cell(HOME) if z<OUTDOORS else (gym['door'],gym['entry']) if gym else (5,7)}
            cells=deque(reached)
            while cells:
                for xy in neighbours(*cells.popleft()):
                    if xy not in reached and clear(center(*xy),z):
                        reached.add(xy)
                        cells.append(xy)
            for g in GATES[z]:
                self.assertIn((g['x'],g['y']),reached)
                self.assertTrue(clear(center(*g['landing']),g['to']))
                self.assertTrue(any(r['to']==z for r in GATES[g['to']]))
                if g['to'] not in connected:
                    connected.add(g['to'])
                    todo.append(g['to'])
            if z<OUTDOORS:
                self.assertEqual((64,48),(len(MAPS[z]['rows'][0]),len(MAPS[z]['rows'])))
                self.assertGreater(len(SITES[z]),ZONES[z].get('population',POPULATION))
                self.assertTrue(all(cell(q) in reached for q in SITES[z]))
                self.assertTrue(all(cell(m['pos']) in reached for m in self.field.local[z].values()))
            else:
                self.assertIn((gym['stage'][0],gym['stage'][1]+1) if gym else (5,3),reached)
        # 晨芽生物楼上几层不走门，坐电梯上去（regions.UPSTAIRS）；它们的楼梯能下到大厅。
        self.assertEqual(len(connected),len(MAPS)-len(UPSTAIRS))
        for rid,(down,landing) in UPSTAIRS.items():
            self.assertEqual([REGION_INDEX[down]],[g['to'] for g in GATES[REGION_INDEX[rid]]])
            self.assertIn(REGION_INDEX[down],connected)
            self.assertTrue(clear(center(*landing),REGION_INDEX[down]))

    def test_opening_maps_use_approved_wild_pools(self):
        from world.regions import Z
        from creatures.field_data import partner_rarity, WEIGHTS
        expected = {
            'tide_town': 'meowth psyduck marill pichu seel eevee ditto',
            'windmill_meadow': 'ponyta nidoran-m hoppip swablu torchic jolteon snorlax',
            'ranch': 'mareep igglybuff sentret togepi kangaskhan ralts espeon',
        }
        self.assertEqual([73, 22, 5], [sum(WEIGHTS[:3]), sum(WEIGHTS[3:5]), sum(WEIGHTS[5:])])
        f = self.field
        f.sky = '小雨'
        for region, pool in expected.items():
            z = Z(region)
            pool = pool.split()
            self.assertEqual(pool, POOLS[z])
            self.assertTrue({m['key'] for m in f.local[z].values()} <= set(pool))
            for _ in range(100):
                m = f.spawn(z, SITES[z][0])
                self.assertIn(m['key'], pool)
                f.take(m)
            for m in f.local[z].values():
                self.assertEqual(pool.index(m['key']), m['rank'])
                self.assertEqual(('normal', 'rare', 'very-rare')[(m['rank'] >= 3) + (m['rank'] >= 5)],
                                 partner_rarity(m['key'], m['rank']))
                lo, hi = ZONES[z]['wild']
                self.assertTrue(lo <= m['level'] <= hi)

    def test_shared_daily_population(self):
        from activities.life import HOUR
        from world.regions import Z, REGION_IDS
        f = Field([dict(partner=0),dict(partner=1)], False, seed=7)
        z = Z('ranch')
        self.assertNotEqual(set(POOLS[z]), {m['key'] for m in f.local[z].values()})
        f.players[0].update(region=z,pos=list(SITES[z][0]))
        f.players[1].update(region=z,pos=list(SITES[z][0]))
        initial = set(f.local[z])
        f.take(f.local[z][next(iter(initial))])
        remaining = set(f.local[z])
        f.now += 40
        f.view(0)
        f.view(1)
        self.assertEqual(remaining, set(f.local[z]))
        f.life.offset += 24*HOUR
        f.view(0)
        fresh = set(f.local[z])
        self.assertEqual(POPULATION,len(fresh))
        self.assertFalse(initial & fresh)
        self.assertEqual(f.life.day(f.now),f.wild_days[REGION_IDS[z]])
        f.view(1)
        f.players[0]['region'] = TOWN
        f.view(0)
        f.players[0]['region'] = z
        f.view(0)
        self.assertEqual(fresh, set(f.local[z]))

    def use(self,seat,value):
        self.field.act(seat,'interact',value)
        for _ in range(400):
            self.field.tick(.075)
            if not self.field.walk_to[seat]: break
        self.assertIsNone(self.field.walk_to[seat])

    def test_roundtrip_and_independent_rooms(self):
        from field.journey import GYM_STAFF
        f=self.field
        f.seen[0].update({key:'胜利' for key in GYM_STAFF})
        f.flags.update({OPEN+plan['leader']:'x' for plan in PLANS.values()})  # 机关都打通了，从屋子中间也走得出去。
        f.flags.update(school='1',school_end='stay',village='散去幻境',bay='已救出')  # 剧情走完：旧校舍、村子和沉船底舱都进得去。
        for z,gates in enumerate(GATES):
            if outside(z) in f.roadworks:continue
            for n,gate in enumerate(gates):
                gym=PLANS.get(REGION_IDS[z])
                self.a.update(region=z,pos=HOME.copy() if z<OUTDOORS else center(gym['stage'][0],gym['stage'][1]+1) if gym else center(5,7))
                self.use(0,n)
                if f.under_works(z,gate['to']):  # 前面还在修路：过不去，走近了有说明。
                    self.assertEqual(self.a['region'],z)
                    self.assertIn('修路',f.notices[0][1])
                    continue
                self.assertEqual(self.a['region'],gate['to'],gate)
                self.assertEqual(self.a['pos'],center(*gate['landing']))
                self.assertEqual(self.b['region'],TOWN)
                if gate['kind']=='door':
                    self.assertEqual([],f.view(0)['wild'])
                    self.use(0,'inspect')
                    self.assertIn(gate['to'],f.view(0)['finds'])
                    self.use(0,0)
                    self.assertEqual(self.a['region'],z)
        shut=[r for r in ROOMS if r[0] in f.roadworks]
        self.assertEqual(len(f.finds[0]),len(ROOMS)-len(UPSTAIRS)-len(shut))
        self.assertFalse(f.finds[1])

    def test_cross_region_targets_and_harvest(self):
        f=self.field
        # 摇树不再给树果，只会惊动附近的野生伙伴；同一棵树 45 秒内只能摇一次。
        self.use(0,[29,28])
        self.assertNotIn('special',f.life.bags[0])
        self.assertTrue(f.notices[0])
        self.use(1,[29,28])
        self.assertEqual(f.notices[1][1],'刚刚找过了')
        self.a['pos']=HOME.copy()
        ident=max(f.wild)
        f.wild[ident].update(pos=center(32,23))
        self.use(0,2)
        self.assertEqual(self.a['region'],5)
        self.assertEqual(f.view(0)['events'],[None,None])
        f.wild[ident]['pos']=self.a['pos'].copy()
        for action in ['throw','challenge','approach']:
            f.act(0,action,ident)
        self.assertIn(ident,f.wild)
        self.assertIsNone(f.fights[0])
        self.assertIsNone(f.tracking[0])
        self.assertTrue(all(m[0]!=ident for m in f.view(0)['wild']))
        with patch.object(f,'wander') as spy:
            for _ in range(3):f.tick(.075)
            self.assertTrue(spy.called)
            self.assertEqual({call.args[0]['region'] for call in spy.call_args_list},{5,TOWN})

    def test_solo_crossing_and_cancellation(self):
        f=self.field
        f.solo=True
        f.act(0,'interact',0)
        f.act(0,'axis',[0,0])
        self.assertIsNone(f.walk_to[0])
        for v in [True,9999,[],{},None,[-1,2],['3','4'],'inspect']:
            f.act(0,'interact',v)
            self.assertIsNone(f.walk_to[0])
        self.use(0,0)
        self.assertEqual(self.a['region'],8)
        self.assertEqual(self.b['region'],8)
        gap=math.dist(self.a['pos'],self.b['pos'])
        self.assertGreaterEqual(gap,TILE)
        self.assertLessEqual(gap,OUTDOOR_COMPANION_GAP)

    def test_throw_exclusive_and_respawn(self):
        f=self.field
        ident=max(f.wild)-1
        # 同级不能直接投；带头伙伴高 3 级（等级碾压）才行。
        f.act(1,'throw',ident)
        self.assertEqual(len(f.books[1]),1)
        self.assertEqual(f.life.bags[1]['balls'],10)
        f.books[1][0]['level']=4
        rate=f.chance(1,f.wild[ident])
        self.assertGreater(rate,0)
        with patch.object(f.rng,'randrange',return_value=rate-1):
            f.act(1,'throw',ident)
        f.act(0,'throw',ident)
        self.assertEqual([1,2],list(map(len,f.books)))
        self.assertEqual([b['balls'] for b in f.life.bags],[10,9])
        self.assertNotIn(ident,f.wild)
        f.act(1,'lead',1)
        self.assertEqual(self.b['lead'],'meowth')
        self.assertEqual(self.b['partner'],1)
        for _ in range(480):
            f.tick(.075)
        self.assertEqual(len(f.wild),sum(ZONES[z].get('population',POPULATION) for z in range(OUTDOORS))+2)
        self.assertNotIn(ident,f.wild)
        self.assertNotEqual(f.view(1)['book'],f.view(0)['book'])

    def test_obstacles_distance_and_untrusted_actions(self):
        f=self.field
        _,x,y,*_ = ROOMS[ROOM_POS['room.lab']]
        self.assertFalse(visible(center(x,y+1),center(x,y-3)))
        self.assertFalse(route(HOME,center(x,y)))
        self.assertFalse(route(HOME,center(26,18)))  # garden fence
        self.assertTrue(route(HOME,center(25,18)))
        for a in ['throw','feed','lead','move','axis','approach']:
            for val in (1,True,-1,99999,None,'0',{},[1,{}],[1e20,0],[0,float('nan')]):
                f.act(0,a,val)
        f.tick(.075)
        self.assertEqual(self.a['pos'],HOME)
        self.assertEqual(self.a['slot'],0)
        self.assertEqual(len(f.books[0]),1)
        self.assertEqual(f.events,[None,None])

    def test_sneak_throw_and_escape(self):
        f=self.field
        ident=max(f.wild)-1
        m=f.wild[ident]
        for book in f.books:book[0]['level']=4
        # 喵喵 34 + 碾压 15 = 49（在 64 像素内，不扣距离）；潜行生效后 +14。
        self.assertEqual(f.chance(0,m),49)
        f.act(0,'sneak',None)
        self.assertEqual(f.chance(0,m),49)
        f.tick(.61)
        self.assertEqual(f.chance(0,m),63)
        with patch.object(f.rng,'randrange',return_value=99):
            f.act(0,'throw',ident)
        self.assertEqual('escaped',f.events[0][1])
        self.assertEqual(f.life.bags[0]['balls'],9)
        self.assertIn(ident,f.wild)
        self.assertEqual(len(f.books[0]),1)
        pos=m['pos'].copy()
        for _ in range(9):
            f.tick(.075)
        self.assertGreater(math.dist(m['pos'],pos),10)
        self.a['pos']=self.b['pos']=pos
        f.now+=2
        self.assertEqual(f.capture(0,m).reason,'警觉')
        self.assertGreater(f.chance(1,m),0)
        with patch.object(f.rng,'randrange',return_value=0) as roll:
            f.act(0,'throw',ident)
            roll.assert_not_called()
        f.act(0,'challenge',ident)
        self.assertIsNotNone(f.fights[0])
        f.finish(0,'retreat')
        self.assertEqual(f.capture(0,m).reason,'警觉')

    def test_empty_bag_and_victory_refill(self):
        f=self.field
        f.life.bags[0]['balls']=0
        f.life.coins[0]=0
        ident=max(f.wild)-1
        with patch.object(f.rng,'randrange',return_value=0) as roll:
            f.act(0,'throw',ident)
            roll.assert_not_called()
        f.act(0,'challenge',ident)
        f.finish(0,'loss')
        self.assertEqual(f.life.bags[0]['balls'],0)
        f.act(0,'ok',None)
        f.act(0,'challenge',ident)
        f.finish(0,'victory')
        self.assertEqual(f.results[0]['refill'],1)
        self.assertEqual(f.results[0]['coins'],3)
        self.assertEqual(f.life.bags[0]['balls'],1)
        self.assertEqual(f.life.bags[1]['balls'],10)

    def test_crush_and_level_limits(self):
        f=self.field
        m=f.wild[max(f.wild)-1]
        ident=m['id']
        f.act(0,'sneak',None)
        f.tick(.65)
        # 同级、高 1 级、高 2 级都不算碾压，只能对战。
        for level in (1,2,3):
            f.books[0][0]['level']=level
            self.assertEqual(f.capture(0,m).reason,'先对战')
            self.assertEqual(f.chance(0,m),0)
        with patch.object(f.rng,'randrange',return_value=0) as roll:
            f.act(0,'throw',ident)
            roll.assert_not_called()
        self.assertEqual(f.life.bags[0]['balls'],10)
        # 34 + 碾压 15 + 潜行 14 = 63；绕背 +8；碾压每多 1 级 +3，最多 +30；总上限 85。
        f.books[0][0]['level']=4
        self.assertEqual(f.chance(0,m),63)
        m['face']=7
        self.assertEqual(f.chance(0,m),71)
        f.books[0][0]['level']=6
        self.assertEqual(f.chance(0,m),77)
        f.books[0][0]['level']=10
        self.assertEqual(f.chance(0,m),85)
        m['rank']=5
        self.assertEqual(f.capture(0,m).reason,'稀有')
        self.assertEqual(f.chance(0,m),0)

    def test_wild_health_scales_with_actual_battle_team(self):
        from battle.encounter import member
        from battle.trials import difficulty
        f=self.field
        ident=max(f.wild)-1
        m=f.wild[ident]
        for key in ('pichu','sentret','mareep'):
            f.add_mon(0,member(key,3,TOWN))
        # 一只伙伴 1–2 级时对手只有五成半体力（刚出门），长到 3 级回到平常的数。
        for size,level,health in [(1,1,.55),(1,2,.55),(1,3,.75),(2,3,.90),(3,3,1.0),(4,3,1.0)]:
            with self.subTest(size=size,level=level):
                f.party[0]=list(range(size))
                f.books[0][0]['level']=level
                grade=next(w[18] for w in f.view(0)['wild'] if w[0]==ident)
                self.assertEqual(difficulty(f,0,m['key'],m['level'],health=health),grade)
                f.act(0,'challenge',ident)
                try:
                    fight=f.fights[0]
                    self.assertEqual(min(size,3),len(fight.slots))
                    self.assertEqual(health,fight.game.spec['parties'][1][0]['health'])
                    self.assertEqual(health,fight.game.spec['field'][1]['health'])
                finally:
                    if f.fights[0]:f.finish(0,'retreat')

    def test_victory_knocks_down_then_throw(self):
        f=self.field
        ident=max(f.wild)-1
        m=f.wild[ident]
        f.act(0,'challenge',ident)
        self.assertNotIn(ident,f.wild)
        f.finish(0,'victory')
        self.assertEqual(f.results[0]['down'],20)
        self.assertEqual(f.view(1)['wild'][[w[0] for w in f.view(1)['wild']].index(ident)][8],20)
        coins=f.life.coins[0]
        # 好友看到的倒计时封顶 20 秒；掉线清结算也会开始倒计时。
        f.offline[0]=True
        self.a['moving']=True
        f.tick(.075)
        f.offline[0]=False
        self.assertIsNone(f.results[0])
        self.assertLessEqual(m['down']-f.now,20)
        # 赢了以后它趴在原地，不会马上刷新。
        self.assertIn(ident,f.wild)
        self.assertFalse(f.respawn)
        info=f.capture(0,m)
        self.assertTrue(info.down)
        self.assertEqual(info.reason,'')
        self.assertEqual(info.rate,79)  # 尾立 34 + 趴下 45
        # 好友不能投，也不能对战；赢家也不能再打一次。
        self.assertEqual(f.capture(1,m).reason,'好友击倒的')
        f.act(1,'throw',ident)
        f.act(1,'challenge',ident)
        f.act(0,'challenge',ident)
        self.assertEqual([None,None],f.fights)
        self.assertEqual(f.life.bags[1]['balls'],10)
        # 趴着不动。
        pos=m['pos'].copy()
        m['next']=0
        for _ in range(10):f.tick(.075)
        self.assertEqual(m['pos'],pos)
        # 挣脱了还趴在原地，再投一次收服；收服时不重复给金币。
        with patch.object(f.rng,'randrange',return_value=99):
            f.act(0,'throw',ident)
        self.assertEqual(f.events[0][1],'escaped')
        self.assertIn(ident,f.wild)
        self.assertEqual(f.capture(0,m).reason,'')
        f.now+=1.3
        with patch.object(f.rng,'randrange',return_value=0):
            f.act(0,'throw',ident)
        self.assertEqual(f.events[0][1],'caught')
        self.assertEqual(len(f.books[0]),2)
        # 奖励弹窗用：新物种、等级、伙伴册总数（2 = 第一次自己收服）。
        self.assertTrue(f.events[0][10])
        self.assertEqual(f.events[0][11],m['level'])
        self.assertEqual(f.events[0][13],2)
        self.assertEqual(f.life.coins[0],coins)
        self.assertEqual(f.life.bags[0]['balls'],8)
        self.assertNotIn(ident,f.wild)
        self.assertFalse(f.respawn)

    def test_knocked_down_gets_up_and_leaves(self):
        f=self.field
        ident=max(f.wild)-1
        f.act(0,'challenge',ident)
        f.finish(0,'victory')
        # 结算画面开着时不倒计时（最多 DOWN_HOLD 秒），点「继续探索」后才开始 20 秒。
        f.now+=30
        self.a['moving']=True
        f.tick(.075)
        self.assertIn(ident,f.wild)
        f.act(0,'ok',None)
        self.assertAlmostEqual(f.wild[ident]['down']-f.now,20)
        f.now+=20.1
        self.a['moving']=True
        f.tick(.075)
        self.assertNotIn(ident,f.wild)
        self.assertFalse(f.respawn)
        self.assertIn('跑进了草丛',f.notices[0][1])
        self.assertFalse(f.downed)

    def test_aggressive_charges_and_engages(self):
        # 好斗的野生伙伴：先亮感叹号，再冲过来，贴身就开战；城镇里不会。
        f=self.field
        f.solo=True
        for town in (True,False):
            z=TOWN if town else 5
            m=next(iter(f.local[z].values()))
            m.update(key='mankey',level=1,rank=0,temper_state={},next=0,until=0,down=0)
            self.a.update(region=z,pos=[m['pos'][0]+70,m['pos'][1]],sneak=False,moving=True)
            m['home']=m['pos'].copy()
            f.grace[0]=f.cooldown[0]=0
            if not visible(m['pos'],self.a['pos'],z):
                self.skipTest('spawn has no line of sight')
            emotes=set()
            for _ in range(80):
                f.tick(.075)
                row=[w for w in f.view(0).get('wild',[]) if w[0]==m['id']]
                if row:emotes.add(row[0][16])
                if f.fights[0]:break
            if town:
                self.assertIsNone(f.fights[0])
                self.assertNotIn(3,emotes)
            else:
                self.assertIn(3,emotes)
                self.assertIsNotNone(f.fights[0])
                self.assertIn('扑了过来',f.notices[0][1])
                f.finish(0,'retreat')
                self.assertGreater(f.grace[0],f.now)

    def test_busy_states_block_aggression(self):
        # 调查面板、屏息等待、邀请中都算忙；战后保护从关掉结算页算起。
        f=self.field
        for attr in ('panel','lurk'):
            getattr(f,attr)[0]=('x',1)
            self.assertTrue(f.busy(0))
            getattr(f,attr)[0]=None
        self.assertFalse(f.busy(0))
        ident=max(f.wild)-1
        f.act(0,'challenge',ident)
        f.finish(0,'victory')
        f.now+=30
        f.act(0,'ok',None)
        self.assertGreater(f.grace[0],f.now+9)

    def test_weather_holds_five_to_ten_minutes(self):
        f=self.field
        seen=[]
        for sec in range(0,2700,30):
            f.life.offset=160+sec-f.now
            f.start_weather()
            seen.append(f.sky)
        runs,last=[],None
        for s in seen:
            if s!=last:runs.append(0);last=s
            runs[-1]+=30
        self.assertTrue(all(300<=r<=600 for r in runs[1:-1]),runs)

    def test_spawns_spread_evenly(self):
        # 每片野外的出生点之间至少隔开一段距离，不会挤成一团（最远点采样，不靠运气；30 多个种子见 test_spread）。
        from field.spacing import spread
        from random import Random
        f=self.field
        for z in range(OUTDOORS):
            homes=[m['home'] for m in f.local[z].values()]
            self.assertGreaterEqual(len(homes),ZONES[z].get('population',POPULATION))
            gaps=[min(math.dist(a,b) for b in homes if b is not a) for a in homes]
            self.assertGreater(min(gaps),40,z)
        for seed in range(32):
            rng=Random(seed)
            for z in range(OUTDOORS):
                homes=spread(z,ZONES[z].get('population',POPULATION),rng)
                self.assertGreater(min(math.dist(a,b) for i,a in enumerate(homes) for b in homes[i+1:]),2*TILE,(seed,z))

    def test_range_and_solo_companion(self):
        f=self.field
        m=f.wild[max(f.wild)-1]
        m.update(pos=center(32,21),face=0)
        f.act(0,'sneak',None)
        f.tick(.65)
        self.assertEqual(f.capture(0,m).quiet,0)
        m.update(pos=center(32,18))
        self.assertIsNone(f.capture(0,m))
        f.solo=True
        shy=f.wild[max(f.wild)]
        # 固定物种：散步的快慢随物种走，不看随机刷到了谁。
        shy.update(key='meowth',next=0)
        self.b['pos']=shy['pos'].copy()
        f.tick(.25)
        self.assertLess(math.hypot(*shy['velocity']),20)

    def test_approach_stops_at_throw_range(self):
        f=self.field
        m=f.wild[max(f.wild)]
        m.update(pos=center(32,18),next=10,key='pidgey',rank=1)   # 固定物种，不看随机刷到了谁
        f.act(0,'approach',m['id'])
        for _ in range(25):
            f.tick(.075)
        self.assertTrue(48<math.dist(self.a['pos'],m['pos'])<63)
        self.assertEqual(f.capture(0,m).reason,'先对战')
        self.assertFalse(self.a['moving'])

    def test_adventure_entry_and_isolation(self):
        a=Adventure()
        a.start_solo(a.revision,dict(name='小安',look=0))
        self.assertEqual('pick',a.kind)
        a.choose(0,[3])
        self.assertEqual('field',a.kind)
        self.assertEqual(len(a.view(0)['scene']['book']),1)
        self.assertEqual(a.players[0]['pos'],START)
        self.assertEqual(a.players[1]['pos'],[START[0]+OUTDOOR_COMPANION_GAP,START[1]])
        self.assertTrue(all(clear(p['pos'], TOWN) for p in a.players))
        self.assertTrue(route(START, HOME, TOWN, travel=True))
        self.assertFalse(any(x in MEADOW_COLUMNS and y in MEADOW_ROWS
                             for x,y in (cell(m['home']) for m in a.field.local[TOWN].values())))
        a.act(0,dict(action='sneak',rev=a.revision-1))
        self.assertFalse(a.players[0]['sneak'])
        a.act(0,dict(action='move',value=center(32,18),rev=a.revision))
        for _ in range(100):
            a.tick(.075)
        distance=math.dist(a.players[0]['pos'],a.players[1]['pos'])
        self.assertGreaterEqual(distance,OUTDOOR_COMPANION_GAP-TILE/2)
        self.assertLessEqual(distance,OUTDOOR_COMPANION_GAP+TILE)
        self.assertLess(a.players[0]['pos'][1],HOME[1]-5*TILE)


if __name__=='__main__':
    unittest.main()
