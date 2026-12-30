"""In one picture 1P is on the left and 2P on the right. Two halves open the right way round and keep their sides until
the two have walked past each other and gone on walking the other way round (web/world/couch_sides.js)."""
import json
import unittest

from test_labels import WEB, node
from test_split_view import ARRANGE

PLAY = """
  const {createSides,CHANGE,WHOLE}=await import(url+'world/couch_sides.js')
  // Frames of 50 ms. dx: how far 2P is to the right of 1P; walk: both walk on, 5 pixels a frame. Returns
  // whether 1P is on the right, by frame. Two halves, except with `one`.
  const play=(steps)=>{ const side=createSides(), got=[]; let t=0, y=300
    for(const [n,dx,more={}] of steps) for(let k=0;k<n;k++) { if(more.walk)y+=5
      got.push(side(t+=50,more.together??true,[500,y],[500+(typeof dx==='function'?dx(k):dx),y+(more.dy||0)],{apart:true,...more})) }
    return got }
  const swaps=got=>got.slice(1).filter((v,i)=>v!==got[i]).length, walk=true, one={apart:false}
"""


class Sides(unittest.TestCase):
    def test_the_first_picture_chooses(self):
        got = node(PLAY + "out([play([[1,-90]])[0],play([[1,30]])[0],play([[1,-90,{together:false}]])[0]])")
        self.assertEqual([True, False, False], got)

    def test_in_one_picture_the_first_player_is_always_on_the_left(self):
        """Whoever plays with WASD sits on the left: with the menus the other way round each hand had the far side."""
        got = node(PLAY + """
          const past=play([[1,-90,one],[400,-200,{walk,...one}],[50,90,{walk,...one}],[50,-90,{told:true,open:true,...one}],[400,-90,{walk,...one}]])
          // The picture parts and comes together again; with a menu open only when it is closed.
          const back=play([[5,-90,one],[40,-300],[60,-90,one]]), menu=play([[5,-90,one],[40,-300],[60,-90,{open:true,...one}],[5,-90,one]])
          out([past.some(Boolean),back.indexOf(true),(back.lastIndexOf(true)-44)*50,WHOLE,menu.lastIndexOf(true)])""")
        self.assertEqual([False, 5], got[:2])
        self.assertTrue(got[3]-100 <= got[2] <= got[3], got)
        self.assertEqual(104, got[4])

    def test_parting_and_meeting_again_and_again_changes_once_at_most(self):
        got = node(PLAY + """
          const often=(x,y,n)=>Array(8).fill([[n,x],[n,y,one]]).flat()
          // Crossed all the time, and crossing in between; then they stay together.
          const a=play([[60,-90,one],...often(-300,-90,20)]), b=play([[60,90,one],...often(-300,90,20)]), stay=play([[60,-90,one],...often(-300,-90,20),[60,-90,one]])
          out([a,b,stay].map(swaps).concat([stay.at(-1)]))""")
        self.assertEqual([1, 1, 2, False], got)

    def test_nothing_changes_while_both_stand_still(self):
        got = node(PLAY + """
          // Two minutes, wherever they stand; also when they were put there or walked there in a second.
          out([play([[5,30],[2400,-300]]),play([[5,30],[2400,-45]]),play([[5,30],[20,-200,{walk}],[2400,-200]])].map(swaps))""")
        self.assertEqual([0, 0, 0], got)

    def test_sides_change_once_after_walking_past_each_other(self):
        got = node(PLAY + """
          const got=play([[5,30],[400,-90,{walk}]]), rests=play([[5,30],[25,-90,{walk}],[600,-90],[25,-90,{walk}]])
          out([swaps(got),(got.indexOf(true)-5)*50,CHANGE,swaps(rests),rests.indexOf(true)>600])""")
        self.assertEqual(1, got[0])
        self.assertTrue(got[2]-100 <= got[1] <= got[2]+150, got)
        self.assertEqual([1, True], got[3:])

    def test_a_picture_that_parts_opens_the_right_way_round(self):
        """Not while it opens, nor a moment later: the line between the halves would turn all the way round."""
        got = node(PLAY + """
          const past=play([[5,30,one],[20,-90,{walk,...one}],[1,-190,{walk,apart:true}],[400,-300,{walk,apart:true}]])
          const above=play([[5,30,one],[1,-20,{dy:190,walk,apart:true}],[30,-20,{dy:190,walk,apart:true}]])
          const busy=play([[5,30,one],[1,-190,{apart:true,open:true}],[30,-190,{apart:true}]])
          const battle=play([[5,30,one],[9,0,{together:false}],[30,-190,{apart:true}]])
          out([swaps(past),past.indexOf(true),swaps(above),swaps(busy),swaps(battle)])""")
        self.assertEqual([1, 25, 0, 0, 0], got)

    def test_above_one_another_the_first_player_keeps_the_left(self):
        """The upper half was 1P's, a little to the right of 2P, and the menu of 2P stood in its left corner."""
        got = node(PLAY + """
          const up={dy:400}, open=play([[5,30,one],[400,-150,up]]), first=play([[1,-150,up]])
          // From beside to above: once, soon after, also when both stop there; and back again, only by walking.
          const turn=play([[5,-300],[200,-150,up],[200,-300],[60,-300,{walk}]])
          out([open.some(Boolean),first[0],swaps(turn),turn[4],(turn.indexOf(false)-5)*50,turn[404],turn.at(-1)])""")
        self.assertEqual([False, False, 2, True], got[:4])
        self.assertTrue(1900 <= got[4] <= 2100, got)
        self.assertEqual([False, True], got[5:])

    def test_between_the_two_everything_stays(self):
        got = node(PLAY + """
          // They walk on for a minute while the line swings to and fro, never as far as either side.
          const sway=k=>-(270+45*Math.sin(k/7)), up={dy:400,walk}
          out([play([[5,-300],[1200,sway,up]]),play([[5,30],[1200,sway,up]])].map(q=>[swaps(q),q.at(-1)]))""")
        self.assertEqual([[0, True], [0, False]], got)

    def test_walking_round_each_other_changes_nothing(self):
        got = node(PLAY + """
          const round=play([[5,30],[1200,k=>90*Math.cos(k/12),{walk}]])
          const above=play([[5,30],[400,-60,{dy:200,walk}]]), near=play([[5,30],[400,-30,{walk}]])  // neither way round
          out([round,above,near].map(swaps))""")
        self.assertEqual([0, 0, 0], got)

    def test_never_with_a_menu_a_talk_or_a_ball_to_throw(self):
        got = node(PLAY + """
          const talk=play([[5,30],[400,-90,{walk,open:true}],[200,-90,{walk}]])
          out([swaps(talk.slice(0,405)),swaps(talk)])""")
        self.assertEqual([0, 1], got)

    def test_a_battle_or_another_room_keeps_the_sides(self):
        got = node(PLAY + """
          const away={together:false,fight:true}
          out([play([[5,-90],[100,0,away],[2000,-90]]),play([[5,30],[100,0,away],[2000,-90]]),play([[5,0,away],[2000,-90]])].map(q=>[q.at(-1),swaps(q)])
            .concat([[play([[5,-90],[1,0,{together:false,fresh:true}]]).at(-1)]]))""")
        self.assertEqual([[True, 0], [False, 0], [False, 0], [False]], got)

    # Every step: the battle, page or menu of 1P and of 2P, while the map says which side is 1P's (`right`).
    def halves_of(self, steps, right=True):
        source = (WEB/'couch.js').read_text('utf-8')
        code = source[source.index('let swapped = false'):source.index('function frame(now)')]
        return node("""
          const sides=()=>%s, document={body:{hasAttribute:()=>false,toggleAttribute(){}}}
          %s
          const seat=q=>({fight:/^\\d/.test(q),fightId:/^\\d/.test(q)?q:'',menu:['result','menu'].includes(q),joined:true,kind:/^\\d/.test(q)?'wildFight':q==='result'?'wildResult':'field'})
          out(%s.map(([a,b])=>halves(0,false,seat(a),seat(b),null,false)[0]))""" % (json.dumps(right), code, json.dumps(steps)))

    def test_in_a_battle_of_both_the_first_player_is_on_the_left(self):
        """They had walked past each other on the map, and the panels of the battle were the wrong way round."""
        steps = [['', ''], ['7', '7'], ['7', 'result'], ['result', 'result'], ['', 'result'], ['', 'menu'], ['', ''], ['menu', ''], ['7', '']]
        self.assertEqual(['right', 'left', 'left', 'left', 'left', 'left', 'right', 'right', 'right'], self.halves_of(steps))

    def test_two_battles_of_their_own_never_change_the_sides(self):
        """One began or ended while the other went on, and the other jumped to the far half in the middle of it."""
        one = [['', ''], ['', '8'], ['7', '8'], ['7', 'result'], ['7', ''], ['7', '9'], ['result', '9'], ['', '9'], ['', 'result'], ['', '']]
        for steps in (one, [q[::-1] for q in one]):
            self.assertEqual({'right'}, set(self.halves_of(steps)))
            self.assertEqual({'left'}, set(self.halves_of(steps, False)))

    def test_the_map_changes_its_mind_only_after_the_battle(self):
        """The rule of the map may turn over meanwhile, as when a friend drops out of the room for a moment."""
        source = (WEB/'couch.js').read_text('utf-8')
        code = source[source.index('let swapped = false'):source.index('function frame(now)')]
        got = node("""
          let map=true; const sides=()=>map, document={body:{hasAttribute:()=>false,toggleAttribute(){}}}
          %s
          const at=(kind,joined)=>halves(0,false,{fight:kind==='wildFight',fightId:'7',kind,joined:true},{kind:'field',joined},null,false)[0]
          const res=[at('field',true)]; map=false
          out([...res,at('wildFight',false),at('wildFight',true),at('wildResult',true),at('field',true)])""" % code)
        self.assertEqual(['right', 'right', 'right', 'right', 'left'], got)

    def test_the_halves_keep_to_the_sides_of_the_panels(self):
        got = node(ARRANGE+"""
          // Far apart, 1P right of 2P, whose panels are on the right: each trainer is in the half of their panels.
          const p=[1000,600], res=[]
          for(const q of [[500,600],[400,800],[560,350]]) for(const right of [1,0]) { t+=5
            const o=look(p,q,{right}), mid=o.bodies.map(b=>(b[0]+b[2])/2)
            res.push([right?mid[0]<w/2&&mid[1]>w/2:mid[0]>w/2&&mid[1]<w/2, right?o.u[0]>.99:o.u[0]<-.5, Math.min(...clear(o))>3]) }
          // The other way round for the panels while they pass: the line turns, nothing jumps.
          t+=5; let old=null, jump=0; for(let n=0;n<240;n++) { const a=n*Math.PI/240, o=look(p,[1000+400*Math.cos(a),600+200*Math.sin(a)],{right:1},1)
            if(old) jump=Math.max(jump,...o.at.map((q,i)=>Math.hypot(q[0]-old[i][0],q[1]-old[i][1]))); old=o.at }
          out([res.flat().every(Boolean),jump<24,jump])""")
        self.assertEqual([True, True], got[:2], got)


if __name__ == '__main__':
    unittest.main()
