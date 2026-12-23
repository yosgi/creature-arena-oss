"""合作挑战改成「两名训练家对一只首领」，以及野外对战换人列表里出现别人伙伴的问题。

玩家反馈 1：对战时选队员的图标里，有时会出现不是自己的伙伴。
根因：野外对战（Encounter）的 spec 同时带 field（首发 + 野生）和 parties（整队），referee.gd 却按 field[i]
把首发的进化阶段和等级倍率套到整席每一只身上。首发进化过以后，后备的皮丘、鬼斯在战场里变成雷丘、耿鬼，
换人牌和伙伴牌上的头像就是玩家没收服过的形态。另外单人模式里好斗的野生伙伴会扑向 AI 劲敌（第二席），
开出一场没人载入的对战。

玩家反馈 2：两人打首领时场上伙伴太多。合作挑战（含单人时的 AI 同伴）对面只剩一只加强过的首领，
不发伙伴牌，场上每位训练家只有一只主战。
"""
import asyncio
import json
import os
import subprocess
import unittest

from battle.bridge import PROJECT
from battle.encounter import member
from field.journey import SPOTS
from battle.trials import Trial, POWER, COOP_HEALTH, COOP_STRENGTH, COOP_TUNING, TWINS, coop_budget
from field.wild import Field, LINES, center


def game(solo=False):
    return Field([dict(partner=0),dict(partner=1)],solo,seed=1)


GODOT=os.environ.get('PROLOGUE_GODOT','godot')


