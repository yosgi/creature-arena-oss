import unittest

from battle.encounter import member
from reading import read_all
from rooms.session import Adventure
from stories.lake import (
    AFTERMATH, DRAGON, FAREWELL, FIRST, ISLAND, LAKE, LAPRAS, LEGEND, NET, RESCUE,
    CLEAR, RIDE_TIME, SHORE,
)
from world.places import SPOTS
from world.regions import GATES, LAKE_ISLAND, LAKE_SHORE, Z, center, clear, route

import lake_steps
from stories.lake_data import DRAGON_SPOT, DRAGON_SPOTS
from stories.lake_stage import AFTER, ASKED, CAME, GIVEN_UP, HEARD, HOME, POCKET, SEEN, SWUM
from test_coop_boss import referee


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
        if key==FIRST:f.flags[SEEN]='1'  # these tests begin when it stands there
        if key==NET:f.flags.setdefault(CAME,'out')
        f.players[i].update(region=LAKE,pos=center(s['x'],s['y']))
        f.act(i,'site',key)
        return f.actions(i)

    def select(self, i, command):
        f=self.f
        point=f.actions(i)
        self.assertIn(command,dict(point['buttons']))
        f.act(i,'resolve',[point['ticket'],command])

    def test_reward_rarity_categories(self):
        from creatures.field_data import partner_rarity
        self.assertEqual([partner_rarity('meowth',n) for n in (0,3,5)],
                         ['normal','rare','very-rare'])
        self.assertEqual(partner_rarity('suicune',5),'legendary')
        self.assertEqual(partner_rarity('mew',5),'mythical')

    def test_first_fight_always_ends_with_suicune_driven_off(self):
        f=self.f
        ranch=Z('ranch')
        f.players[0].update(region=ranch)
        from stories.ranch import FRAUD
        f.flags[FRAUD]='rescued'
        f.seen[1]['wind']='胜利'
        f.cross(0,next(g for g in GATES[ranch] if g['to']==LAKE))
        # They see the lake first; Suicune comes when they are out on the boardwalk.
        self.assertIsNone(f.panel[0])
        self.assertEqual(FIRST,lake_steps.meet(f)['id'])
        for _ in range(2):
            f.add_mon(0,member('lapras',7,LAKE))
        self.select(0,'accept')
        trial=f.fights[0]
        # The friend is elsewhere: hold out alone at first. Even without playing cards it always
        # reaches "drive it back together".
        self.assertEqual([0],trial.seats)
        self.assertNotIn('phase',trial.game.spec)
        frames=referee(trial.game.spec,1200,assist=(False,False))
        states=[r['packets'][0]['state'] for r in frames]
        self.assertEqual('A',frames[-1]['winner'])
        self.assertEqual('driven_off',states[-1]['end_reason'])
        self.assertTrue(40<=len(frames)*.075<=80,len(frames)*.075)
        phases=[]
        for s in states:
            if s['story']['phase'] not in phases:phases.append(s['story']['phase'])
        self.assertEqual(['hold','call','helper','leave'],phases)
        def standing(s):
            units={u['id']:u for u in (s['units'].values() if isinstance(s['units'],dict) else s['units'])}
            return sum(units[k]['hp']>0 for k in s['teams']['player'])
        self.assertTrue(all(standing(s)>=1 for s in states))
        # Ampharos only helps: it is in neither the team of this seat nor the book.
        self.assertNotIn('player_story',states[-1]['teams']['player'])
        kinds=[e.get('phase') for r in frames for e in r['packets'][0]['events'] if e['type']=='story_beat']
        self.assertGreaterEqual(kinds.count('mend'),1)
        books,xp=[len(b) for b in f.books],[m['xp'] for m in f.books[0]]
        f.finish_trial(trial,'A')
        result=f.results[0]
        self.assertEqual(('repelled','水君 · 击退',0,[]),(result['result'],result['trial'],result['coins'],result['growth']))
        f.close_result(0)
        # First they see Ampharos come and Suicune go.
        self.assertIsNone(f.panel[0])
        lake_steps.wait(f,lambda:f.panel[0])
        self.assertEqual(AFTERMATH,f.actions(0)['id'])
        self.assertNotIn('胜利',f.seen[0].values())
        self.assertEqual(30,f.life.coins[0])
        self.assertEqual((books,xp),([len(b) for b in f.books],[m['xp'] for m in f.books[0]]))
        self.assertFalse(any(m['form']=='ampharos' for b in f.books for m in b))
        self.assertIn('电龙',f.flags[FIRST])
        self.assertFalse(any('落败' in line or '击败了我们' in line for line in f.log[0]))
        self.assertIsNone(f.nearest(0,FIRST))
        self.assertEqual(NET,self.open(1,NET)['id'])

    def test_ampharos_stays_for_the_talk_and_then_goes_home(self):
        f=self.f
        lamp=SPOTS['lamplight']
        def at_home():return any(s['id']=='lamplight' for s in f.locations(lamp['z']))
        def at_lake():return any(s['id']==DRAGON for s in f.locations(LAKE))
        for at in DRAGON_SPOTS.items():
            for q in at:self.assertTrue(clear(center(*q),LAKE))
        for photo in (False,True):
            for flag in (FIRST,*AFTER,HEARD):f.flags.pop(flag,None)
            for row in f.seen:
                for key in [k for k in row if k.startswith('once:')]:row.pop(key)
            if photo:f.flags['tide_photo']='灯塔下的合照'
            self.open(0,FIRST)
            self.select(0,'accept')
            self.assertEqual((True,False),(at_home(),at_lake()))
            f.finish_trial(f.fights[0],'A')
            f.close_result(0)
            lake_steps.wait(f,lambda:f.panel[0])
            self.assertEqual(AFTERMATH,f.actions(0)['id'])
            self.assertEqual((False,True),(at_home(),at_lake()))
            f.act(0,'dismiss',None)
            lake_steps.wait(f,lambda:f.panel[0])  # it has come a step closer
            self.assertEqual(POCKET,f.actions(0)['id'])
            text=''.join(line['text'] for line in f.actions(0)['dialogue'])
            self.assertEqual(photo,'合照' in text)
            self.assertNotIn(FAREWELL[1][1],text)  # that comes while Ampharos walks home
            # The other player looks at Ampharos now: there is something to see and no error.
            f.players[1].update(region=LAKE,pos=center(*DRAGON_SPOT))
            f.act(1,'site',DRAGON)
            self.assertEqual('电龙',f.actions(1)['title'])
            f.act(1,'dismiss',None)
            f.players[1].update(region=Z('ranch'))
            f.act(0,'dismiss',None)
            lake_steps.wait(f,lambda:HEARD in f.flags and f.panel[0])
            self.assertFalse(at_home())  # nobody sees it vanish
            self.assertFalse(at_lake())  # and nobody holds it up
            self.assertTrue(f.lake_walks)
            self.assertIn(FAREWELL[0][1],''.join(line['text'] for line in f.actions(0)['dialogue']))
            f.act(0,'dismiss',None)
            f.players[0].update(pos=center(8,24))
            lake_steps.wait(f,lambda:HOME in f.flags)
            self.assertEqual((True,False),(at_home(),at_lake()))

    def test_both_trainers_at_the_lake_fight_together(self):
        f=self.f
        self.open(1,FIRST)
        self.open(0,FIRST)
        self.select(0,'accept')
        # The friend beside is asked first, nobody is pulled into a battle.
        self.assertEqual([None,None],f.fights)
        f.act(1,'reply',[f.invite['ticket'],True])
        trial=f.fights[0]
        self.assertIs(trial,f.fights[1])
        self.assertEqual([0,1],sorted(trial.seats))
        self.assertIsNone(f.panel[1])
        self.assertEqual(3,len(trial.game.spec['parties']))
        f.finish_trial(trial,'A')
        # It begins for both when the second of them has closed the result, and they read it together.
        f.close_result(0)
        self.assertEqual([None,None],f.panel)
        f.close_result(1)
        lake_steps.wait(f,lambda:all(f.point_of(i) for i in (0,1)))
        for i in (0,1):
            self.assertEqual(AFTERMATH,f.point_of(i)['id'])
        f.act(0,'dismiss',None)
        f.tick(.075)
        self.assertEqual(AFTERMATH,f.point_of(1)['id'])  # the friend may finish reading
        f.act(1,'dismiss',None)
        self.assertEqual([None,None],f.panel)
        self.assertEqual(1,sum(FIRST==k for k in f.flags))

    def test_a_broken_connection_leaves_the_first_fight_open(self):
        f=self.f
        self.open(0,FIRST)
        self.select(0,'accept')
        f.finish_trial(f.fights[0],'error')
        f.close_result(0)
        self.assertNotIn(FIRST,f.flags)
        self.assertIn('accept',dict(self.open(0,FIRST)['buttons']))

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
        self.assertEqual(GIVEN_UP,f.actions(1)['id'])
        self.assertNotIn(NET,f.flags)  # she is still tied up
        f.players[0].update(region=Z('ranch'))
        lake_steps.untie(f,1)
        lake_steps.wait(f,lambda:SWUM in f.flags or lake_steps.close(f))
        self.assertEqual(RESCUE,f.actions(1)['id'])
        self.select(1,'join')
        self.assertEqual(1,sum(m['form']=='lapras' for m in f.books[1]))
        self.assertNotIn(NET,[s['id'] for s in f.spots_for(0,LAKE)])
        self.assertFalse(route(center(*LAKE_SHORE),center(*LAKE_ISLAND),LAKE,True))
        # It travels with the team now, so it no longer waits at the boardwalk.
        f.panel=[None,None]  # the welcome is read: until then she lies there
        for i in (0,1):
            self.assertFalse({SHORE,ISLAND}&{s['id'] for s in f.spots_for(i,LAKE)})
            self.assertEqual(1,sum(m.get('bond')==LAPRAS for m in f.books[i]))
        self.assertEqual('bond',f.bonded(1,len(f.books[1])-1))
        f.sky='阵雨'
        f.panel=[None,None]
        for i in (0,1):f.players[i].update(region=LAKE,pos=center(*LAKE_ISLAND))
        # Reloading uses unstick; the island is a valid place.
        f.unstick()
        self.assertEqual(center(*LAKE_ISLAND),f.players[0]['pos'])
        f.sky='阵雨'
        self.open(0,LEGEND)
        self.select(0,'fight')
        trial=f.fights[0]
        self.assertNotIn('stand',trial.game.spec)
        self.assertEqual('water',trial.game.spec['phase'])
        f.finish_trial(trial,'A')
        f.close_result(0)
        self.open(0,LEGEND)
        self.select(0,'befriend')
        self.assertEqual(9,f.life.bags[0]['balls'])
        self.assertTrue(any(m['form']=='suicune' for m in f.books[0]))
        f.now+=9  # the cards of Lapras are read by now
        f.tick_cards()
        self.assertEqual(['legendary']*2, [g[-2] for g in f.gains])
        for i in (0,1):
            self.assertIsNone(f.nearest(i,LEGEND))  # it goes with them, so the island is empty
            self.assertEqual(1,sum(m['form']=='suicune' for m in f.books[i]))

    def test_suicune_waits_on_its_island_until_it_joins(self):
        f=self.f
        f.flags[FIRST]='first defeat'
        f.flags[NET]='rescued'
        f.flags[LAPRAS]='passage open'
        p=SPOTS[LEGEND]
        for player in f.players:
            player.update(region=LAKE,pos=center(p['x'],p['y']))
        for weather in ('晴','阴'):
            f.sky=weather
            self.assertTrue(any(s['id']==LEGEND for s in f.locations(LAKE)),'one comes to an empty island')
        for weather in ('小雨','阵雨','雷雨'):
            f.sky=weather
            self.assertIsNotNone(f.nearest(0,LEGEND))
            self.assertIsNotNone(f.nearest(1,LEGEND))
        f.seen[0][LEGEND]='胜利'
        self.open(0,LEGEND)
        self.select(0,'befriend')
        self.assertEqual(9,f.life.bags[0]['balls'])
        for weather in ('阵雨','阴','晴'):
            f.sky=weather
            for i in (0,1):self.assertIsNone(f.nearest(i,LEGEND),weather)

    def test_rain_waits_for_the_players_until_suicune_joins(self):
        """Once Lapras is saved the road is open and it rains at the lake. Fighting Suicune is
        optional, and the rain lasts until it joins.
        """
        f=self.f
        woods=Z('fog_woods')
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        f.flags.update({'ranch_fraud':'done',FIRST:'met',HOME:'1',HEARD:'1'})
        f.tick(.05)
        self.assertEqual('晴',f.sky)
        self.assertEqual(NET,f.goal(0)['id'])
        f.flags.update({NET:'free','spring':'clear',LAPRAS:'joined',SWUM:'1',ASKED:'1'})
        f.tick(.05)
        self.assertEqual('晴',f.sky,'no time to look at the lake on a clear day')
        f.lake_dry-=CLEAR
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        self.assertNotIn(f.goal(0)['id'],(SHORE,LEGEND))
        self.assertIn(woods,f.story_regions())
        # With nobody at the lake the normal weather returns, and it rains again on coming back.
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
        self.assertIn(woods,f.story_regions())
        self.open(0,LEGEND)
        self.select(0,'befriend')
        f.tick(.05)
        self.assertEqual('晴',f.sky)

    def test_rainbow_only_points_the_way_once(self):
        """The rainbow at the boardwalk shows the way to the island the first time: none without
        rain, none after the first visit, and it waits while a talk is open.
        """
        f=self.f
        bow=lambda:f.lake_view(LAKE)['lakeBow']
        f.flags.update({'ranch_fraud':'done',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        self.assertFalse(bow())
        f.lake_dry=f.now-CLEAR
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        self.assertTrue(bow())
        f.tide_open(0,'lake_welcome')
        self.assertEqual('wait',bow())
        f.panel=[None,None]
        f.players[0].update(pos=center(*LAKE_ISLAND))
        f.tick_lake()
        self.assertFalse(bow())

    def test_the_story_rain_falls_only_near_the_island(self):
        """The rain of Suicune only falls near the ferry and the island: it stops on leaving, and
        walking along the edge does not switch it on and off.
        """
        f=self.f
        f.flags.update({'ranch_fraud':'done',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        def sky(x,y):
            for p in f.players:p.update(region=LAKE,pos=center(x,y))
            f.tick(.05)
            return f.sky
        # From the west to the dock, a step back, and on to where the two brothers fish; then the island itself.
        f.lake_dry=f.now-CLEAR
        way=((11,23),(27,22),(32,21),(33,23),(38,22),(33,23),(34,15),(28,13),(43,22))
        self.assertEqual(['晴','晴','小雨','小雨','晴','晴','小雨','小雨','晴'],[sky(*at) for at in way])

    def test_rainbow_fades_after_a_few_seconds(self):
        import json,subprocess
        from pathlib import Path
        url=(Path(__file__).parents[1]/'web/life.js').as_uri()
        out=subprocess.run(['node','--input-type=module','-e','const {dockBowAlpha:a}=await import(%s);' % json.dumps(url)+'''
          const r=[a(false,1)];for(let t=1;t<=60;t+=.5)r.push(a(true,t))
          const again=[];for(let t=200;t<204;t+=.5)again.push(a(true,t))
          console.log(JSON.stringify({r,again}))'''],capture_output=True,text=True,timeout=30)
        self.assertEqual('',out.stderr)
        r=json.loads(out.stdout)
        self.assertEqual(0,r['r'][0])  # not before coming close
        self.assertEqual(1,max(r['r']))
        self.assertLess(sum(v>0 for v in r['r'])*.5,13)  # about ten seconds in all
        self.assertEqual({0},set(r['r'][30:]))  # standing still does not bring it back
        self.assertEqual(1,max(r['again']))  # coming back much later shows the way once more

    def test_suicune_waits_while_the_players_fetch_a_ball(self):
        f=self.f
        f.flags.update({'ranch_fraud':'done',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        f.seen[0][LEGEND]='胜利'  # won, without a ball, not joined yet
        for p in f.players:p.update(region=Z('ranch'),pos=center(32,24))
        f.tick(.05)
        self.assertEqual('晴',f.sky)
        f.players[0].update(region=LAKE,pos=center(*LAKE_ISLAND))
        f.tick(.05)
        self.assertEqual('小雨',f.sky)
        self.open(0,LEGEND)
        self.select(0,'befriend')
        f.tick(.05)
        self.assertEqual('晴',f.sky)

    def test_signposts_lead_from_the_lake_to_chapter_one(self):
        """After Lapras is saved the journal always has a next step, first the misty woods. Every
        exit it points to is open, all the way to chapter one.
        """
        from world.places import STEPS
        from stories.bay_data import GIVEN
        from stories.valley import FOX as VALLEY_FOX, STORY as VALLEY_STORY, TRACK
        f=self.f
        f.tide_story.update(active=True,accepted=True,met=True,heard=True,choice=['keep','keep'],
                            departure=[True,True])  # said when they left the town, long before
        f.flags.update({'ranch_fraud':'done','road':'clear',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        for row in f.seen:row.update(tide='胜利',wind='胜利')
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        order=[]
        for _ in range(30):
            goal=f.view(0)['goal']
            self.assertIsNotNone(goal,order)
            z=f.players[0]['region']
            if goal['id'] in ('maple','stamp_desk') and goal['z']==z:break  # the town opens with its stamp card
            if goal['id']=='fog_enter' and goal['z']==z:
                # Once the story of the misty woods (test_fog_story) has ended, go back to the
                # lake and on from there.
                order.append('fog')
                f.flags.update(fog_started='1',fog_thinned='1',fog_end='straight')
                for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
                continue
            if goal['id']=='lamplight' and goal['z']==z:
                order.append('photo')  # found in the bay, brought to Ampharos
                f.flags[GIVEN]='1'
                continue
            if goal['id']==TRACK:  # no gate: the old path leads straight to the pines (test_valley_story walks it)
                self.assertTrue(f.open_track(VALLEY_FOX))
                for p in f.players:p.update(region=Z('mist_pines'),pos=center(32,30))
                continue
            if goal['z']==z:
                key='village' if goal['id'] in VALLEY_STORY else 'bay' if goal['id']=='bay_aunt' else 'bridge' if goal['id'].startswith('north_') else next(k for k,steps in STEPS.items() if goal['id'] in (k,*steps))
                order.append(key)
                f.flags[key]='散去幻境' if key=='village' else 'done'
                if key=='bay':f.flags['bay_photo']='1'
                if key=='school':f.flags['school_end']='stay'
                continue
            gate=GATES[z][goal['via']]
            self.assertTrue(f.gate_open(z,gate['to']),(z,goal))
            for p in f.players:p.update(region=z,pos=center(gate['x'],gate['y']))
            f.now+=5
            f.cross(0,gate)
            self.assertEqual(gate['to'],f.players[0]['region'])
        else:self.fail(order)
        self.assertEqual(['fog','bay','photo','village','school','bridge'],order)

    def test_goal_points_at_suicune_once_on_the_island(self):
        f=self.f
        f.flags.update({'ranch_fraud':'done',FIRST:'met',NET:'free','spring':'clear',LAPRAS:'joined'})
        f.players[0].update(region=LAKE,pos=center(*LAKE_ISLAND))
        f.players[1].update(region=LAKE,pos=center(*LAKE_SHORE))
        self.assertEqual(LEGEND,f.goal(0)['id'])
        self.assertNotIn(f.goal(1)['id'],(SHORE,LEGEND))

    def test_rescuing_lapras_opens_the_woods_without_suicune(self):
        """Suicune is a legend and never blocks the main story: driving the men in black away is
        enough, whether or not Lapras is invited or Suicune was seen.
        """
        f=self.f
        f.tide_story['active']=True
        f.flags.update({'ranch_fraud':'done',FIRST:'met'})
        woods=Z('fog_woods')
        later=[Z(k) for k in ('red_rock_valley','shipwreck_bay')]
        for p in f.players:p.update(region=LAKE,pos=center(*LAKE_SHORE))
        self.assertFalse(any(f.gate_open(LAKE,z) for z in (woods,*later)))
        self.assertEqual(NET,f.goal(0)['id'])
        self.open(0,NET)
        self.select(0,'fight')
        f.finish_trial(f.fights[0],'A')
        f.close_result(0)
        self.assertEqual(GIVEN_UP,f.actions(0)['id'])
        self.assertFalse(f.gate_open(LAKE,woods))  # first Lapras, then the road
        self.assertEqual(NET,f.goal(0)['id'])
        lake_steps.untie(f)
        self.assertTrue(f.gate_open(LAKE,woods))
        self.assertFalse(any(f.gate_open(LAKE,z) for z in later),'the bay and the valley come later')
        self.assertFalse(f.lake_cleared())
        # Before Lapras is invited the signpost points at it, afterwards at the next part of the
        # main story.
        self.assertEqual(SHORE,f.goal(0)['id'])
        lake_steps.wait(f,lambda:SWUM in f.flags or lake_steps.close(f))
        self.select(0,'join')
        self.assertNotIn(f.goal(0)['id'],(FIRST,NET,SHORE,LEGEND))
        # The friend comes over, and they hear the rest together before they go on.
        f.players[1].update(region=LAKE,pos=list(f.players[0]['pos']))
        lake_steps.wait(f,lambda:ASKED in f.flags and not any(f.panel) and not any(f.unread) or lake_steps.close(f))
        read_all(f)
        f.cross(0,next(g for g in GATES[LAKE] if g['to']==woods))
        self.assertEqual(woods,f.players[0]['region'])
        # Being there does not open the roads farther out.
        self.assertFalse(any(f.gate_open(woods,g['to']) for g in GATES[woods] if g['kind']=='gate' and g['to']!=LAKE))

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
            self.assertTrue(back.shared_story_claimed(LEGEND))
            for back.sky in ('阵雨','晴'):
                for i in (0,1):
                    self.assertFalse(any(s['id']==LEGEND for s in back.spots_for(i,LAKE)))

    def test_rain_returns_after_reload_until_suicune_joins(self):
        from tempfile import TemporaryDirectory
        from test_saves import room, restored
        with TemporaryDirectory() as folder:
            r=room(folder)
            f=r.game.field
            f.tide_story['active']=True
            f.flags.update({FIRST:'met',NET:'free',LAPRAS:'joined'})
            f.seen[0][LEGEND]='胜利'  # won, but left before inviting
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
            # It travels with both, so the other trainer receives it on loading.
            self.assertTrue(self.f.story_claimed(0,LAPRAS))
            self.assertFalse(self.f.lake_visible(SHORE))
            self.assertEqual(1,sum(m.get('bond')==LAPRAS for m in self.f.books[0]))
            back.save()
            self.f=restored(r.path).game.field
            for i in (0,1):
                self.assertTrue(self.f.shared_story_claimed(LAPRAS))
                self.assertFalse(self.f.lake_visible(SHORE))
                self.assertEqual(1,sum(m.get('bond')==LAPRAS for m in self.f.books[i]))

    def test_both_invite_lapras_and_each_receives_it_once(self):
        f=self.f
        f.flags[FIRST]='first defeat'
        f.flags[NET]='rescued'
        f.flags[SWUM]='1'
        tickets=[self.open(i,SHORE)['ticket'] for i in (0,1)]
        f.act(1,'resolve',[tickets[1],'join'])
        f.act(0,'resolve',[tickets[0],'join'])
        self.assertTrue(f.shared_story_claimed(LAPRAS))
        for i in (0,1):
            self.assertEqual(1,sum(m.get('bond')==LAPRAS for m in f.books[i]))
        self.assertTrue(f.lake_visible(SHORE))  # until both have read how she comes along
        f.panel,f.unread=[None,None],[[],[]]
        self.assertFalse(f.lake_visible(SHORE))

    def test_generic_story_boss_claim_is_shared(self):
        f=self.f
        key='stele'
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
            self.assertEqual(1,sum(m.get('bond')==key for m in f.books[i]))
            self.assertEqual(9 if i==0 else 10,f.life.bags[i]['balls'])
