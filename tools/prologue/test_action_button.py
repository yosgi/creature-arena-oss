"""野外的单一动作键：谁当主键、谁当副键、按钮不来回跳、描边颜色和形状（web/actions.js、web/field.js）。"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parent / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class ActionButton(unittest.TestCase):
    def run_node(self, body):
        script = ("const a=await import(%s); const f=await import(%s);%s"
                  % (json.dumps((WEB / 'actions.js').as_uri()), json.dumps((WEB / 'field.js').as_uri()), body))
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    # 候选：说话类 tier 0，门/道具/好友 tier 1，野生伙伴 tier 2。
    PRELUDE = """
      const talk=d=>({act:'interact',d,tier:0}), door=d=>({act:'interact',d,tier:1})
      const peer=d=>({act:'duel',d,tier:1})
      const wild=(d,o={})=>({act:'challenge',d,tier:2,...o})
      const down=(d,o={})=>({act:'throw',d,tier:2,closest:true,...o})
      const P=(c,prev,counter)=>a.pickAction(c,prev,counter)
      const out=x=>console.log(JSON.stringify(x))
    """

    def test_priority(self):
        r = self.run_node(self.PRELUDE + """
          out([
            P([talk(60),wild(10)]), P([door(60),wild(10)]), P([talk(60),door(20)]),
            P([talk(30),down(20)]), P([talk(20),down(30)]), P([door(50),down(20)]),
            P([wild(30)]), P([down(30)]), P([]), P([wild(20,{alt:'throw'})]),
            P([talk(40),wild(20,{alt:'throw'})])])
        """)
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[0])   # 人比伙伴优先，伙伴退成副键
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[1])   # 门和道具也比伙伴优先
        self.assertEqual('interact', r[2]['primary'])
        self.assertEqual({'primary': 'throw', 'chip': 'interact'}, r[3])       # 打趴的伙伴最近：投球压过说话
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[4])       # 不是最近的就不抢
        self.assertEqual('throw', r[5]['primary'])
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[6])
        self.assertEqual({'primary': 'throw', 'chip': None}, r[7])
        self.assertEqual({'primary': None, 'chip': None}, r[8])
        self.assertEqual({'primary': 'challenge', 'chip': 'throw'}, r[9])      # 能偷投：挑战 + 小副键投球
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[10])  # 有人在旁边时副键只放一件

    def test_partner(self):
        r = self.run_node(self.PRELUDE + """
          out([P([talk(40),peer(10)]), P([peer(20),wild(30)]), P([peer(30),wild(20)]),
               P([peer(20),door(30)]), P([door(20),peer(30)]), P([peer(20)]),
               P([talk(40),peer(10),wild(30)]), P([talk(40),peer(30),wild(10)])])
        """)
        self.assertEqual({'primary': 'interact', 'chip': 'duel'}, r[0])        # 人、地点、路牌永远压过好友
        self.assertEqual({'primary': 'duel', 'chip': 'challenge'}, r[1])       # 好友比伙伴近：邀请对战
        self.assertEqual({'primary': 'challenge', 'chip': 'duel'}, r[2])       # 伙伴更近：伙伴优先
        self.assertEqual('duel', r[3]['primary'])                              # 和门、道具同级按远近
        self.assertEqual('interact', r[4]['primary'])
        self.assertEqual({'primary': 'duel', 'chip': None}, r[5])
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[6])   # 副键先留给野生伙伴
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[7])

    def test_no_flicker(self):
        # 两件事轮流稍近一点（差 4 像素以内）：按钮锁在先选中的那件上，不来回跳；差得够多才换。
        r = self.run_node(self.PRELUDE + """
          let prev=null; const seq=[]
          for(const [dp,dw] of [[20,30],[24,21],[21,24],[25,20],[22,23],[40,20]]) {
            const x=P([peer(dp),wild(dw)],prev); prev=x.primary; seq.push(prev)
          }
          let prev2=null; const seq2=[]
          for(const [dt,dd] of [[30,40],[33,30],[30,34],[38,30]]) {
            const x=P([talk(dt),down(dd)],prev2); prev2=x.primary; seq2.push(prev2)
          }
          out([seq,seq2,a.KEEP_ACTION])
        """)
        self.assertEqual(['duel'] * 5 + ['challenge'], r[0])
        self.assertEqual(['interact', 'interact', 'interact', 'interact'], r[1])
        self.assertEqual(12, r[2])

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
        self.assertEqual({'primary': 'interact', 'chip': 'counter'}, r[3]) # 离得远：只是个小副键
        self.assertEqual({'primary': None, 'chip': 'counter'}, r[4])       # 屋里没别的事也不升成主键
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
        self.assertEqual({'shape': 'tile', 'color': C['talk']}, r[1])      # 路牌没有精灵：圆角框
        self.assertEqual({'shape': 'prop', 'color': C['item']}, r[2])      # 树、石头沿轮廓描
        self.assertEqual('prop', r[3]['shape'])
        self.assertEqual('tile', r[4]['shape'])                            # 钓鱼点：水面那一格
        self.assertEqual('tile', r[5]['shape'])
        self.assertEqual('ring', r[6]['shape'])
        self.assertEqual('obstacle', r[7]['shape'])
        self.assertEqual({'shape': 'wild', 'color': C['battle']}, r[8])
        self.assertEqual({'shape': 'wild', 'color': C['throw']}, r[9])
        self.assertEqual({'shape': 'partner', 'color': C['duel']}, r[10])
        self.assertEqual({'shape': 'desk', 'color': C['item']}, r[11])  # 柜台没有精灵：框住里屋的台子
        self.assertIsNone(r[12])
        self.assertIsNone(r[13])
        self.assertNotEqual(C['battle'], C['throw'])
        self.assertTrue(r[15])


class Wiring(unittest.TestCase):
    """旧的右上角互动键没了：所有动作按钮都在右下角动作区里，手柄 A/X 走主键、副键。"""

    def test_buttons_live_in_the_dock(self):
        src = (WEB / 'field.js').read_text(encoding='utf-8')
        dock = src[src.index('id="actionDock"'):src.index('</section>', src.index('id="actionDock"'))]
        for name in ('inspectPlace', 'counter', 'peerDuel', 'challenge', 'throwBall', 'sneak'):
            self.assertIn('id="%s"' % name, dock)
        css = (WEB / 'style.css').read_text(encoding='utf-8')
        self.assertNotIn('#inspectPlace {', css)
        self.assertNotIn('#counter {', css)

    def test_pad_and_keys(self):
        game = (WEB / 'game.js').read_text(encoding='utf-8')
        pad = game[game.index('const PAD_KEYS'):game.index(']\n', game.index("['Start'"))]
        self.assertIn("['A', ['reel', 'acceptTrip', 'primary'", pad)
        self.assertIn("['X', ['reel', 'chip']]", pad)
        self.assertNotIn("'Y'", pad)
        self.assertIn("k === 'f' ? 'chip' : 'primary'", game)


if __name__ == '__main__':
    unittest.main()
