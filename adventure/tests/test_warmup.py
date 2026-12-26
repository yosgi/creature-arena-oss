"""Warming up the battlefield (web/warmup.js): when it starts, and how keys are held back and
released.
"""
import json
import subprocess
import unittest
from pathlib import Path

WEB=Path(__file__).resolve().parents[1]/'web'

def steps(*cases):
    base=dict(phase='files',covered=False,held=False,loaded=False,failed=False,fighting=False,since=0,heldFor=0,idleFor=0)
    code="import {nextStep} from './warmup.js';console.log(JSON.stringify(%s.map(c=>nextStep(c))))"%json.dumps([{**base,**c} for c in cases])
    out=subprocess.run(['node','--input-type=module','-e',code],cwd=WEB,capture_output=True,text=True,check=True).stdout
    return [(r['boot'],r['uncover'],r['done']) for r in json.loads(out)]

WAIT=(False,False,False)

class WarmupTest(unittest.TestCase):
    def test_boot_waits_for_files_and_a_painted_curtain(self):
        self.assertEqual([WAIT,WAIT,(True,False,False)],steps(
            dict(covered=True,since=900),dict(covered=True,held=True,since=100),dict(covered=True,held=True,since=400)))

    def test_boots_only_once(self):
        self.assertEqual([WAIT,WAIT],steps(dict(phase='boot',covered=True,held=True,since=900),dict(phase='boot',held=True,idleFor=9999)))

    def test_slow_files_let_the_player_in(self):
        self.assertEqual([(False,True,False)],steps(dict(covered=True,since=12000)))

    def test_curtain_never_stays_when_boot_hangs_or_fails(self):
        self.assertEqual([WAIT,(False,True,False),(False,True,True),(False,True,True)],steps(
            dict(phase='boot',covered=True,since=24000),dict(phase='boot',covered=True,since=25000),
            dict(phase='boot',covered=True,failed=True),dict(phase='boot',covered=True,loaded=True)))

    def test_without_curtain_waits_for_a_still_player(self):
        self.assertEqual([WAIT,(True,False,False),(True,False,False),WAIT],steps(
            dict(held=True,idleFor=300),dict(held=True,idleFor=1500),dict(held=True,heldFor=20000,idleFor=0),dict(idleFor=9000)))

    def test_a_fight_boots_at_once_and_hands_over(self):
        self.assertEqual([(True,True,True),(True,False,True),(False,False,True)],steps(
            dict(covered=True,fighting=True),dict(fighting=True),dict(phase='boot',fighting=True)))

    def test_a_couch_loads_both_arenas_one_after_the_other(self):
        # Starting the second engine at that seat's first own battle froze both players for seconds.
        code='''
          import {pairWarmup} from './warmup.js'
          const make=()=>({log:[],h:false,l:false,f:false,b:false,open(){this.log.push('open')},go(){this.log.push('go')},held(){return this.h},loaded(){return this.l},failed(){return this.f},fighting(){return this.b}})
          const a=make(),b=make(),pages=[a,null],p=pairWarmup(()=>pages),out=[]
          p.open();out.push(p.loaded());pages[1]=b;a.h=true;out.push(p.held());p.go();a.l=true;out.push(p.loaded());b.l=true;out.push(p.loaded())
          const c=make(),d=make(),q=pairWarmup(()=>[c,d]);c.b=true;q.go();out.push([c.log,d.log]);d.b=true;q.go();out.push(d.log)
          c.f=true;out.push(q.failed());d.l=true;out.push(q.loaded())
          console.log(JSON.stringify([a.log,b.log,out]))'''
        out=json.loads(subprocess.run(['node','--input-type=module','-e',code],cwd=WEB,capture_output=True,text=True,check=True).stdout)
        self.assertEqual([['open','go'],['go'],[False,True,False,True,[['go','go'],['go']],['go'],False,True]],out)

    def test_the_rehearsal_is_a_short_battle_the_server_hands_out(self):
        from transport.resources import WEB_FILES
        self.assertIn('battle_rehearsal.json',WEB_FILES)
        packets=json.loads((WEB/'battle_rehearsal.json').read_text())
        self.assertIn('state',packets[0])
        self.assertLess(len(packets),60)

    def run_warmup(self, body):
        stub='''
          const on={};let ticks=[];globalThis.addEventListener=(t,f)=>on[t]=f;globalThis.matchMedia=()=>({matches:true});
          globalThis.location={hostname:'game.test'};globalThis.setInterval=f=>ticks.push(f);globalThis.clearInterval=()=>{ticks=[]};
          const node=()=>({style:{},dataset:{},append(){},setAttribute(){},remove(){this.gone=true},appendChild(c){return c},getContext:()=>({fillRect(){}})});
          globalThis.document={createElement:node,body:node()};
          const e={log:[],isHeld:false,fight:false,open(){this.log.push('open')},go(){this.log.push('go')},held(){return this.isHeld},loaded:()=>false,failed:()=>false,fighting(){return this.fight}};
          const tick=()=>ticks.forEach(f=>f());
          const key=o=>{let stopped=false;on.keydown({...o,stopImmediatePropagation(){stopped=true},preventDefault(){}});return stopped};
          const {createWarmup}=await import('./warmup.js');'''
        out=subprocess.run(['node','--input-type=module','-e',stub+body],cwd=WEB,capture_output=True,text=True,check=True).stdout
        return json.loads(out)

    def test_a_fight_releases_a_parked_engine_while_the_player_is_busy(self):
        self.assertEqual([['open'],['open','go'],['open','go']],self.run_warmup('''
          const w=createWarmup(e,{local:false}),out=[];w.begin();w.begin();e.isHeld=true;w.touch();tick();out.push([...e.log]);
          e.fight=true;tick();out.push([...e.log]);tick();out.push([...e.log]);console.log(JSON.stringify(out))'''))

    def test_curtain_blocks_game_keys_but_not_shortcuts(self):
        self.assertEqual([False,True,False,False,False],self.run_warmup('''
          const w=createWarmup(e,{local:true}),out=[key({code:'KeyF'})];w.begin();out.push(key({code:'KeyF'}),key({code:'KeyR',metaKey:true}));
          e.loaded=()=>true;tick();out.push(w.covered,key({code:'KeyF'}));console.log(JSON.stringify(out))'''))

    def test_online_the_curtain_covers_the_first_arrival_until_the_place_is_seen(self):
        self.assertEqual({'dark': True, 'early': False, 'engine': ['open'], 'seen': False, 'key': False, 'again': False,
                          'idle': ['open'], 'then': ['open', 'go']}, self.run_warmup('''
          let now=0,shown=false;performance.now=()=>now;globalThis.clearInterval=n=>{ticks[n-1]=()=>{}}
          const w=createWarmup(e,{local:false}),r={};w.arrive(()=>shown);w.begin();e.isHeld=true;now=3000;tick()
          r.dark=w.covered&&key({code:'KeyF'});r.engine=[...e.log];shown=true;tick();r.seen=w.covered;r.key=key({code:'KeyF'})
          w.arrive(()=>false);r.again=w.covered;tick();r.idle=[...e.log];now=4600;tick();r.then=[...e.log]
          const v=createWarmup({...e,fighting:()=>false},{local:true});v.arrive(()=>false);r.early=v.covered
          console.log(JSON.stringify(r))'''))

    def test_the_curtain_online_never_stays(self):
        code="import {lifts} from './warmup.js';console.log([{shown:true,since:100},{shown:true,since:400},{shown:false,since:11000},{shown:false,since:12000},{shown:false,since:10,fighting:true}].map(s=>!!lifts(s)).join())"
        out=subprocess.run(['node','--input-type=module','-e',code],cwd=WEB,capture_output=True,text=True,check=True).stdout.strip()
        self.assertEqual('false,true,false,true,true',out)

    def test_only_this_machine_gets_the_curtain(self):
        code="import {isLocal} from './warmup.js';console.log(['127.0.0.1','localhost','[::1]','192.168.1.5','example.test'].map(isLocal).join())"
        out=subprocess.run(['node','--input-type=module','-e',code],cwd=WEB,capture_output=True,text=True,check=True).stdout.strip()
        self.assertEqual('true,true,true,false,false',out)

if __name__=='__main__':
    unittest.main()
