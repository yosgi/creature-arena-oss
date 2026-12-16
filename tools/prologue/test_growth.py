"""Battle-only progression, isolated to a single adventure."""
from collections import Counter
import unittest

from growth import describe, thresholds, experience
from rooms import Room, join, leave
from roster import PARTNERS
from session import Adventure
from story import stage, arrival, CHAPTER_ONE


def pick(game):
    game.go(stage('pick'))
    game.choose(0, [2])
    game.choose(1, [3])


class Growth(unittest.IsolatedAsyncioTestCase):
    def test_stage_thresholds_for_all_starters(self):
        for i, mon in enumerate(PARTNERS):
            for level, threshold in enumerate(thresholds(i), start=1):
                record=describe(i, threshold)
                self.assertEqual(record['level'], level)
                self.assertEqual(record['gates'][0], 5 if level < 5 else 0)
                if len(mon['stages']) == 3:
                    self.assertEqual(record['gates'][1], 10 if level < 10 else 0)
                else:
                    self.assertEqual(len(record['gates']), 1)
            self.assertEqual(describe(i,9999),describe(i,thresholds(i)[-1]))
        self.assertEqual(thresholds(0),(0,9,57,96,135,179,236,314,419,560))
        self.assertEqual(thresholds(9),(0,8,27,64,125,216,343,512,729,1000))
        self.assertEqual(thresholds(17),(0,10,33,80,156,270,428,640,911,1250))

    def test_every_opening_pair_stays_below_first_gate(self):
        for i in range(len(PARTNERS)):
            for mon in PARTNERS:
                xp=experience(mon['id'],1,1)
                self.assertIn(describe(i,xp)['level'],(1,2))
                self.assertEqual(describe(i,xp)['gates'][0],5)
        self.assertGreater(experience('mareep',4,2),experience('mareep',4,5))
        self.assertEqual(describe(17,13)['next'],33)

    async def test_full_story_growth_for_all_starter_pairs(self):
        for i in range(len(PARTNERS)):
            for j in range(len(PARTNERS)):
                g=Adventure()
                g.go(stage('pick'))
                g.choose(0,[i])
                g.choose(1,[j])
                for kind,expected in [('duel',(1,2)),('rescue',(3,)),('gym',(5,))]:
                    g.go(stage(kind))
                    self.assertTrue(all(gates[0] for gates in g.fight.spec['gates']))
                    g.fight.winner,g.fight.over='A',3.5
                    await g.advance_match()
                    for seat in (0,1):
                        result=g.view(seat)['outcome']
                        self.assertIn(result['level'],expected)
                        self.assertEqual(result['evolutions'],[0] if kind=='gym' else [])

    def test_story_never_awards_xp(self):
        g = Adventure()
        g.go(stage('pick'))
        first = g.view(0)
        g.choose(0, [2])
        self.assertFalse(first['ready'][0])
        self.assertIsNone(first['scene']['pending'])
        self.assertFalse(g.view(0)['journal'])
        g.choose(1, [3])
        self.assertEqual(list(g.view(0)['journal']), [2])
        self.assertEqual(list(g.view(1)['journal']), [3])
        for index in (arrival('light')-1, stage('signal')):
            g.go(index)
            g.go(index+1)
            self.assertEqual(g.view(0)['journal'][2], describe(2,0))
            self.assertEqual(g.view(1)['journal'][3], describe(3,0))

    async def test_no_clock_rewards_and_no_repeat_on_retry(self):
        g=Adventure()
        pick(g)
        g.go(stage('duel'))
        for t in [0,2,4,6,8,10,50,180]:
            g.fight.frames=[dict(state=dict(elapsed=t))]*2
            await g.advance_match()
            self.assertEqual(g.books[0].records[2],describe(2,0))
            self.assertEqual(g.fight.spec['gates'],[[5,10],[5,10]])
        g.fight.winner,g.fight.over='B',3.5
        await g.advance_match()
        self.assertEqual(g.view(0)['outcome'],dict(start=1,level=2,gained=13,evolutions=[]))

        async def rescue(winner):
            g.go(stage('rescue'))
            units={'b1_0':dict(hp=0),'b2_0':dict(hp=12)}
            g.fight.frames=[dict(state=dict(units=units))]*2
            g.fight.winner,g.fight.over=winner,3.5
            await g.advance_match()

        await rescue('error')
        self.assertIsNone(g.view(0)['outcome'])
        self.assertEqual(g.books[0].records[2]['xp'],13)
        await rescue('B')
        self.assertEqual(g.kind,'retry')
        self.assertEqual(g.view(0)['outcome']['gained'],20)
        await rescue('B')
        self.assertEqual(g.view(0)['outcome']['gained'],0)
        await rescue('A')
        self.assertEqual(g.view(0)['outcome']['gained'],29)
        self.assertEqual(g.books[0].records[2]['xp'],62)

    async def test_level_one_chapter_preview_does_not_skip_to_evolution(self):
        for i in range(len(PARTNERS)):
            g=Adventure()
            g.preview=True
            g.start_solo(g.revision,dict(name='林',look=2))
            g.choose(0,[i])
            g.go(stage('gym'))
            self.assertTrue(all(gate[0] == 5 for gate in g.fight.spec['gates']))
            g.fight.winner,g.fight.over='A',3.5
            await g.advance_match()
            self.assertLess(g.view(0)['outcome']['level'],5)
            self.assertEqual(g.view(0)['outcome']['evolutions'],[])

    async def test_private_results_and_confirmation(self):
        g=Adventure()
        pick(g)
        g.books[0].earn([2], 134)
        g.go(stage('duel'))
        g.fight.winner, g.fight.over = 'A', 3.5
        await g.advance_match()
        self.assertEqual(g.view(0)['outcome'],dict(start=4,level=5,gained=8,evolutions=[0]))
        self.assertEqual(g.view(1)['outcome'],dict(start=1,level=3,gained=81,evolutions=[]))
        ack=dict(action='ok',rev=g.revision)
        g.act(0,ack)
        g.act(0,ack)
        self.assertEqual(g.kind,'result')
        self.assertEqual(g.view(0)['outcome']['gained'],8)
        g.act(1,ack)
        self.assertIsNone(g.view(0)['outcome'])
        self.assertEqual(g.kind,'talk')

    async def test_single_evolution_and_max_level_retry(self):
        g=Adventure()
        g.go(stage('pick'))
        g.choose(0,[10])
        g.choose(1,[3])
        g.books[0].earn([10],999)
        g.books[1].earn([3],560)
        g.go(stage('rescue'))
        g.fight.winner, g.fight.over = 'A', 3.5
        await g.advance_match()
        self.assertEqual(g.view(0)['outcome'],dict(start=9,level=10,gained=1,evolutions=[]))
        self.assertEqual(g.view(1)['outcome'],dict(start=10,level=10,gained=0,evolutions=[]))


