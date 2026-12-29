"""Rules for merging the talks of two players on one screen (web/talk.js), and the graphics memory
setting of the battle page.
"""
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

    def test_a_talk_that_went_on_waits_for_whoever_has_not_read_it(self):
        went = "({...T('vwxyz',4),wentOn:true})"
        self.check("t.goOnFrom("+went+",T('vwxyz',0))", 0)
        self.check("t.goOnFrom(T('vwxyz',0),"+went+")", 0)
        self.check("t.goOnFrom("+went+",{...T('vwxyz',2),wentOn:true})", 2)
        self.check("t.goOnFrom("+went+","+went+")", 4)  # both have read it
        self.check("t.goOnFrom(T('vwxyz',0),T('vwxyz',2))", 2)

    def test_choices_open_after_the_last_line(self):
        self.check("t.sharedStage(T('xy',2,'ok'),T('xy',1,'ok'))", 2)

    def test_waits_until_both_have_seen_the_card_of_a_new_partner(self):
        self.check("[[0,true,false],[0,false,true],[2,true,true],[0,false,false],[-1,true,false]].map(a=>t.waitsForCard(...a))",
                   [True, True, True, False, False])

    def test_needs_both_and_the_same_subject(self):
        self.check("[t.sharedStage(null,T('x',0)),t.sharedStage(T('x',0),null),t.sharedStage(T('x',0),T('x',0,'','b'))]", [-1, -1, -1])

    def test_gym_challenge_is_never_shared(self):
        # Leads straight into a battle: merged, one player's confirmation would accept for both.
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
        # Spending one's own things, starting one's own battle or getting a partner: the other
        # player chooses for themselves.
        got = js("return [['lamplight','give_bread'],['lamplight','keep_bread'],['x','fight'],['x','befriend'],['x','join'],['x','pay'],['x','stay'],['lake','accept'],['x','']].map(a=>t.partnerMove(...a))")
        self.assertEqual(set(got), {''})

    def test_where_each_chooses_alone_nobody_answers_for_the_other(self):
        # Every page that mixes answers for both with answers of one's own (each row: the page, its answers).
        pages = [['bay_carp', ['join', 'feed', 'later']], ['valley_dawn', ['pet', 'join', 'later']],
                 ['bay', ['fight', 'coop', 'later']], ['lamplight', ['photo', 'pet', 'stay']],
                 ['north_bridge', ['ball', 'more']]]
        got = js('return '+json.dumps(pages)+""".map(([id,cmds])=>[t.eachAlone(id,cmds),
          ...cmds.filter(c=>c!=='coop').flatMap(c=>['other','',false].map(held=>t.friendMove(id,c,cmds,held)))])""")
        for page, (alone, *moves) in zip(pages, got):
            self.assertTrue(alone, page)
            self.assertEqual({''}, set(moves), page)

    def test_the_rest_goes_on_as_before(self):
        got = js("""const carp=['join','feed','later'], quest=['accept','later'], fight=['fight','coop']
          return [t.friendMove('bay_carp','join',carp,false),t.friendMove('bay_carp','feed',carp,false),
            t.friendMove('tide_quest','later',quest,'later'),t.friendMove('tide_quest','accept',quest,'later'),
            t.friendMove('tide_quest','later',quest,'accept'),
            t.friendMove('x','coop',fight,'fight'),t.eachAlone('tide_quest',[...quest,'']),
            ...['','later','pet','join'].map(held=>t.friendMove('village','pet',['join','pet','later'],held,true)),
            t.friendMove('x','fight',fight,'coop',true)]""")
        # Joined or fed: the friend's page stays, the server knows what is over. One answer for both: it counts, and
        # a friend who holds another one gives that too, unless it only leaves. An invitation comes in the place of
        # the page. The last five: a talk the friend reads along with (test_couch_talk.py plays it on the pages).
        self.assertEqual(['', '', 'same', 'close', '', 'close', False, 'mirror', 'mirror', 'mirror', '', 'mirror'], got)

    def test_the_host_asks_what_the_friend_is_holding(self):
        host, page = ((WEB/name).read_text(encoding='utf-8') for name in ('couch.js', 'field/dialogue.js'))
        self.assertIn('friendMove(id, cmd, cmds, other.talk()?.holds, heard)', host)
        # A page that changes under the card of a new partner has its rows when the card is gone.
        self.assertIn('drawCaps()', page[page.index('function offerChoices'):page.index('export function choiceCaps')])
        # The friend's answer draws this page anew: what is held is found again by its command.
        paint = page[page.index('function paintStory'):page.index('let quietEnd')]
        self.assertLess(paint.index('const held='), paint.index('picks=holding=null'))
        self.assertIn('holding={at,since:held.since}', paint[paint.index('offerChoices(box'):])


