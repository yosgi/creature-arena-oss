"""同屏双人合并对话（web/talk.js）的规则，以及战场页的显存设置。"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

from transport.resources import FILES

WEB = Path(__file__).parents[1] / 'web'


def js(body):
    code = "import * as t from '" + (WEB/'talk.js').as_uri() + "'\nconst out=(()=>{" + body + "})()\nconsole.log(JSON.stringify(out))"
    run = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
    if run.returncode:
        raise AssertionError(run.stderr)
    return json.loads(run.stdout)


TALK = "const T=(rows,stage,ends='',id='a')=>({id,rows:rows.split(''),stage,ends});"


@unittest.skipUnless(shutil.which('node'), 'needs node')
class SharedStage(unittest.TestCase):
    def check(self, expr, want):
        self.assertEqual(js(TALK + 'return ' + expr), want)

    def test_same_talk_follows_the_one_ahead(self):
        self.check("t.sharedStage(T('xyz',0),T('xyz',2))", 2)

    def test_choices_open_after_the_last_line(self):
        self.check("t.sharedStage(T('xy',2,'ok'),T('xy',1,'ok'))", 2)

    def test_needs_both_and_the_same_subject(self):
        self.check("[t.sharedStage(null,T('x',0)),t.sharedStage(T('x',0),null),t.sharedStage(T('x',0),T('x',0,'','b'))]", [-1, -1, -1])

    def test_gym_challenge_is_never_shared(self):
        # 看完就开打：合了的话一个人按确认会替两个人应战。
        self.check("t.sharedStage(T('xy',0,'','gymGreeting'),T('xy',0,'','gymGreeting'))", -1)

    def test_splits_where_the_lines_differ(self):
        self.check("[0,1,2].map(n=>t.sharedStage(T('xyp',n),T('xyq',0)))", [0, 1, -1])

    def test_last_line_is_not_shared_when_the_ends_differ(self):
        self.check("[t.sharedStage(T('xy',0,'give'),T('xy',0,'')),t.sharedStage(T('xy',1,'give'),T('xy',0,''))]", [0, -1])
        self.check("t.sharedStage(T('xy',1),T('xyz',1))", -1)


@unittest.skipUnless(shutil.which('node'), 'needs node')
class PartnerMove(unittest.TestCase):
    def test_team_results_count_for_both(self):
        got = js("return [['tide_opening','continue'],['x','dismiss'],['tide_quest','accept'],['tide_quest','later'],['lamplight','meet_dragon'],['tide','coop']].map(a=>t.partnerMove(...a))")
        self.assertEqual(got, ['same', 'same', 'close', 'same', 'close', 'close'])

    def test_personal_choices_are_never_made_for_the_other(self):
        # 花自己的东西、开自己的对战、伙伴归自己的：对方要自己选。
        got = js("return [['lamplight','give_bread'],['lamplight','keep_bread'],['x','fight'],['x','befriend'],['x','join'],['x','pay'],['x','stay'],['lake','accept'],['x','']].map(a=>t.partnerMove(...a))")
        self.assertEqual(set(got), {''})


CAST = """
const S=(id,name,x,y,o={})=>({id,name,x,y,kind:'story',form:'',...o}), C=n=>n*24+12
const art={imgs:{wild_ampharosIdle:{bounds:{height:40}}},hero(){},sprite(){}}, w=t.watchCast(art)
const at=(who,scene,o={})=>t.speakerAt({who,spot:''},{scene,seen:w.seen,forms:{ampharos:'电龙'},...o})
"""


@unittest.skipUnless(shutil.which('node'), 'needs node')
class Speaker(unittest.TestCase):
    """头上的感叹号要标在真正说话的人头上，找不到就不标。"""

    def test_people_named_like_their_spot(self):
        self.assertEqual([[60, 30], [252, 30], None, None], js(CAST + """
          w.art.hero(7,C(2),C(2));w.art.hero({id:9},C(10),C(2))
          const s={trip:{spots:[S('p','棉婆婆',2,2),S('suyan','馆主宿岩',10,2)]}}
          return ['棉婆婆','宿岩','','没来的人'].map(n=>at(n,s))"""))

    def test_neighbours_are_told_apart(self):
        self.assertEqual([[60, 30], [85, 35], [85, 35], [60, 77]], js(CAST + """
          w.art.hero(8,C(2),C(2));w.art.hero(9,C(2)+25,C(2)+5);w.art.sprite('wild_ampharos',C(2),C(4)+12,0,'Idle',1)
          const s={trip:{spots:[S('ranch_fraud','阿响',2,2),S('lamplight','灯塔下的电龙',2,4,{form:'ampharos'})]}}
          return ['阿响','小芒','路过的旅人','电龙'].map(n=>at(n,s))"""))

    def test_gym_partner_is_not_the_leader(self):
        self.assertEqual([[75, 23], None], js(CAST + """
          w.art.sprite('wild_ampharos',C(2),C(2),0,'Idle',1);w.art.hero(6,C(2)+15,C(2)-7);w.art.sprite('wild_ampharos',C(30),C(2),0,'Idle',1)
          const s={trip:{spots:[S('tide_rematch','潮汐道馆 · 复赛',2,2,{kind:'gym',form:'ampharos'}),S('afeng','站长阿枫',30,2,{kind:'gym',form:'ampharos'})]}}
          return ['海音','阿枫'].map(n=>at(n,s))"""))

    def test_moving_people(self):
        # 居民、跟在身后的阿牧、走过来约战的学徒、正在逃跑的小芒。
        self.assertEqual([[60, 19], [100, 170], None, [50, 4], [900, 870]], js(CAST + """
          w.art.hero(9,900,900)
          const trip={escorts:[['@12',1]],spots:[S('ranch_fraud','阿响',2,2,{flee:{}})]}, escort=i=>i===1&&[100,200]
          return [at('渔夫',{people:[[1,'渔夫',10,2,2]]}),at('阿牧',{trip},{escort}),at('阿牧',{trip}),
            at('禾声',{gymStaff:[{name:'禾声',pos:[50,50],approach:true}]}),at('小芒',{trip})]"""))


class Wiring(unittest.TestCase):
    def test_served(self):
        self.assertTrue(FILES['/talk.js'].exists())

    def test_hidden_boxes_stay_reachable_for_the_pad(self):
        # pad.js 会跳过 visibility:hidden / pointer-events:none 的按钮，藏框只能用透明。
        rule = next(l for l in (WEB/'style.css').read_text().splitlines() if l.startswith('body[data-talk=shared]'))
        self.assertIn('opacity:0', rule)
        self.assertNotIn('visibility', rule)
        self.assertNotIn('pointer-events', rule)

    def test_story_confirm_ignores_the_closed_card(self):
        # 关掉的居民对话卡里还留着同名的 #storyNext：按 document 找会按到它，剧情选项就再也确认不了。
        for name in ('game.js', 'field.js'):
            self.assertNotIn("$('storyNext')", (WEB/name).read_text())

    def test_arena_avoids_the_index_rewrite(self):
        # 少了这一行，Safari 内核对战时每画一次就多占 64 KB，几场后网页被系统结束。
        page = (WEB/'battle.html').read_text()
        self.assertIn("getExtension('WEBGL_provoking_vertex')", page)
        self.assertLess(page.index('FIRST_VERTEX_CONVENTION_WEBGL'), page.index('new Engine('))


if __name__ == '__main__':
    unittest.main()