class Peer:
    closed = False

    async def send_json(self, msg):
        self.data = msg

    async def close(self, **kwargs):
        self.closed = True


class Resume(unittest.IsolatedAsyncioTestCase):
    async def test_new_rooms_ignore_retired_chapters(self):
        for args in [{},dict(chapter='station'),dict(chapter='maple'),dict(chapter='wild')]:
            with self.subTest(args=args):
                app=dict(rooms={}, creates=Counter(), direct=None)
                host,guest=Peer(),Peer()
                seat=await join(app,host,dict(code='',**args),'owner')
                await join(app,guest,dict(code=host.data['code'],chapter='station'),'guest')
                game=seat.room.game
                self.assertTrue(game.explore)
                self.assertFalse(game.preview or game.station_preview)
                for i in range(2):
                    game.act(i,dict(rev=game.revision,action='ok',value=dict(name='旅人',look=i)))
                self.assertEqual(game.kind,'pick')
                game.choose(0,[0])
                game.choose(1,[1])
                self.assertEqual(game.kind,'field')
                leave(seat)
                back=await join(app,Peer(),dict(**host.data,chapter='maple'),'owner')
                self.assertIs(back.room.game,game)
                self.assertEqual(back.room.game.view(0)['scene']['kind'],'field')

    def chapter_fixture(self,app,station=False):
        # Only pre-existing sessions can contain a chapter after retirement.
        room=app['rooms']['ABCDEFGH']=Room()
        room.game.preview=True
        room.game.station_preview=station
        return 'ABCDEFGH'

    async def test_station_clues_remain_private_after_reconnect(self):
        app=dict(rooms={}, creates=Counter(), direct=None)
        a,b=Peer(),Peer()
        owner=await join(app,a,dict(code=self.chapter_fixture(app,station=True)),'local')
        await join(app,b,dict(code=a.data['code'],chapter='maple'),'guest')
        g=owner.room.game
        for seat in (0,1):
            g.act(seat,dict(action='ok',rev=g.revision,value=dict(name='旅人',look=seat)))
        g.choose(0,[0])
        g.choose(1,[1])
        self.assertTrue(g.view(0)['stationStory'])
        self.assertEqual(g.record,{})
        g.go(stage('inspect'))
        g.act(0,dict(action='ok',rev=g.revision,value=1))
        leave(owner)
        back=await join(app,Peer(),dict(**a.data,chapter='maple'),'local')
        self.assertIs(back.room.game,g)
        self.assertEqual(g.view(0)['scene']['pending'],1)
        self.assertIsNone(g.view(1)['scene']['pending'])
        g.act(1,dict(action='ok',rev=g.revision,value=0))
        self.assertIn('水泡掉',g.view(0)['scene']['text'])
        self.assertNotIn('水泡掉',g.view(1)['scene']['text'])

    async def test_existing_chapter_keeps_its_original_state(self):
        app=dict(rooms={}, creates=Counter(), direct=None)
        ws=Peer()
        seat=await join(app,ws,dict(code=self.chapter_fixture(app)), 'local')
        friend=await join(app,Peer(),dict(code=ws.data['code']), 'friend')
        g=seat.room.game
        for i in range(2):
            g.act(i,dict(rev=g.revision,action='ok',value=dict(name='旅行者',look=i)))
        self.assertEqual(g.kind,'pick')
        g.choose(0,[9])
        g.choose(1,[7])
        self.assertEqual(g.index,CHAPTER_ONE)
        self.assertEqual(g.books[0].records[9]['level'],1)
        g.go(stage('ticket'))
        g.act(0,dict(rev=g.revision,action='ok',value=1))
        leave(seat)
        back=await join(app,Peer(),ws.data,'local')
        self.assertEqual(back.room.game.view(0)['scene']['pending'],1)
        self.assertIsNone(friend.room.game.view(1)['scene']['pending'])
        regular=Peer()
        main=await join(app,regular,dict(code=''),'local')
        await join(app,Peer(),dict(code=regular.data['code'],chapter='maple'),'friend')
        self.assertFalse(main.room.game.preview)

    async def test_reconnect_keeps_xp_new_room_always_resets(self):
        app = dict(rooms={}, creates=Counter(), direct=None)
        ws = Peer()
        old_client = dict(code='', profile='c'*64, level=10, xp=1000)
        seat = await join(app, ws, old_client, 'local')
        pick(seat.room.game)
        seat.room.game.books[0].earn([2], 60)
        leave(seat)
        rejoined = await join(app, Peer(), ws.data, 'local')
        self.assertEqual(rejoined.room.game.view(0)['journal'][2]['xp'], 60)
        fresh = await join(app, Peer(), old_client, 'local')
        self.assertFalse(fresh.room.game.view(0)['journal'])
        pick(fresh.room.game)
        self.assertEqual(fresh.room.game.view(0)['journal'][2], describe(2, 0))
        self.assertEqual(rejoined.room.game.view(0)['journal'][2]['xp'], 60)
