"""双人同场时网页手牌的键位：和战场里的手柄界面同一条规则（A 换人、B 护盾，其他牌用 X / Y）。"""
import json
import subprocess
import unittest
from pathlib import Path

MODULE = Path(__file__).parent/'web/shared-hand.js'

SCRIPT = """
const {SharedHand,faceKeys}=await import(%s)
const node=()=>({dataset:{},style:{},classList:{add(){}},setAttribute(){},append(){},remove(){},appendChild(){},replaceChildren(){},getContext:()=>({drawImage(){}})})
globalThis.document={createElement:node}
const card=(id,kind)=>({id,kind,title:id,cost:1,targets:[{ok:true,target:{unit_id:'u'},name:'u'}]})
const S=card('shield','shield'),S2=card('shield2','shield'),W=card('swap','swap'),P=card('partner','partner'),Q=card('partner2','partner'),E=card('evolve','evolve'),L=card('sig','signature')
const names=(cards,page)=>{const r=faceKeys(cards,page);return [Object.fromEntries(Object.entries(r.keys).map(([k,c])=>[k,c.id])),r.pages]}
const play=(cards,...presses)=>{
  const sent=[],hand=new SharedHand((a,v)=>sent.push(v.card_id),1,{paint:()=>true,load:async()=>{}})
  hand.update({id:'f',controls:{active:'u',energy:9,maxEnergy:10,roster:[],cards}},true,{appendChild(){}})
  for(const [p,nav] of presses)hand.input(p,nav)
  return [sent,hand.selection]
}
const shrink=()=>{
  const sent=[],hand=new SharedHand((a,v)=>sent.push(v.card_id),1,{paint:()=>true,load:async()=>{}})
  const deal=cards=>hand.update({id:'f',controls:{active:'u',energy:9,maxEnergy:10,roster:[],cards}},true,{appendChild(){}})
  deal([P,Q,E]);hand.input({},'right');deal([P,Q]);deal([P,Q,S2,S]);hand.input({x:true})
  return sent
}
console.log(JSON.stringify({
  shrink:shrink(),
  all:names([S,P,W,L],0), order:names([W,L,P,S],0), none:names([P,L],0), more:[names([S,P,W,Q,E,S2],0),names([S,P,W,Q,E,S2],1),names([S,P],5)],
  a:play([S,P,W,L],[{a:true}]), b:play([S,P,W,L],[{b:true}]), x:play([S,P,W,L],[{x:true}]), lb:play([S,P,W,L],[{lb:true}]),
  empty:play([P],[{a:true}],[{b:true}]), swap:play([S,P,W],[{a:true}],[{a:true}]), back:play([S,P,W],[{a:true}],[{b:true}]),
  turned:play([S,P,W,Q,E],[{},'right'],[{x:true}]), around:play([S,P,W,Q,E],[{},'right'],[{},'right'],[{x:true}]),
}))
"""


class SharedHandKeys(unittest.TestCase):
    def test_keys_follow_the_kind_of_card(self):
        out = subprocess.run(['node', '--input-type=module', '-e', SCRIPT % json.dumps(MODULE.resolve().as_uri())],
                             capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        r = json.loads(out.stdout)
        self.assertEqual([{'a': 'swap', 'b': 'shield', 'x': 'partner'}, 1], r['all'])
        self.assertEqual(r['all'], r['order'])
        self.assertEqual([{'x': 'partner'}, 1], r['none'])
        self.assertEqual([[{'a': 'swap', 'b': 'shield', 'x': 'partner', 'y': 'partner2'}, 2],
                          [{'a': 'swap', 'b': 'shield', 'x': 'evolve', 'y': 'shield2'}, 2],
                          [{'b': 'shield', 'x': 'partner'}, 1]], r['more'])
        self.assertEqual([[], 'swap'], r['a'])
        self.assertEqual([['shield'], None], r['b'])
        self.assertEqual([['partner'], None], r['x'])
        self.assertEqual([['sig'], None], r['lb'])
        self.assertEqual([[], None], r['empty'])
        self.assertEqual([['swap'], None], r['swap'])
        self.assertEqual([[], None], r['back'])
        self.assertEqual([['evolve'], None], r['turned'])
        self.assertEqual([['partner'], None], r['around'])
        self.assertEqual(['partner'], r['shrink'])


if __name__ == '__main__':
    unittest.main()
