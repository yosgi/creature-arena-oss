"""The buttons of each player lie on the side where the player stands, without flicker
(web/world/couch_sides.js)."""
import unittest

from test_labels import node

PLAY = """
  const {createSides}=await import(url+'world/couch_sides.js')
  // Frames of 50 ms. dx: how far 2P stands to the right of 1P. Returns the side of 1P at every frame.
  const play=(steps)=>{ const side=createSides(), got=[]; let t=0
    for(const [n,dx,more,merged=true] of steps) for(let k=0;k<n;k++) got.push(side(t+=50,merged,[500,300],[500+(typeof dx==='function'?dx(k):dx),300],more||{}))
    return got }
  const swaps=got=>got.slice(1).filter((v,i)=>v!==got[i]).length
"""


class Sides(unittest.TestCase):
    def test_side_by_side_for_a_second_puts_the_wrong_side_right(self):
        got = node(PLAY + """
          // merged with 1P on the right, then 1P walks round and stops one cell to the left
          const got=play([[5,-30],[20,k=>-30+3*k],[40,27]])
          out([got[4],got[24],got.at(-1),swaps(got),got.slice(25).indexOf(false)*50])""")
        self.assertEqual([True, True, False, 1], got[:4])
        self.assertTrue(900 <= got[4] <= 1100, got)

    def test_no_flicker_while_walking_or_nearly_above_one_another(self):
        got = node(PLAY + """
          const round=play([[400,k=>30*Math.cos(k/6)]]), above=play([[5,20],[400,k=>k%2?5:4.2],[200,-6],[200,6]])
          const jitter=play([[5,20],[400,k=>-20+(k%2)]])
          out([swaps(round),swaps(above),swaps(jitter)])""")
        self.assertEqual([0, 0, 1], got)

    def test_no_swap_in_a_talk_or_with_a_key_down_and_a_second_after(self):
        got = node(PLAY + """
          out([{open:true},{pressing:true}].map(more=>{const got=play([[5,20],[100,-20,more],[40,-20]]); return [swaps(got.slice(0,105)),swaps(got),got.slice(105).indexOf(true)*50]}))""")
        for during, whole, after in got:
            self.assertEqual((0, 1), (during, whole))
            self.assertGreaterEqual(after, 900)

    def test_far_on_the_wrong_side_swaps_at_once_and_a_menu_keeps_the_split_sides(self):
        got = node(PLAY + """
          out([swaps(play([[5,20],[1,-60]])),play([[3,-200,null,false],[1,-60,{open:true}]]).at(-1),play([[3,-200,null,false],[1,-60]]).at(-1)])""")
        self.assertEqual([1, False, True], got)


if __name__ == '__main__':
    unittest.main()