CAST = """
const S=(id,name,x,y,o={})=>({id,name,x,y,kind:'story',form:'',...o}), C=n=>n*24+12
const art={imgs:{wild_ampharosIdle:{bounds:{height:40}}},hero(){},sprite(){}}, w=t.watchCast(art)
const at=(who,scene,o={})=>t.speakerAt({who,spot:''},{scene,seen:w.seen,forms:{ampharos:'电龙'},...o})
"""


@unittest.skipUnless(shutil.which('node'), 'needs node')
class Speaker(unittest.TestCase):
    """The exclamation mark goes above the head of whoever speaks, and nowhere if they are not
    found.
    """

    def test_people_named_like_their_spot(self):
        self.assertEqual([[60, 30], [252, 30], None, None], js(CAST + """
          w.art.hero(7,C(2),C(2));w.art.hero({id:9},C(10),C(2))
          const s={trip:{spots:[S('p','棉婆婆',2,2),S('suyan','馆主宿岩',10,2)]}}
          return ['棉婆婆','宿岩','','没来的人'].map(n=>at(n,s))"""))

    def test_neighbours_are_told_apart(self):
        self.assertEqual([[60, 30], [85, 35], [85, 35], [60, 77]], js(CAST + """
          w.art.hero(8,C(2),C(2));w.art.hero(22,C(2)+25,C(2)+5);w.art.sprite('wild_ampharos',C(2),C(4)+12,0,'Idle',1)
          const s={trip:{spots:[S('ranch_fraud','阿响',2,2),S('lamplight','灯塔下的电龙',2,4,{form:'ampharos'})]}}
          return ['阿响','小芒','路过的旅人','电龙'].map(n=>at(n,s))"""))

    def test_gym_partner_is_not_the_leader(self):
        self.assertEqual([[75, 23], None], js(CAST + """
          w.art.sprite('wild_ampharos',C(2),C(2),0,'Idle',1);w.art.hero(16,C(2)+15,C(2)-7);w.art.sprite('wild_ampharos',C(30),C(2),0,'Idle',1)
          const s={trip:{spots:[S('tide_rematch','潮汐道馆 · 复赛',2,2,{kind:'gym',form:'ampharos'}),S('afeng','站长阿枫',30,2,{kind:'gym',form:'ampharos'})]}}
          return ['海音','阿枫'].map(n=>at(n,s))"""))

    def test_moving_people(self):
        # A resident, Amu walking behind, a student coming over for a battle, and the fleeing
        # Xiaomang.
        self.assertEqual([[60, 19], [100, 170], None, [50, 4], [900, 870]], js(CAST + """
          w.art.hero(22,900,900)
          const trip={escorts:[['@12',1]],spots:[S('ranch_fraud','阿响',2,2,{flee:{}})]}, escort=i=>i===1&&[100,200]
          return [at('渔夫',{people:[[1,'渔夫',10,2,2]]}),at('阿牧',{trip},{escort}),at('阿牧',{trip}),
            at('禾声',{gymStaff:[{name:'禾声',pos:[50,50],approach:true}]}),at('小芒',{trip})]"""))


