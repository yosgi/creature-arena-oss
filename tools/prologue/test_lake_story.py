import unittest

from journey import SPOTS
from lake_story import AFTERMATH, FIRST, ISLAND, LAKE, LAPRAS, LEGEND, NET, RESCUE, RIDE_TIME, SHORE
from regions import GATES, LAKE_ISLAND, LAKE_SHORE, Z, center, route
from session import Adventure
from test_coop_boss import referee
from encounter import member


class Starfall(unittest.TestCase):
    def setUp(self):
        game = Adventure()
        game.open_picker()
        game.choose(0,[0])
        game.choose(1,[1])
        self.f = game.field
        for i in (0,1):
            self.f.act(i,'dismiss',None)

    def open(self, i, key):
        f=self.f
        s=SPOTS[key]
        f.players[i].update(region=LAKE,pos=center(s['x'],s['y']))
        f.act(i,'site',key)
        return f.actions(i)

    def select(self, i, command):
        f=self.f
        point=f.actions(i)
        self.assertIn(command,dict(point['buttons']))
        f.act(i,'resolve',[point['ticket'],command])

    def test_reward_rarity_categories(self):
        from field_data import partner_rarity
        self.assertEqual([partner_rarity('meowth',n) for n in (0,3,5)],
                         ['normal','rare','very-rare'])
        self.assertEqual(partner_rarity('suicune',5),'legendary')
        self.assertEqual(partner_rarity('mew',5),'mythical')

    def test_first_wave_is_authoritative_and_defeats_the_roster(self):
        f=self.f
        ranch=Z('ranch')
        f.players[0].update(region=ranch)
        from ranch_story import FRAUD
        f.flags[FRAUD]='rescued'
        f.cross(0,next(g for g in GATES[ranch] if g['to']==LAKE))
        self.assertEqual(FIRST,f.actions(0)['id'])
        for _ in range(2):
            f.add_mon(0,member('lapras',7,LAKE))
        self.select(0,'accept')
        trial=f.fights[0]
        frames=referee(trial.game.spec,8)
        self.assertEqual('B',frames[-1]['winner'])
        f.finish_trial(trial,'B')
        f.close_result(0)
        self.assertEqual(AFTERMATH,f.actions(0)['id'])
        self.assertNotIn('胜利',f.seen[0].values())
        self.assertEqual(30,f.life.coins[0])
        self.assertEqual(NET,self.open(1,NET)['id'])

    def test_rescue_crossing_and_normal_rematch(self):
        f=self.f
        f.flags[FIRST]='first defeat'
        self.open(0,NET)
        self.select(0,'fight')
        f.finish_trial(f.fights[0],'B')
        self.assertNotIn(NET,f.flags)
        f.close_result(0)
        self.open(1,NET)
        self.select(1,'fight')
        f.finish_trial(f.fights[1],'A')
        f.close_result(1)
        self.assertEqual(RESCUE,f.actions(1)['id'])
        self.select(1,'join')
        self.assertEqual(1,sum(m['form']=='lapras' for m in f.books[1]))
        self.assertNotIn(NET,[s['id'] for s in f.spots_for(0,LAKE)])
        self.assertFalse(route(center(*LAKE_SHORE),center(*LAKE_ISLAND),LAKE,True))
        f.sky='晴'
        for i in (0,1):
            self.assertNotIn('join',dict(self.open(i,SHORE)['buttons']))
            self.assertEqual(int(i==1),sum(m.get('bond')==LAPRAS for m in f.books[i]))
        self.assertEqual('bond',f.bonded(1,len(f.books[1])-1))
        f.sky='阵雨'
        self.open(0,SHORE)
        self.select(0,'ride')
        self.assertEqual(center(*LAKE_SHORE),f.players[0]['pos'])
        self.assertTrue(f.lake_view(LAKE)['lakeRides'][0])
        f.tick(RIDE_TIME+.1)
        self.assertEqual(center(*LAKE_ISLAND),f.players[0]['pos'])
        # Reloading uses unstick; the island is a valid destination with a return ferry.
        f.unstick()
        self.assertEqual(center(*LAKE_ISLAND),f.players[0]['pos'])
        f.sky='阵雨'
        self.open(0,LEGEND)
        self.select(0,'fight')
        trial=f.fights[0]
        self.assertNotIn('scripted_defeat',trial.game.spec)
        f.finish_trial(trial,'A')
        f.close_result(0)
        self.open(0,LEGEND)
        self.select(0,'befriend')
        self.assertEqual(9,f.life.bags[0]['balls'])
        self.assertTrue(any(m['form']=='suicune' for m in f.books[0]))
        self.assertEqual('legendary', f.gains[0][-1])
        self.assertIsNotNone(f.nearest(0,LEGEND))
        self.assertIsNotNone(f.nearest(1,LEGEND))
        f.seen[1][LEGEND]='胜利'
        for i in (0,1):
            self.assertNotIn('befriend',dict(self.open(i,LEGEND)['buttons']))
            self.assertEqual(int(i==0),sum(m['form']=='suicune' for m in f.books[i]))
        self.open(0,ISLAND)
        self.select(0,'ride')
        f.tick(RIDE_TIME+.1)
        self.assertEqual(center(*LAKE_SHORE),f.players[0]['pos'])

    def test_suicune_appears_in_rain_and_remains_visible_after_shared_capture(self):
        f=self.f
        f.flags[FIRST]='first defeat'
        f.flags[NET]='rescued'
        f.flags[LAPRAS]='passage open'
        p=SPOTS[LEGEND]
        for player in f.players:
            player.update(region=LAKE,pos=center(p['x'],p['y']))
        f.sky='晴'
        self.assertFalse(any(s['id']==LEGEND for s in f.locations(LAKE)))
        f.act(0,'site',LEGEND)
        self.assertIsNone(f.panel[0])
        f.begin_trial(0,LEGEND,False)
        self.assertIsNone(f.fights[0])
        for weather in ('小雨','阵雨','雷雨'):
            f.sky=weather
            self.assertIsNotNone(f.nearest(0,LEGEND))
            self.assertIsNotNone(f.nearest(1,LEGEND))
        f.seen[0][LEGEND]='胜利'
        panel=self.open(0,LEGEND)
        ticket=panel['ticket']
        f.sky='晴'
        # A stale invitation cannot consume a ball even before the next tick.
        f.act(0,'resolve',[ticket,'befriend'])
        self.assertEqual(10,f.life.bags[0]['balls'])
        f.tick_lake()
        self.assertIsNone(f.panel[0])
        self.assertIsNone(f.nearest(0,LEGEND))
        f.sky='小雨'
        self.assertIsNotNone(f.nearest(0,LEGEND))
        self.open(0,LEGEND)
        self.select(0,'befriend')
        self.assertEqual(9,f.life.bags[0]['balls'])
        self.assertIsNotNone(f.nearest(0,LEGEND))
        self.assertIsNotNone(f.nearest(1,LEGEND))
        self.assertNotIn('befriend',dict(self.open(1,LEGEND)['buttons']))
        f.sky='阴'
        self.assertIsNone(f.nearest(1,LEGEND))
        f.sky='阵雨'
        self.assertIsNotNone(f.nearest(0,LEGEND))
        self.assertIsNotNone(f.nearest(1,LEGEND))
        self.assertNotIn('befriend',dict(self.open(0,LEGEND)['buttons']))
        # The return ferry remains available regardless of weather.
        f.sky='晴'
        self.assertIsNotNone(f.nearest(0,ISLAND))

    def test_rain_waits_for_the_players_until_suicune_joins(self):
        """救下拉普拉斯后路就开、湖区就下雨；水君可打可不打，雨等它加入才停。"""
        f=self.f
        north=Z('red_rock_valley')
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        f.flags.update({'ranch_fraud':'done',FIRST:'met'})
        f.tick(.05)
        self.assertEqual('晴',f.sky)
        self.assertEqual(NET,f.goal(0)['id'])
        f.flags.update({NET:'free','spring':'clear',LAPRAS:'joined'})
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        self.assertNotIn(f.goal(0)['id'],(SHORE,LEGEND))
        self.assertIn('ride',dict(self.open(0,SHORE)['buttons']))
        self.assertIn(north,f.story_regions())
        # 都离开湖区就恢复平常的天气，回来又下。
        for p in f.players:p.update(region=Z('ranch'),pos=center(32,24))
        f.tick(.05)
        self.assertEqual('晴',f.sky)
        f.players[1].update(region=LAKE,pos=center(*LAKE_SHORE))
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        f.players[0].update(region=LAKE,pos=center(SPOTS[LEGEND]['x'],SPOTS[LEGEND]['y']))
        self.open(0,LEGEND)
        self.select(0,'fight')
        f.finish_trial(f.fights[0],'A')
        self.assertIn('邀请它',f.notices[0][1]+f.notices[1][1])
        f.close_result(0)
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        self.assertIn(north,f.story_regions())
        self.open(0,LEGEND)
        self.select(0,'befriend')
        f.tick(.05)
        self.assertEqual('晴',f.sky)

    def test_suicune_waits_while_the_players_fetch_a_ball(self):
        f=self.f
        f.flags.update({'ranch_fraud':'done',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        f.seen[0][LEGEND]='胜利'                      # 已经打赢，没球，还没加入
        for p in f.players:p.update(region=Z('ranch'),pos=center(32,24))
        f.tick(.05)
        self.assertEqual('晴',f.sky)
        f.players[0].update(region=LAKE,pos=center(*LAKE_SHORE))
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        self.open(0,LEGEND)
        self.select(0,'befriend')
        f.tick(.05)
        self.assertEqual('晴',f.sky)

    def test_signposts_lead_from_the_lake_to_chapter_one(self):
        """救下拉普拉斯以后手记一直有下一步，先是城外雾林，指的每个出入口都开着，一路能走到第一章。"""
        from journey import STEPS
        f=self.f
        f.tide_story.update(active=True,accepted=True,met=True,heard=True,choice=['keep','keep'])
        f.flags.update({'ranch_fraud':'done','road':'clear',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        for row in f.seen:row.update(tide='胜利',wind='胜利')
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        order=[]
        for _ in range(30):
            goal=f.view(0)['goal']
            self.assertIsNotNone(goal,order)
            z=f.players[0]['region']
            if goal['id']=='lost_pup' and goal['z']==z:break
            if goal['id']=='fog_enter' and goal['z']==z:
                # 城外雾林的故事（test_fog_story）有了结局，回到星落湖接着往下走。
                order.append('fog')
                f.flags.update(fog_started='1',fog_thinned='1',fog_end='straight')
                for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
                continue
            if goal['z']==z:
                key=next(k for k,steps in STEPS.items() if goal['id'] in steps)
                order.append(key)
                f.flags[key]='done'
                continue
            gate=GATES[z][goal['via']]
            self.assertTrue(f.gate_open(z,gate['to']),(z,goal))
            for p in f.players:p.update(region=z,pos=center(gate['x'],gate['y']))
            f.now+=5
            f.cross(0,gate)
            self.assertEqual(gate['to'],f.players[0]['region'])
        else:self.fail(order)
        self.assertEqual(['fog','bay','village','school','bridge'],order)

    def test_goal_points_at_suicune_once_on_the_island(self):
        f=self.f
        f.flags.update({'ranch_fraud':'done',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        f.players[0].update(region=LAKE,pos=center(*LAKE_ISLAND))
        f.players[1].update(region=LAKE,pos=center(*LAKE_SHORE))
        self.assertEqual(LEGEND,f.goal(0)['id'])
        self.assertNotIn(f.goal(1)['id'],(SHORE,LEGEND))

    def test_rescuing_lapras_opens_the_roads_without_suicune(self):
        """水君是神兽，不挡主线：打退黑衣人就能走，邀不邀请拉普拉斯、见不见水君都行。"""
        f=self.f
        f.tide_story['active']=True
        f.flags.update({'ranch_fraud':'done',FIRST:'met'})
        ways=[Z(k) for k in ('red_rock_valley','fog_woods','shipwreck_bay')]
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        self.assertFalse(any(f.gate_open(LAKE,z) for z in ways))
        self.assertEqual(NET,f.goal(0)['id'])
        self.open(0,NET)
        self.select(0,'fight')
        f.finish_trial(f.fights[0],'A')
        self.assertIn('都开放了',f.notices[0][1])
        self.assertIn('都开放了',f.notices[1][1])
        self.assertTrue(all(f.gate_open(LAKE,z) for z in ways))
        self.assertFalse(f.lake_cleared())
        # 还没邀请拉普拉斯时，路牌先指它；之后就指下一段主线。
        self.assertEqual(SHORE,f.goal(0)['id'])
        f.close_result(0)
        self.select(0,'join')
        self.assertNotIn(f.goal(0)['id'],(FIRST,NET,SHORE,LEGEND))
        f.cross(0,next(g for g in GATES[LAKE] if g['to']==ways[0]))
        self.assertEqual(ways[0],f.players[0]['region'])
        # 走远以后，更外面的路也照样露出来。
        self.assertTrue(f.gate_open(ways[0],Z('moonview_cave')))

    def test_suicune_visibility_after_reload(self):
        from tempfile import TemporaryDirectory
        from test_saves import room, restored
        with TemporaryDirectory() as folder:
            r=room(folder)
            f=r.game.field
            f.flags[FIRST]='first defeat'
            f.flags[NET]='rescued'
            f.flags[LAPRAS]='passage open'
            f.seen[0][LEGEND]='胜利'
            f.seen[0]['caught:'+LEGEND]=True
            f.add_mon(0,dict(member(LEGEND,10,LAKE),bond=LEGEND),source='throw')
            r.save()
            back=restored(r.path).game.field
            back.sky='阵雨'
            for i in (0,1):
                self.assertTrue(any(s['id']==LEGEND for s in back.spots_for(i,LAKE)))
            self.assertTrue(back.shared_story_claimed(LEGEND))
            back.sky='晴'
            self.assertFalse(any(s['id']==LEGEND for s in back.spots_for(1,LAKE)))

    def test_rain_returns_after_reload_until_suicune_joins(self):
        from tempfile import TemporaryDirectory
        from test_saves import room, restored
        with TemporaryDirectory() as folder:
            r=room(folder)
            f=r.game.field
            f.tide_story['active']=True
            f.flags.update({FIRST:'met',NET:'free',LAPRAS:'joined'})
            f.seen[0][LEGEND]='胜利'                  # 打赢后没来得及邀请就退出
            f.players[0].update(region=LAKE,pos=center(*LAKE_ISLAND))
            f.tick(.05)
            r.save()
            back=restored(r.path).game.field
            back.tick(.05)
            self.assertEqual('小雨',back.sky)
            self.assertIsNotNone(back.nearest(0,LEGEND))

    def test_legacy_lapras_ownership_survives_reload(self):
        from tempfile import TemporaryDirectory
        from test_saves import room, restored
        with TemporaryDirectory() as folder:
            r=room(folder)
            f=r.game.field
            f.flags[FIRST]='first defeat'
            f.flags[NET]='rescued'
            f.flags[LAPRAS]='拉普拉斯加入了队伍，愿意载两位训练家横渡星落湖。'
            f.add_mon(1,dict(member('lapras',7,LAKE),bond=LAPRAS),source='throw')
            f.lake_record(f.flags[LAPRAS])
            # Simulate an already reloaded old save that lost the obsolete bond.
            f.books[1][-1].pop('bond')
            r.save()
            back=restored(r.path)
            self.f=back.game.field
            self.assertTrue(self.f.story_claimed(1,LAPRAS))
            self.assertEqual(LAPRAS,self.f.books[1][-1]['bond'])
            self.assertFalse(self.f.story_claimed(0,LAPRAS))
            self.assertNotIn('join',dict(self.open(1,SHORE)['buttons']))
            self.assertNotIn('join',dict(self.open(0,SHORE)['buttons']))
            self.assertEqual(0,sum(m.get('bond')==LAPRAS for m in self.f.books[0]))
            back.save()
            self.f=restored(r.path).game.field
            for i in (0,1):
                self.assertTrue(self.f.shared_story_claimed(LAPRAS))
                self.assertNotIn('join',dict(self.open(i,SHORE)['buttons']))
                self.assertEqual(int(i==1),sum(m.get('bond')==LAPRAS for m in self.f.books[i]))

    def test_both_open_lapras_claim_only_first_receives_it(self):
        f=self.f
        f.flags[FIRST]='first defeat'
        f.flags[NET]='rescued'
        tickets=[self.open(i,SHORE)['ticket'] for i in (0,1)]
        f.act(1,'resolve',[tickets[1],'join'])
        f.act(0,'resolve',[tickets[0],'join'])
        self.assertTrue(f.shared_story_claimed(LAPRAS))
        for i in (0,1):
            self.assertEqual(int(i==1),sum(m.get('bond')==LAPRAS for m in f.books[i]))
            self.assertNotIn('join',dict(self.open(i,SHORE)['buttons']))
    def test_generic_story_boss_claim_is_shared(self):
        f=self.f
        key='school'
        tickets=[]
        for i in (0,1):
            f.seen[i][key]='胜利'
            s=SPOTS[key]
            f.players[i].update(region=s['z'],pos=center(s['x'],s['y']))
            f.act(i,'site',key)
            tickets.append(f.actions(i)['ticket'])
        f.act(0,'resolve',[tickets[0],'befriend'])
        f.act(1,'resolve',[tickets[1],'befriend'])
        for i in (0,1):
            f.act(i,'site',key)
            self.assertNotIn('befriend',dict(f.actions(i)['buttons']))
            self.assertEqual(int(i==0),sum(m.get('bond')==key for m in f.books[i]))
            self.assertEqual(9 if i==0 else 10,f.life.bags[i]['balls'])
