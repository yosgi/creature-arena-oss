"""野外的单一动作键：谁当主键、谁当副键、按钮不来回跳、描边颜色和形状（web/actions.js、web/field.js）。"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class ActionButton(unittest.TestCase):
    def run_node(self, body):
        script = ("const a=await import(%s); const f=await import(%s);%s"
                  % (json.dumps((WEB / 'actions.js').as_uri()), json.dumps((WEB / 'field.js').as_uri()), body))
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    # 候选：说话类 tier 0（按近 24 像素算），门和道具 tier 1（按近 12 像素算），野生伙伴 tier 2。
    PRELUDE = """
      const talk=d=>({act:'interact',d,tier:0}), door=d=>({act:'interact',d,tier:1})
      const wild=(d,o={})=>({act:'challenge',d,tier:2,...o})
      const down=(d,o={})=>({act:'throw',d,tier:2,closest:true,...o})
      const P=(c,prev,counter,peer)=>a.pickAction(c,prev,counter,peer)
      const out=x=>console.log(JSON.stringify(x))
    """

    def test_offer_text_never_repeats_the_verb(self):
        r = self.run_node("""
          console.log(JSON.stringify([a.offerText('阿牧'), a.offerText('抛绳',{verb:'抛绳'}), a.offerText('鸟窝',{verb:'查看',front:1}),
            a.offerText('',{verb:'前往',detail:'牧场'})]))""")
        self.assertEqual([{'detail': '阿牧'}, {'verb': '抛绳', 'detail': ''}, {'verb': '查看', 'front': 1, 'detail': '鸟窝'},
                          {'verb': '前往', 'detail': '牧场'}], r)

    def test_priority(self):
        r = self.run_node(self.PRELUDE + """
          out([
            P([talk(60),wild(30)]), P([talk(40),wild(30)]), P([door(60),wild(10)]), P([door(35),wild(30)]),
            P([talk(30),down(20)]), P([talk(20),down(30)]), P([door(50),down(20)]),
            P([wild(30)]), P([down(30)]), P([]), P([wild(20,{alt:'throw'})]),
            P([talk(40),wild(20,{alt:'throw'})]), P([door(60),wild(15,{alt:'throw'})]),
            P([talk(10),wild(30,{alt:'throw'})]), P([{act:'interact',d:70,tier:0},wild(29)]), P([door(67),wild(48)])])
        """)
        self.assertEqual({'primary': 'challenge', 'chip': 'interact'}, r[0])   # 档次只是有限加成：60 像素外的人比不过 30 像素的伙伴
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[1])   # 人只远一点：人优先
        self.assertEqual({'primary': 'challenge', 'chip': 'interact'}, r[2])   # 贴身的伙伴压过远处的门（A2）
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[3])   # 门近一些（加 12）：门
        self.assertEqual({'primary': 'throw', 'chip': 'interact'}, r[4])       # 打趴的伙伴最近：投球
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[5])       # 不是最近的就不抢
        self.assertEqual('throw', r[6]['primary'])
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[7])
        self.assertEqual({'primary': 'throw', 'chip': None}, r[8])
        self.assertEqual({'primary': None, 'chip': None}, r[9])
        self.assertEqual({'primary': 'challenge', 'chip': 'throw'}, r[10])     # 能偷投：挑战 + 小副键投球
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[11])      # 人 40（按 16 算）比 20 的伙伴近：人；偷投仍在副键
        self.assertEqual({'primary': 'challenge', 'chip': 'throw'}, r[12])     # A1：门在旁边也照样能偷投
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[13])      # A1：伙伴不是主键时副键是投球，不是挑战
        self.assertEqual('challenge', r[14]['primary'])                        # A2：开场 29 像素的伙伴压过 70 像素外的地点
        self.assertEqual('challenge', r[15]['primary'])                        # 实测开场：地点（一档）67 像素、伙伴 48 像素

    def test_spot_still_reachable(self):
        # 往剧情地点走：伙伴站在原地 25 像素外，地点从 90 走到 10 像素，地点要在走近时变成主键。
        r = self.run_node(self.PRELUDE + """
          let prev=null; const seq=[]
          for(const ds of [90,70,50,40,30,20,10]) { const x=P([door(ds),wild(25)],prev); prev=x.primary; seq.push(prev) }
          out(seq)
        """)
        self.assertEqual('challenge', r[0])
        self.assertEqual('interact', r[-1])
        self.assertIn('interact', r[3:6])

    def test_partner(self):
        r = self.run_node(self.PRELUDE + """
          const ok={couch:false,solo:false,trip:{bot:false,invited:null,duelWait:0},me:{},peer:{region:3},region:3,busy:false,fishing:false,d:30}
          const A=a.peerAvailable
          out([P([],null,false,true), P([talk(40)],null,false,true), P([wild(30)],null,false,true),
               P([talk(40),wild(30)],null,false,true), P([wild(30,{alone:true})],null,false,true),
               A(ok), A({...ok,couch:true}), A({...ok,solo:true}), A({...ok,trip:{...ok.trip,bot:true}}),
               A({...ok,trip:{...ok.trip,invited:{host:1}}}), A({...ok,trip:{...ok.trip,duelWait:12}}),
               A({...ok,peer:{region:3,offline:true}}), A({...ok,peer:{region:4}}), A({...ok,peer:{region:3,battling:true}}),
               A({...ok,d:60}), A({...ok,fishing:true}), a.PEER_REACH])
        """)
        self.assertEqual({'primary': None, 'chip': 'duel'}, r[0])          # 好友只做副键，从不当主键
        self.assertEqual({'primary': 'interact', 'chip': 'duel'}, r[1])
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[2])     # 身边有伙伴就不给好友
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[3])
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[4])     # 走远的伙伴也算有伙伴
        self.assertTrue(r[5])
        self.assertEqual([False] * 10, r[6:16])                            # 同屏、单人、AI、已有邀请、冷却、离线、不同区、对战中、太远、钓鱼
        self.assertEqual(48, r[16])

    def test_no_flicker(self):
        # 两件事轮流稍近一点：按钮锁在先选中的那件上，不来回跳；差得够多才换。
        r = self.run_node(self.PRELUDE + """
          let prev=null; const seq=[]
          for(const [dd,dw] of [[30,20],[34,20],[30,22],[36,20],[40,20],[48,20]]) {
            const x=P([door(dd),wild(dw)],prev); prev=x.primary; seq.push(prev)
          }
          let prev2=null; const seq2=[]
          for(const [dt,dd] of [[30,40],[33,30],[30,34],[38,30]]) {
            const x=P([talk(dt),down(dd)],prev2); prev2=x.primary; seq2.push(prev2)
          }
          out([seq,seq2,a.KEEP_ACTION])
        """)
        self.assertEqual(['interact'] * 5 + ['challenge'], r[0])
        self.assertEqual(['interact', 'interact', 'interact', 'interact'], r[1])
        self.assertEqual(12, r[2])

    def test_decide(self):
        # layoutActions 的完整决定（actions.decide）：邀请不改动作区、钓鱼时清空、柜台远近、好友规则。
        r = self.run_node("""
          const peer={couch:false,solo:false,trip:{bot:false,invited:null,duelWait:0},me:{},peer:{region:3},region:3,busy:false,fishing:false,d:30}
          const invited={...peer,trip:{...peer.trip,invited:{host:1,ticket:3}}}
          const wildT={d:15,reach:true,down:0,mine:false,rate:40,reason:'',empty:false}
          const door={act:'interact',d:60,tier:1}
          const D=o=>a.decide(o)
          console.log(JSON.stringify([
            D({interact:door,wild:wildT,peer}), D({interact:door,wild:wildT,peer:invited}),
            D({interact:door,peer}), D({interact:door,peer:invited}), D({interact:door,peer:{...peer,couch:true}}),
            D({interact:door,peer:{...peer,trip:{...peer.trip,duelWait:20}}}),
            D({interact:door,wild:wildT,peer,fishing:true}), D({interact:{act:'interact',d:30,tier:1},counter:'near'}),
            D({interact:{act:'interact',d:30,tier:1},counter:'far'}), D({counter:'far'}),
            D({wild:{...wildT,down:17,mine:true,rate:64}}), D({wild:{...wildT,down:17,mine:false,rate:64}}),
            D({wild:{...wildT,rate:40,empty:true}}), D({wild:{...wildT,rate:0,reason:'先对战'}})]))
        """)
        self.assertEqual({'primary': 'challenge', 'chip': 'throw'}, r[0])   # A1 + A2
        self.assertEqual(r[0], r[1])                                         # 邀请不占动作区（A3）
        self.assertEqual({'primary': 'interact', 'chip': 'duel'}, r[2])
        self.assertEqual({'primary': 'interact', 'chip': None}, r[3])        # 已有邀请：不再给邀请对战
        self.assertEqual({'primary': 'interact', 'chip': None}, r[4])        # 同屏不给（A4）
        self.assertEqual({'primary': 'interact', 'chip': None}, r[5])        # 冷却中不给（A4）
        self.assertEqual({'primary': None, 'chip': None}, r[6])              # 钓鱼时动作区让给收线（A8）
        self.assertEqual({'primary': 'counter', 'chip': 'interact'}, r[7])
        self.assertEqual({'primary': 'interact', 'chip': None}, r[8])
        self.assertEqual({'primary': None, 'chip': None}, r[9])
        self.assertEqual({'primary': 'throw', 'chip': None}, r[10])
        self.assertEqual({'primary': 'throw', 'chip': None}, r[11])          # 好友打趴的：灰的，只在没别的事时出现
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[12])      # 没球了：不给偷投
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[13])

    def test_a_seat_you_stand_at_wins_over_a_passing_creature(self):
        """站在秋千跟前，毽子草从身边飘过：主键还是荡秋千，挑战退成副键。离秋千远了照旧。"""
        r = self.run_node("""
          const wild={d:16,front:true,reach:true,down:0,mine:false,rate:0,reason:'先对战',empty:false}
          const D=(d,id={play:'mead_swing'},kind='spot')=>a.decide({interact:a.interactCandidate({id,kind,d,front:false}),wild})
          console.log(JSON.stringify([D(34),D(45),D(18,'tree','tree'),a.interactCandidate(null)]))
        """)
        self.assertEqual([{'primary': 'interact', 'chip': 'challenge'}, {'primary': 'challenge', 'chip': 'interact'},
                          {'primary': 'challenge', 'chip': 'interact'}, None], r)

    def test_nearby_interaction_limits(self):
        r = self.run_node("""
          const near=f.withinInteraction
          console.log(JSON.stringify([
            near(37,'door'),near(38,'door'),near(34,'talk',true),near(35,'talk',true),
            near(33,'surface'),near(34,'surface'),near(51,'wild'),near(52,'wild'),
            f.pickInteract([],JSON.stringify({talk:1}))
          ]))
        """)
        self.assertEqual([True,False,True,False,True,False,True,False,None],r)

    def test_things_behind_you_only_count_when_touching(self):
        r = self.run_node("""
          const near=f.withinInteraction, rows=['.....','.TTT.','.TTT.','.TTT.','.....','TTTTT','TTTTT','TTTTT']
          const open=(i,j)=>'.=+,'.includes(rows[j]?.[i]??'T')
          console.log(JSON.stringify([
            near(25,'talk',false,false),near(26,'talk',false,false),near(37,'wild',false,false),near(38,'wild',false,false),
            f.standOff(open,0,0),f.standOff(open,1,2),f.standOff(open,2,2),f.standOff(open,2,7)
          ]))
        """)
        # 贴着单格的东西不用多让；占三格的从中心让一格；四周都站不了的不让（本来就走不到）。
        self.assertEqual([True,False,True,False,0,0,24,0],r)

    def test_facing_priority(self):
        r = self.run_node("""
          const F=f.facingTarget
          const back={id:'back',d:10,talk:true,front:false}
          const front={id:'front',d:42,front:true}
          const nearWild={act:'challenge',d:12,tier:2,front:false}
          const ahead={act:'interact',d:42,tier:1,front:true}
          console.log(JSON.stringify([
            F(0,0,24),F(2,-24,0),F(4,0,-24),F(6,24,0),
            F(0,0,-24),F(2,24,0),F(4,24,0),
            f.pickInteract([back,front],JSON.stringify('back')).id,
            a.pickAction([nearWild,ahead],'challenge').primary,
            a.pickAction([{...nearWild,front:true},{...ahead,front:false}],'interact').primary
          ]))
        """)
        self.assertEqual([True,True,True,True,False,False,False,
                          'front','interact','challenge'], r)

    def test_interact_target_is_sticky(self):
        r = self.run_node("""
          const A={d:30,id:{talk:1},talk:true}, B={d:27,id:{talk:2},talk:true}, C={d:10,id:{talk:3},talk:true}
          console.log(JSON.stringify([
            f.pickInteract([A,B]).id, f.pickInteract([A,B],JSON.stringify({talk:1})).id,
            f.pickInteract([A,C],JSON.stringify({talk:1})).id, f.pickInteract([B],JSON.stringify({talk:1})).id, f.KEEP_INTERACT]))
        """)
        self.assertEqual({'talk': 2}, r[0])   # 没有上一个目标：最近的
        self.assertEqual({'talk': 1}, r[1])   # 上一个目标只远一点：继续选它
        self.assertEqual({'talk': 3}, r[2])   # 远出很多：换
        self.assertEqual({'talk': 2}, r[3])   # 上一个目标不在了：换
        self.assertEqual(10, r[4])

    def test_alone_and_counter(self):
        r = self.run_node(self.PRELUDE + """
          out([P([talk(40),wild(10,{alone:true})]), P([wild(10,{alone:true})]),
               P([talk(30)],null,'near'), P([talk(30)],null,'far'), P([],null,'far'), P([],null,'near')])
        """)
        self.assertEqual({'primary': 'interact', 'chip': None}, r[0])      # 走远了的伙伴不占副键
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[1])     # 身边没别的事时才显示（灰的）
        self.assertEqual({'primary': 'counter', 'chip': 'interact'}, r[2]) # 站在柜台前：买东西是主键
        self.assertEqual({'primary': 'interact', 'chip': None}, r[3])      # 离开柜台后不再显示
        self.assertEqual({'primary': None, 'chip': None}, r[4])             # 离得远清除柜台提示
        self.assertEqual({'primary': 'counter', 'chip': None}, r[5])

    def test_focus_mapping(self):
        r = self.run_node("""
          const k=kind=>({kind}), F=a.focusFor, C=a.FOCUS_COLORS
          console.log(JSON.stringify([
            F('interact',k('talk')), F('interact',k('sign')), F('interact',k('tree')), F('interact',k('rock')),
            F('interact',k('fish')), F('interact',k('door')), F('interact',k('spot')), F('interact',k('skill')),
            F('challenge'), F('throw'), F('duel'), F('counter'), F(null), F('interact',null), C,
            Object.keys(a.OFFER_KINDS).every(n=>a.OFFER_KINDS[n].shape && C[a.OFFER_KINDS[n].color])]))
        """)
        C = r[14]
        self.assertEqual({'shape': 'person', 'color': C['talk']}, r[0])
        self.assertEqual({'shape': 'tile', 'color': C['talk']}, r[1])      # 路牌用脚下细圈
        self.assertEqual({'shape': 'prop', 'color': C['item']}, r[2])      # 树、石头用脚下细圈
        self.assertEqual('prop', r[3]['shape'])
        self.assertEqual('tile', r[4]['shape'])                            # 钓鱼点：水面那一格
        self.assertEqual('tile', r[5]['shape'])
        self.assertEqual('ring', r[6]['shape'])
        self.assertEqual('obstacle', r[7]['shape'])
        self.assertEqual({'shape': 'wild', 'color': C['battle']}, r[8])
        self.assertEqual({'shape': 'wild', 'color': C['throw']}, r[9])
        self.assertEqual({'shape': 'partner', 'color': C['duel']}, r[10])
        self.assertEqual({'shape': 'desk', 'color': C['item']}, r[11])  # 柜台前画细圈
        self.assertIsNone(r[12])
        self.assertIsNone(r[13])
        self.assertNotEqual(C['battle'], C['throw'])
        self.assertTrue(r[15])

    def test_overhead_prompt_has_two_parts(self):
        r = self.run_node('''
          const drawn=[], c={measureText:s=>({width:s.length*8}),beginPath(){},fill(){},roundRect(x,y,w){drawn.push(['box',x,w])},fillText(s,x){drawn.push([s,x,this.fillStyle])}}
          const text=a.overhead('F','进门','旧校舍')
          a.drawOverhead(c,text,100,50,'#ffe58a',9)
          console.log(JSON.stringify([text,a.overhead('A','投球'),a.overhead('A','查看','邀请暴鲤龙一起同行去旅行'),drawn]))''')
        self.assertEqual(['F 进门\n旧校舍', 'A 投球'], r[:2])
        self.assertEqual('A 查看\n邀请暴鲤龙一起…', r[2])
        box, detail, main = r[3]
        self.assertEqual(('旧校舍', 'F 进门'), (detail[0], main[0]))
        self.assertGreater(detail[1], main[1] + len(main[0])*8 + 4)      # 两段之间留空
        self.assertNotEqual(detail[2], main[2])
        self.assertAlmostEqual(100, box[1] + box[2]/2)                   # 整条仍在头顶正中

    def test_wild_outline_matches_difficulty(self):
        r = self.run_node("""
          const grades=['weak','medium','strong']
          console.log(JSON.stringify(grades.map(grade=>[
            a.focusFor('challenge',null,grade).color,
            a.focusFor('throw',null,grade).color,
            a.DIFFICULTY_COLORS[grade]
          ])))
        """)
        self.assertEqual([['#91d397']*3,['#f8ce76']*3,['#f39b8c']*3],r)

    def test_member_stats_follow_progression_and_raw_form_values(self):
        r=self.run_node("""
          const data={formStats:{wartortle:[229.6,11.99,14.17]},
            statGrowth:{step:.02,until:10,late_step:.015,max_bonus:.48}}
          const levels=[1,5,10,20,30]
          console.log(JSON.stringify(levels.map(level=>f.memberStats({form:'wartortle',level},data))))
        """)
        self.assertEqual([[230,12,14],[248,13,15],[271,14,17],[305,16,19],[340,18,21]],r)

    PAGE = """
      const p=await import(%s)
      const el=(id,y,o={})=>({id,textContent:id,classList:{contains:c=>c==='gold'&&!!o.gold},
        closest:s=>o.tab&&s.includes('.tripTabs')?{}:null,
        matches:s=>s==='.tripTabs > .gold'?!!(o.tab&&o.gold):s.includes('[data-buy]')&&!!o.buy,
        getBoundingClientRect:()=>({left:0,right:100,width:100,top:y,bottom:y+20,height:20})})
    """ % json.dumps((WEB / 'pad.js').as_uri())

    def test_a_page_with_only_the_way_out_focuses_its_open_tab(self):
        """手记里能停的只剩「返回」时，光标停在开着的那一页：刚打开就按 A 不会把手记关掉。"""
        r = self.run_node(self.PAGE + """
          const back=el('closeSheet',200), open=el('nextPage',0,{tab:1,gold:1}), other=el('localPage',0,{tab:1})
          console.log(JSON.stringify([p.preferred([other,open,back]).id,p.preferred([open,el('row',50),back]).id,
            p.preferred([el('buy',50,{buy:1,gold:1}),back]).id]))""")
        self.assertEqual(['nextPage', 'row', 'closeSheet'], r)   # 商店仍停在返回，不停在购买上

    def test_down_from_the_way_out_wraps_to_the_first_item(self):
        r = self.run_node(self.PAGE + """
          const back=el('closeSheet',200), tab=el('nextPage',0,{tab:1}), buy=el('buy',50,{buy:1}), list=[tab,buy,back]
          console.log(JSON.stringify([p.step(list,back,'down').id,p.step(list,back,'up').id,p.step([back],back,'down')]))""")
        self.assertEqual(['buy', 'buy', None], r)


class Wiring(unittest.TestCase):
    """旧的右上角互动键没了：所有动作按钮都在右下角动作区里，手柄 A/X 走主键、副键。"""

    def test_buttons_live_in_the_dock(self):
        src = (WEB / 'field.js').read_text(encoding='utf-8')
        dock = src[src.index('id="actionDock"'):src.index('</section>', src.index('id="actionDock"'))]
        self.assertNotIn('acceptAct', src)
        for name in ('inspectPlace', 'counter', 'peerDuel', 'challenge', 'throwBall', 'sneak'):
            self.assertIn('id="%s"' % name, dock)
        css = (WEB / 'style.css').read_text(encoding='utf-8')
        self.assertNotIn('#inspectPlace {', css)
        self.assertNotIn('#counter {', css)

    def test_pad_and_keys(self):
        game = (WEB / 'game.js').read_text(encoding='utf-8')
        pad = game[game.index('const PAD_KEYS'):game.index(']\n', game.index("['L3'"))]
        self.assertIn("['A', ['reel', 'primary', 'go', 'ok']]", pad)   # A 永远不接邀请
        self.assertIn("['X', ['reel', 'chip']]", pad)
        self.assertIn("['Y', ['joinWild', 'acceptTrip', 'journalQuick']]", pad)
        self.assertIn("k === 'f' ? 'chip' : 'primary'", game)
        y_actions = "tapIf('joinWild') || tapIf('acceptTrip') || tapIf('journalQuick')"
        self.assertIn("if (k === 'y') " + y_actions, game)
        self.assertIn("if (e.y) " + y_actions, game)
        self.assertNotIn("tapIf('acceptTrip') || tapIf('primary')", game)
        # 坐小火车、玩镇上的小活动时按键归它们管，但邀请还是能接。
        self.assertIn("if (k === 'y' && !e.repeat && tapIf('acceptTrip'))", game)
        self.assertIn("if (e.y && tapIf('acceptTrip')) return", game)


if __name__ == '__main__':
    unittest.main()
