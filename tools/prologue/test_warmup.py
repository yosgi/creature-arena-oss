"""战场预热的时机（web/warmup.js nextStep）和载入开关的接线。"""
import json
import subprocess
import unittest
from pathlib import Path

WEB=Path(__file__).resolve().parent/'web'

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
        self.assertEqual([(False,True,False)],steps(dict(covered=True,since=4000)))

    def test_curtain_never_stays_when_boot_hangs_or_fails(self):
        self.assertEqual([WAIT,(False,True,False),(False,True,True),(False,True,True)],steps(
            dict(phase='boot',covered=True,since=9000),dict(phase='boot',covered=True,since=10000),
            dict(phase='boot',covered=True,failed=True),dict(phase='boot',covered=True,loaded=True)))

    def test_without_curtain_waits_for_a_still_player(self):
        self.assertEqual([WAIT,(True,False,False),(True,False,False),WAIT],steps(
            dict(held=True,idleFor=300),dict(held=True,idleFor=1500),dict(held=True,heldFor=20000,idleFor=0),dict(idleFor=9000)))

    def test_a_fight_boots_at_once_and_hands_over(self):
        self.assertEqual([(True,True,True),(True,False,True),(False,False,True)],steps(
            dict(covered=True,fighting=True),dict(fighting=True),dict(phase='boot',fighting=True)))

    def test_only_this_machine_gets_the_curtain(self):
        code="import {isLocal} from './warmup.js';console.log(['127.0.0.1','localhost','[::1]','192.168.1.5','example.test'].map(isLocal).join())"
        out=subprocess.run(['node','--input-type=module','-e',code],cwd=WEB,capture_output=True,text=True,check=True).stdout.strip()
        self.assertEqual('true,true,true,false,false',out)

if __name__=='__main__':
    unittest.main()