@unittest.skipUnless(shutil.which('node'), 'needs node')
class About(unittest.TestCase):
    """Whom a talk is about, for the shared picture (world/split_view.js)."""

    def test_the_sleeper_nobody_speaks_for(self):
        got = js(CAST + """
          art.imgs.wild_snorlaxSleep={bounds:{width:36,height:30}}
          w.art.sprite('wild_snorlax',C(5),C(5),0,'Sleep',2);w.art.hero(7,C(9),C(5))
          const scene={trip:{spots:[S('road','山路',5,5,{form:'snorlax'}),S('p','棉婆婆',9,5),S('print','脚印',2,9)]}}
          const c={getTransform:()=>({a:1})}, talks=[{who:null,spot:'road'},{who:'棉婆婆',spot:'p'},{who:null,spot:'print'},{who:null,spot:'gone'}]
          try{t.speakerMarks({...art,oval(){},rect(){},c},0,talks,{scene,seen:w.seen,forms:{}})}catch{}
          return talks.map(q=>t.subjectsOf(q).map(o=>o.box))""")
        snorlax, person, clue, gone = got
        self.assertEqual([[96, 69, 168, 134]], snorlax)
        self.assertEqual([[216, 100, 240, 135]], person)
        self.assertEqual(1, len(clue))
        self.assertEqual([], gone)


class Wiring(unittest.TestCase):
    def test_served(self):
        self.assertTrue(FILES['/talk.js'].exists())

    def test_more_answers_than_keys_are_all_shown(self):
        # The lift has seven floors; the shared box once offered only the first.
        self.assertEqual([['7', 'at1'], ['6', ''], ['5', 'at2'], ['1', '']], js('''
          const make=()=>({kids:[],cls:'',append(x){this.kids.push(x)},classList:{toggle(c,on){if(on)one.cls=c}}})
          let one
          globalThis.document={createElement:()=>one=make()}
          const a={choices:['7','6','5','back','1'],back:3,focus:0}, all=t.grid(a,{...a,focus:2},()=>{})
          return all.kids.map(k=>[k.textContent,k.cls])'''))
        page = (WEB/'field/dialogue.js').read_text(encoding='utf-8')
        self.assertIn("toggle('many',buttons.length>SLOTS.length)", page)

    def test_the_card_of_a_new_partner_comes_before_a_talk_for_both(self):
        host, page = ((WEB/name).read_text(encoding='utf-8') for name in ('couch.js', 'field/dialogue.js'))
        share = host[host.index('function shareTalk'):host.index('function shareTown')]
        # Before the box for both appears or a line goes on, and also when the other page is gone.
        self.assertLess(share.index('if (wait) return talkBox.hide()'), share.index('goOnFrom('))
        self.assertIn('?.talkWaits(false)', share)
        self.assertEqual(1, page.count("dataset.talk='waits'"))
        for start in ('function pressedEarly', 'export const choosing'):  # nothing is pressed or chosen unseen
            self.assertIn('if(waits)', page[page.index(start):][:120])
        keys = (WEB/'game/controller.js').read_text(encoding='utf-8')
        card = keys[keys.index('field.rewardOpen() && field.storyActive()'):][:600]
        self.assertLess(card.index('padBadges(false)'), card.index('return'))  # no hint for the map behind a card

    def test_hidden_boxes_stay_reachable_for_the_pad(self):
        # pad.js skips buttons with visibility:hidden or pointer-events:none, so the box can only
        # be hidden by transparency.
        rule = next(l for l in (WEB/'css/scenes.css').read_text().splitlines() if l.startswith('body:is([data-talk=shared],[data-talk=waits])'))
        self.assertIn('opacity:0', rule)
        self.assertNotIn('visibility', rule)
        self.assertNotIn('pointer-events', rule)

    def test_story_confirm_ignores_the_closed_card(self):
        # A closed resident card still holds an element with the id storyNext. Searching the
        # document would find that one, and story choices could no longer be confirmed.
        for name in [p.relative_to(WEB) for d in ('game', 'field') for p in [WEB/(d + '.js'), *(WEB/d).glob('*.js')]]:
            self.assertNotIn("$('storyNext')", (WEB/name).read_text())

    def test_arena_avoids_the_index_rewrite(self):
        # Without this line Safari's engine takes 64 KB more with every frame of a battle, and the
        # system ends the page after a few battles.
        page = (WEB/'battle.html').read_text()
        self.assertIn("getExtension('WEBGL_provoking_vertex')", page)
        self.assertLess(page.index('FIRST_VERTEX_CONVENTION_WEBGL'), page.index('new Engine('))


if __name__ == '__main__':
    unittest.main()
