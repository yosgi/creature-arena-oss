"""The buttons of each player keep their side of a shared picture until the two have really been the other
way round for some seconds (web/world/couch_sides.js)."""
import unittest

from test_labels import node

PLAY = """
  const {createSides,CHANGE}=await import(url+'world/couch_sides.js')
  // Frames of 50 ms. dx: how far 2P stands to the right of 1P. Returns whether 1P is on the right, by frame.
  const play=(steps)=>{ const side=createSides(), got=[]; let t=0
    for(const [n,dx,more={}] of steps) for(let k=0;k<n;k++) got.push(side(t+=50,more.together??true,[500,300],[500+(typeof dx==='function'?dx(k):dx),300+(more.dy||0)],more))
    return got }
  const swaps=got=>got.slice(1).filter((v,i)=>v!==got[i]).length
"""


class Sides(unittest.TestCase):
    def test_the_first_picture_chooses_and_a_split_by_seats_has_1p_left(self):
        got = node(PLAY + """
          out([play([[1,-30]])[0],play([[1,30]])[0],play([[1,-30,{together:false}]])[0],play([[1,-30],[1,-30,{together:false}]])[1]])""")
        self.assertEqual([True, False, False, False], got)

    def test_sides_change_only_after_seconds_the_other_way_round(self):
        got = node(PLAY + """
          const got=play([[5,30],[200,-60]])
          out([CHANGE,swaps(got),got.indexOf(true)*50-250])""")
        self.assertGreaterEqual(got[0], 3000)
        self.assertEqual(1, got[1])
        self.assertTrue(got[0] <= got[2] <= got[0]+100, got)

    def test_walking_round_each_other_changes_nothing(self):
        got = node(PLAY + """
          const round=play([[5,30],[1200,k=>60*Math.cos(k/12)]])
          const far=play([[5,30],[60,-600],[5,30],[60,-600]])             // 3 s at a time, however far
          const above=play([[5,30],[400,-40,{dy:200}]]), near=play([[5,30],[400,-8]])  // neither way round
          out([round,far,above,near].map(swaps))""")
        self.assertEqual([0, 0, 0, 0], got)

    def test_never_in_a_talk_a_menu_or_a_scene_and_later_with_a_key_down(self):
        got = node(PLAY + """
          const talk=play([[5,30],[400,-60,{open:true}],[200,-60]]), held=play([[5,30],[400,-60,{pressing:true}]])
          out([swaps(talk.slice(0,405)),swaps(talk),talk.slice(405).indexOf(true)*50>=CHANGE-50,swaps(held),held.indexOf(true)*50-250>=CHANGE+2000])""")
        self.assertEqual([0, 1, True, 1, True], got)


if __name__ == '__main__':
    unittest.main()