def referee(spec,ticks,assist=(True,True)):
    """直接跑一场 referee.gd，返回每一帧的 packets（同 bridge.Match，但同步执行，测试用）。"""
    proc=subprocess.Popen([GODOT,'--headless','--path',str(PROJECT),'-s','adventure/battle/referee.gd'],
                          stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
    frames=[]
    try:
        proc.stdin.write(json.dumps(spec)+'\n')
        for n in range(ticks):
            proc.stdin.write(json.dumps(dict(cards=[],assist=list(assist),delta=.075 if n else 0))+'\n')
            proc.stdin.flush()
            while True:
                raw=proc.stdout.readline()
                if not raw:return frames
                if raw.startswith('@battle'):break
            reply=json.loads(raw[7:])
            frames.append(reply)
            if reply['winner']:break
    finally:
        proc.stdin.close()
        proc.wait(30)
        proc.stdout.close()
    return frames


def coop_trial(key,solo=False,host=0):
    f=game(solo)
    for i in range(2):
        for form in ['pichu','gastly']:
            f.add_mon(i,member(form,8,9))
    # 第五章鸣霆：同伴自己查完 A 线才能一起挑战（ch5_partner_blocked），这里当作两位都查完了。
    f.ch5_a_done=lambda i:True
    f.begin_trial(host,key,True)
    return f,f.fights[host]


# 允许合作的挑战：首领、传说、道馆（含双人道馆）。精英面板上没有「邀请同伴」，服务端也拒绝合作请求
# （CoopBoss.test_elites_are_solo_only）；这里仍把精英放进来，确认 Trial 层按同一规则组队不出错。
COOP_SPOTS=[k for k,s in SPOTS.items() if s['kind'] in ('boss','legend','gym','elite')]


class WildPicker(unittest.TestCase):
    def test_wild_battle_bench_keeps_its_own_stage(self):
        # 首发是喷火龙（第 3 阶段），后备是 5 级的皮丘、鬼斯：战场里它们必须还是皮丘、鬼斯，不能借首发的阶段变成雷丘、耿鬼。
        f=game(True)
        f.books[0][0]=dict(member('charmander',20,9),form='charizard')
        for form in ['pichu','gastly']:f.add_mon(0,member(form,5,9))
        f.start(0,next(iter(f.wild.values())))
        fight=f.fights[0]
        spec=json.loads(json.dumps(fight.game.spec))
        fight.game.close()
        frames=referee(spec,1,(False,False))
        self.assertTrue(frames,'referee exited')
        units=frames[0]['packets'][0]['state']['units']
        self.assertEqual(3,units['player_0']['evolution_stage'])
        self.assertEqual(1,units['player_1']['evolution_stage'])
        self.assertEqual(1,units['player_2']['evolution_stage'])
        # 等级倍率也按各自的等级：5 级后备的生命比 20 级首发低得多。
        self.assertLess(units['player_1']['max_hp'],units['player_0']['max_hp']*.7)
        # 野生一方不变：仍只有它自己。
        self.assertEqual(['opponent_0'],[u for u in units if u.startswith('opponent')])

    def test_each_seat_only_sees_its_own_team(self):
        # 合作挑战里每位玩家收到的帧：席位（a1 / a2）对应自己的队伍，换人候选只来自自己的队伍。
        for host in (0,1):
            f,t=coop_trial('wind',host=host)
            spec=json.loads(json.dumps(t.game.spec))
            t.game.close()
            frames=referee(spec,1,(False,False))
            packets=frames[0]['packets']
            for i in (0,1):
                side=t.seats.index(i)
                state=packets[side]['state']
                mine=[state['units'][u]['creature_id'] for u in state['teams'][packets[side]['side']]]
                own=[spec['parties'][side][j]['family'] for j in range(len(t.slots[i]))]
                self.assertEqual(own,mine,(host,i))
                self.assertEqual(['charmander','squirtle'][i],mine[0])

    def test_solo_rival_is_never_pulled_into_a_wild_battle(self):
        # 单人模式的第二席是 AI 劲敌：好斗的野生伙伴扑它，会开出一场没人载入的对战，结算一直挂着。
        f=game(True)
        m=next(iter(f.wild.values()))
        for p in f.players:p['region']=m['region']
        f.players[1]['pos']=list(m['pos'])
        f.players[0]['pos']=[m['pos'][0]+200,m['pos'][1]]
        f.now=100
        f.engage(1,m)
        self.assertIsNone(f.fights[1])
        self.assertTrue(f.busy(1))
        # 真人的第一席照常会被扑。
        f.players[0]['pos']=list(m['pos'])
        f.engage(0,m)
        self.assertIsNotNone(f.fights[0])
        f.fights[0].game.close()


class CoopBoss(unittest.TestCase):
    def test_elites_are_solo_only(self):
        # 评审 B1：精英没按合作调平衡，面板不给「邀请同伴」，手改的 coop 请求也拒绝（不开邀请、不开战）。
        elites=[k for k,s in SPOTS.items() if s['kind']=='elite']
        self.assertTrue(elites)
        for solo in (False,True):
            for k in elites:
                f=game(solo)
                f.add_mon(0,member('pichu',8,9))
                f.request(0,k,True)
                self.assertIsNone(f.invite,k)
                self.assertIsNone(f.fights[0],k)
                self.assertIn('独自挑战',f.notices[0][1] if f.notices[0] else '',k)
        # 面板：藏身处已找到（足迹第 4 步）的精英只有「独自挑战」，单人、双人都一样。
        for solo in (False,True):
            f=game(solo)
            f.add_mon(0,member('pichu',8,9))
            f.trail_stage=lambda i,key:4
            f.nearest=lambda i,key:dict(SPOTS[key],stage=4)
            for k in elites:
                f.panel[0]=(k,1)
                buttons=[b[0] for b in f.actions(0)['buttons']]
                self.assertNotIn('coop',buttons,k)
                self.assertIn('fight',buttons,k)

    def test_every_coop_trial_is_two_trainers_against_one_boss(self):
        for k in COOP_SPOTS:
            for solo in (False,True):
                f,t=coop_trial(k,solo)
                spec=t.game.spec
                t.game.close()
                self.assertTrue(t.coop,k)
                if k in TWINS:  # 双胞胎道馆是二对二，见 test_maple_gym.py。
                    self.assertEqual((4,2,4),(len(spec['parties']),len(spec['opponents']),len(spec['gates'])),k)
                    self.assertTrue(all(len(p)==1 for p in spec['parties'][2:]),k)
                    self.assertIs(False,spec['partner_cards'],k)
                    continue
                self.assertEqual(3,len(spec['parties']),k)
                self.assertEqual(1,len(spec['opponents']),k)
                self.assertEqual([[spec['parties'][2][0]['family']]],spec['opponents'],k)
                self.assertEqual(1,len(spec['parties'][2]),k)
                self.assertIs(False,spec['partner_cards'],k)
                self.assertEqual(3,len(spec['gates']),k)
                # 首领加强：生命 = 预算（首领 + 后备 + 原第二席帮手）× 该地点的合作倍率，攻击按 COOP_STRENGTH。
                s=SPOTS[k]
                power=s.get('power',POWER[s['kind']])*(.75 if f.helped(k) else 1)
                boss=spec['parties'][2][0]
                self.assertAlmostEqual(coop_budget(s,power)*COOP_TUNING.get(k,COOP_HEALTH),boss['health'],msg=k)
                self.assertGreater(boss['health'],power,k)
                self.assertAlmostEqual(s.get('coop_strength',COOP_STRENGTH),boss['strength'],msg=k)

    def test_coop_multiplier_makes_the_boss_stronger(self):
        self.assertGreater(COOP_HEALTH,1)
        self.assertGreater(COOP_STRENGTH,1)
        # 能邀请同伴的首领、传说、道馆都按 balance_report 校准过。双弹瓦斯只能一个人上（fog_story 里 team=False）。
        for k,s in SPOTS.items():
            if s['kind'] in ('boss','legend','gym') and k not in ('bench_duel','fog_lead') and not s.get('stand'):
                self.assertIn(k,COOP_TUNING,k)

    def test_solo_trials_are_unchanged(self):
        # 单人（独自挑战）：1v1，首领 + 地点后备，倍率同以前，发伙伴牌。
        for k in ('tide','wind','bay','sandstone','stele','fog_gym','canyon_gym','thundrel'):
            f=game(True)
            for form in ['pichu','gastly']:f.add_mon(0,member(form,8,9))
            s=SPOTS[k]
            f.begin_trial(0,k,False)
            t=f.fights[0]
            spec=t.game.spec
            t.game.close()
            self.assertFalse(t.coop)
            self.assertEqual([0],t.seats)
            self.assertEqual([],spec['opponents'])
            self.assertEqual(2,len(spec['parties']),k)
            foes=spec['parties'][1]
            self.assertEqual(1+len(s.get('bench',[])),len(foes),k)
            self.assertAlmostEqual(s.get('power',POWER[s['kind']]),foes[0]['health'],msg=k)
            self.assertNotIn('strength',foes[0])
            self.assertNotIn('partner_cards',spec)
            self.assertTrue(spec['solo'])
            self.assertFalse(spec['coop'])

    def test_story_hooks_and_xp_rows_still_work(self):
        # 合作挑战打赢：两位都拿到结算的逐只经验行，上场过的拿全额；剧情钩子按地点 id 照常推进。
        f,t=coop_trial('road')
        t.used[0].add(t.slots[0][1])
        f.finish(0,'A')
        self.assertIn('road',f.flags)
        for i in (0,1):
            r=f.results[i]
            self.assertEqual('victory',r['result'])
            rows=r['growth']
            self.assertEqual(len(f.party[i]),len(rows))
            self.assertTrue(rows[0]['lead'])
            self.assertTrue(all(row['gained']>0 for row in rows))
        fought=[row for row in f.results[0]['growth'] if row['fought']]
        self.assertEqual(2,len(fought))

    def test_fog_swarm_keeps_the_starters_and_one_boss(self):
        # 第四章伙伴自愿战（coop_only + starter_only）：两边各出初始伙伴，对面一只瓦斯弹；单人时 AI 劲敌的初始伙伴照旧抬到同级。
        f=game(True)
        f.books[0][0]=dict(f.books[0][0],level=17)
        f.begin_trial(0,'fog_swarm',True)
        t=f.fights[0]
        spec=t.game.spec
        t.game.close()
        self.assertEqual({0:[0],1:[0]},t.slots)
        self.assertEqual([1,1,1],[len(p) for p in spec['parties']])
        self.assertEqual(17,spec['parties'][1][0]['level'])
        self.assertEqual('koffing',spec['parties'][2][0]['family'])

    def test_boss_phase_terrain_and_calm_survive(self):
        f,t=coop_trial('stele')
        spec=t.game.spec
        t.game.close()
        self.assertEqual('sand',spec['phase'])
        self.assertEqual('sand',spec['terrain'])
        f.flags['stele']='done'
        f,t=coop_trial('clocktower')
        spec=t.game.spec
        t.game.close()
        self.assertEqual('electric',spec['terrain'])
        self.assertEqual('electric',spec['phase'])


class CoopReferee(unittest.TestCase):
    def test_field_cap_and_no_partner_cards(self):
        # 真实 referee：两席都交给 AI 打一段，场上每位训练家最多一只、首领一只；手里没有伙伴牌，也没人召伙伴。
        f,t=coop_trial('wind')
        spec=json.loads(json.dumps(t.game.spec))
        t.game.close()
        frames=referee(spec,900)
        self.assertGreater(len(frames),100)
        sides=set()
        for reply in frames:
            for packet in reply['packets']:
                state=packet['state']
                self.assertEqual(['a1','a2','b1'],sorted(state['teams']))
                self.assertEqual(1,len(state['teams']['b1']))
                self.assertFalse(any(c['kind']=='partner' for c in state['hand']))
                for e in packet['events']:
                    self.assertNotEqual('partner_summoned',e['type'])
                on_field={}
                for uid,u in state['units'].items():
                    if u['state'] not in ('benched','fainted'):
                        on_field[u['side']]=on_field.get(u['side'],0)+1
                for side,n in on_field.items():
                    self.assertLessEqual(n,1,(side,on_field))
                sides.add(packet['side'])
        self.assertEqual({'a1','a2'},sides)

    def test_old_two_seat_rooms_still_run(self):
        # 旧房间（对手两席）照旧 2v2，没有 partner_cards 字段时照常发伙伴牌。
        f,t=coop_trial('wind')
        spec=json.loads(json.dumps(t.game.spec))
        t.game.close()
        spec['parties'].append([dict(spec['parties'][2][0],family='pikachu',stage=1)])
        spec['opponents'].append(['pikachu'])
        spec['gates'].append(spec['gates'][0])
        del spec['partner_cards']
        frames=referee(spec,2,(False,False))
        state=frames[0]['packets'][0]['state']
        self.assertEqual(['a1','a2','b1','b2'],sorted(state['teams']))
        self.assertTrue(any(c['kind']=='partner' for c in state['hand']))


if __name__=='__main__':
    unittest.main()
