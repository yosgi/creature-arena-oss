"""The rows of a talk (web/choices.js): keys, hints, and one key label with controllers."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1]/'web'


def node(code):
    out = subprocess.run(['node', '--input-type=module', '-e', code], cwd=WEB, capture_output=True, text=True)
    assert not out.returncode, out.stderr
    return json.loads(out.stdout)


class Choices(unittest.TestCase):
    def test_each_device_gets_its_own_single_label(self):
        code = '''
globalThis.document={documentElement:{dataset:{},hasAttribute:()=>globalThis.pad}}
const { choiceKey } = await import('./pad.js'), out={}
const all=()=>['a','b','y','x','leave'].map(choiceKey).join(' ')
globalThis.pad=true; document.documentElement.dataset.couch='1'; out.pad1=all()
document.documentElement.dataset.couch='2'; out.pad2=all()
globalThis.pad=false; out.keys2=all(); document.documentElement.dataset.couch='1'; out.keys1=all()
delete document.documentElement.dataset.couch; out.solo=all()
console.log(JSON.stringify(out))'''
        self.assertEqual(dict(pad1='A B Y X X', pad2='A B Y X X', keys1='F G T R R', keys2='K L O I I',
                              solo='E Q Y F Esc'), node(code))

    def test_hint_says_what_a_decision_waits_for(self):
        code = '''
const { jointHint, ownHint } = await import('./choices.js')
const h=(joint,holds)=>jointHint({here:true,mate:'乙',...joint},holds,['甲','乙'])
console.log(JSON.stringify([h({},[]),h({},[{seat:0,at:0}]),h({},[{seat:1,at:0}]),h({},[{seat:0,at:0},{seat:1,at:1}]),
  h({split:1},[]),h({chief:1},[]),h({here:false},[]),ownHint('乙')]))'''
        rows = node(code)
        self.assertEqual(8, len(set(rows)))
        self.assertIn('乙', rows[1])
        self.assertIn('甲', rows[2])
        self.assertIn('乙赢了', rows[5])
        self.assertIn('这次你来定', rows[7])

    def test_holding_long_enough_matches_the_server(self):
        from field.dialogue import HOLD
        self.assertIn(f'BOTH = {HOLD} ', (WEB/'choices.js').read_text())


if __name__ == '__main__':
    unittest.main()
