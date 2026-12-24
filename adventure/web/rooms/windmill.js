// The inside of the windmill on the windmill meadow. The same house as outside: eight sides, stone
// below and whitewash above. One shaft comes down from the cap and carries the great wheel; it
// drives the stones on the left and, over a small wheel, the hoist for the sacks on the right.
// Everything turns with the sails outside (milling() in maps/windmill_meadow_mill.js).
import { K, Pix, clamp, hash3 } from '../maps/pix.js'
import { milling } from '../maps/windmill_meadow_mill.js'
import { DARK, GOLD, PI, gear, mod, shade } from './kit.js'

const TAU=PI*2, OAK='#a5673c', PALE='#d9a56c', IRON='#6d7884', STONE='#a79a88', WASH='#e9dcc0', LINEN='#f4e6c8'
// Foot of the wall from left to right, and how high it is. The walls lean in like the tower.
const FOOT=[[14,112],[58,72],[206,72],[250,112]], HIGH=66
const AXLE=60, WHEEL=27, STONES=[60,121,37,17], HOIST=[180,190]

function stamp(g,[w,h,ax,ay,paint],x,y) {
  const p=new Pix(w,h,ax,ay), canvas=document.createElement('canvas')
  paint(p,0); canvas.width=w; canvas.height=h
  canvas.getContext('2d').putImageData(new ImageData(p.data,w,h),0,0)
  g.drawImage(canvas,x-ax,y-ay)
}
const foot=x=>{ const n=x<FOOT[1][0]?0:x<FOOT[2][0]?1:2, [a,b]=FOOT[n], [c,d]=FOOT[n+1]; return b+(d-b)*(x-a)/(c-a) }
// Stone up to knee height, whitewash above, worn off here and there; each side has its own light.
const walls=[264,120,0,0,p=>{
  for(let x=14;x<250;x++) {
    const side=x<FOOT[1][0]?0:x<FOOT[2][0]?1:2, base=foot(x), light=[-.9,.2,.5][side], corner=Math.min(...[14,58,206,250].map(q=>Math.abs(q-x)))
    for(let y=Math.max(4,Math.round(base-HIGH));y<base;y++) {
      const up=base-y, course=Math.floor(up/7), stone=Math.floor((x+course*9)/13), seam=mod(up,7)<1||mod(x+course*9,13)===0
      const bare=up<23 || hash3(x>>4,(up|0)>>3,5)<.1 && hash3(x>>1,(up|0)>>1,6)<.8
      let l=light+(bare?3.2+(hash3(stone,course,7)-.5)*1.5-(seam?1.6:0):4.2-(hash3(x>>2,(up|0)>>2,8)<.1?.8:0)-(seam&&hash3(stone,course,9)<.4?.5:0))
      if(up>=22&&up<24) l+=.8
      if(corner<2) l-=1; else if(corner<6) l-=.4
      if(up>HIGH-9) l-=1  // shade below the ceiling
      if(up<3) l-=1
      p.set(x,y,K(bare?STONE:WASH)[clamp(Math.round(l),0,5)])
    }
  }
}]
function boards({r},bottom) {
  for(let j=0;72+j*9<bottom;j++) { let u=14-hash3(j,3,1)*30; for(let n=0;u<250;n++) {
    const w=36+hash3(j,n,2)*34, tone=shade('#c99262',(hash3(n,j,4)-.5)*.2), y=72+j*9
    for(let x=Math.max(14,Math.round(u));x<Math.min(250,u+w);x+=2) if(y+9>foot(x)) { r(x,y,2,9,tone); r(x,y,2,1,shade(tone,.2)); r(x,y+8,2,1,shade(tone,-.28)) }
    if(u>14&&y>foot(u)) { r(u,y,1,9,shade(tone,-.4)); r(u+3,y+3,1,1,shade(tone,-.45)); r(u+3,y+6,1,1,shade(tone,-.45)) }
    u+=w } }
  // Flour gets everywhere: thick around the stones, thin towards the door.
  for(let n=0;n<420;n++) { const a=hash3(n,1,11)*TAU, d=30+hash3(n,2,11)**2*105, x=62+Math.cos(a)*d*1.2, y=124+Math.sin(a)*d*.62; if(x>16&&x<246&&y>foot(clamp(x,14,249))+2&&y<bottom-4) r(x,y,2+hash3(n,3,11)*3,1,hash3(n,4,11)<.5?'#fff6e2aa':'#f6e6c888') }
}
function sack(k,x,y,s=1,band) {
  const {o,r,l}=k
  o(x,y+1,11*s,3.4*s,'#1a122838'); o(x,y-8*s,10.6*s,10*s,DARK); o(x,y-8*s,9.6*s,9*s,shade(LINEN,-.14)); o(x-1.4*s,y-9*s,7.8*s,7.8*s,LINEN); o(x-3.4*s,y-12*s,3.4*s,3.6*s,'#fffaf0')
  r(x-4.6*s,y-23*s,9.2*s,7*s,DARK); r(x-3.6*s,y-22*s,7.2*s,5*s,LINEN); r(x-4.6*s,y-17.4*s,9.2*s,2.4*s,band||'#c8483c')
  o(x+.5*s,y-7*s,3.6*s,3.6*s,shade(band||'#c8483c',.1)); for(const q of [-.5,.5]) l(x+.5*s,y-4.6*s,x+.5*s+q*4*s,y-9*s,LINEN,1)  // an ear of wheat as the mark
}
const window_=[82,18,24,31]

export const WINDMILL={
  'room.windmill':{
    lights:[[94,36,52,'#ffe9b0'],[150,38,40,'#ffcf7a'],[60,60,60,'#ffd894'],[204,140,44,'#ffcf7a']],
    paint(k,map) {
      const {r,o,l,g,poly}=k, exit=map.gates.find(q=>q.kind==='exit'), W=map.rows[0].length*24, H=map.rows.length*24, bottom=exit.y*24, u=exit.x*24
      r(0,0,W,H,'#122631')
      poly([[8,42],[54,1],[210,1],[256,42],[256,bottom-12],[242,bottom+9],[22,bottom+9],[8,bottom-12]],DARK)
      g.save(); g.beginPath(); for(const q of [[14,44],[58,4],[206,4],[250,44],[250,bottom-14],[238,bottom-2],[26,bottom-2],[14,bottom-14]]) g.lineTo(...q); g.closePath(); g.clip()
      r(14,4,236,bottom,'#3a2a2c'); boards(k,bottom); stamp(g,walls,0,0)
      for(const [q,a] of [[3,'30'],[7,'20'],[12,'14']]) poly([...FOOT,...[...FOOT].reverse().map(([x,y])=>[x,y+q])],'#1a1228'+a)
      poly([[14,44],[58,4],[206,4],[250,44],[250,53],[206,13],[58,13],[14,53]],DARK); poly([[14,45],[58,5],[206,5],[250,45],[250,51],[206,11],[58,11],[14,51]],OAK); poly([[58,5],[206,5],[206,6.4],[58,6.4]],PALE)
      g.restore()
      // The window; what is seen through it moves, see live().
      const [a,b,w,h]=window_; o(a+w/2,b+2,w/2+5,11,DARK); o(a+w/2,b+2,w/2+4,10,STONE); r(a-5,b,w+10,h+4,DARK); r(a-4,b,w+8,h+3,STONE); r(a-1,b-1,w+2,h+2,DARK); r(a,b,w,h,'#a8dcef'); r(a-7,b+h+2,w+14,5,DARK); r(a-6,b+h+2,w+12,3.6,shade(STONE,.3))
      k.pot(a+5,b+h+3,'#b8693f',.6); k.flower(a+5,b+h-3,'#e2452f',6); k.flower(a+7,b+h-3,'#ffd36b',5)
      // The account book on its desk.
      k.shadow(118,73,30); r(118,49,30,24,DARK); r(119,50,28,22,OAK); poly([[116,50],[150,50],[146,39],[120,39]],DARK); poly([[118,49],[148,49],[145,40],[121,40]],PALE); poly([[122,48],[125,41],[133,42],[133,49]],'#fffaf0'); poly([[144,48],[141,41],[133,42],[133,49]],'#fff0d4'); for(let n=0;n<3;n++) { r(125.4,43+n*1.7,6,.8,'#8a7a70'); r(135,43+n*1.7,6,.8,'#8a7a70') } r(123,55,20,12,shade(OAK,-.25)); o(133,61,1.5,1.5,GOLD); l(147,39,151,30,DARK,2); l(147,39,151,30,'#fffaf0',1)
      // Stairs along the wall up to the bins; full sacks wait on the landing.
      for(let n=0;n<8;n++) { const x=158+n*7.4, y=68-n*6.6+(x>206?(x-206)*.9:0); r(x-1,y-1,11,6,DARK); r(x,y,9.4,2,PALE); r(x,y+2,9.4,2,OAK); r(x+2,y+5,2,5,'#1a122844') }
      l(156,74,212,24,DARK,5); l(156,73,212,23,OAK,3); for(let n=0;n<5;n++) { const x=160+n*11, y=66-n*9.8; l(x,y,x,y-15,DARK,2.6); l(x,y,x,y-15,PALE,1.2) } l(157,53,211,5,DARK,3.6); l(157,52.6,211,4.6,PALE,1.8)
      // Hooks on the left wall: sieve, scoop, a string of garlic.
      o(30,72,8,8,DARK); o(30,72,7,7,PALE); o(30,72,5,5,'#efe3c8'); for(let n=-4;n<5;n+=2) { l(30+n,68,30+n,76,'#b9a98f',.7); l(26,72+n,34,72+n,'#b9a98f',.7) }
      // Lower wall and the door.
      poly([[8,bottom-13],[14,bottom-13],[26,bottom-2],[238,bottom-2],[250,bottom-13],[256,bottom-13],[242,bottom+8],[22,bottom+8]],DARK); poly([[27,bottom-1],[237,bottom-1],[239,bottom+5],[25,bottom+5]],STONE); for(let x=32;x<236;x+=15) r(x,bottom-1,1,6,shade(STONE,-.35)); r(28,bottom-1,208,1.4,shade(STONE,.4))
      r(u-8,bottom-4,40,14,DARK); r(u-6,bottom-4,36,12,'#f2dca4'); poly([[u-6,bottom-4],[u+30,bottom-4],[u+38,bottom-28],[u-14,bottom-28]],'#ffe9a820'); k.block(u-5,bottom-19,34,13,'#5f8f6a',1); r(u-2,bottom-16,28,7,shade('#5f8f6a',.24)); r(u,bottom-14,24,3,'#5f8f6a')
      // A rag rug and a hollow where everybody walks around the stones.
      o(AXLE,139,46,11,'#1a122830')
    },
    tall:[
      // The stones in their round case on a low stone bed; hopper and shoe above, a chest for flour.
      [143,16,60,92,92,k=>{
        const {o,r,l,poly}=k, [x,y,a,b]=STONES
        o(x,y+7,a+4,b+3,DARK); o(x,y+6,a+3,b+2,shade(STONE,-.2)); for(let n=0;n<17;n++) { const q=n/16*PI, u=x+Math.cos(q)*(a+3), v=y+6+Math.sin(q)*(b+2); l(u,v,u,v-9,shade(STONE,-.5),1) } o(x,y-1,a+3,b+2,shade(STONE,.2))
        o(x,y-3,a,b,DARK); r(x-a,y-24,a*2,21,DARK); for(let u=-a+1;u<a;u++) { const v=Math.sqrt(Math.max(0,1-(u/a)**2))*b, tone=shade(OAK,.26-(u+a)/(2*a)*.55-(mod(u+a,8)<1?.3:0)); r(x+u,y-24,1,21+v-1,tone) }
        for(const v of [-19,-7]) for(let u=-a+1;u<a;u++) r(x+u,y+v+Math.sqrt(1-(u/a)**2)*b-2,1,2.4,shade(IRON,.3-(u+a)/(2*a)*.6))
        o(x,y-24,a,b,DARK); o(x,y-24,a-1.4,b-1,PALE); o(x,y-24,a-5,b-3.4,shade(OAK,.05)); o(x,y-24,14,6,DARK)
        // The spout and the chest it runs into.
        poly([[x+13,y+4],[x+22,y+2],[x+25,y+14],[x+17,y+15]],DARK); poly([[x+14.4,y+5],[x+21,y+3.4],[x+23.6,y+13],[x+18,y+14]],PALE)
        r(x+9,y+13,28,10,DARK); r(x+10,y+14,26,8,OAK); r(x+10,y+14,26,1.4,PALE); o(x+22,y+14,10,2.4,'#fffaf0')
      }],
      // Sacks from the wall to the corner, marked like those on the cart outside.
      [119,186,70,60,52,k=>{ sack(k,201,97,.95,'#4a86a8'); sack(k,222,97,.95); sack(k,212,87,.9,'#d8a24a'); sack(k,236,105,.9,'#4a86a8'); sack(k,200,115,1.05); sack(k,221,117,1.1,'#d8a24a') }],
      // The hoist: an oak frame, two iron wheels that move, a drum with the rope.
      [191,140,130,82,64,k=>{
        const {r,l}=k, y=HOIST[1]
        k.shadow(144,y,74,5); r(146,y-7,70,8,DARK); r(147,y-6,68,5,OAK); r(147,y-6,68,1.4,PALE)
        for(const x of [147,207]) { r(x-1,y-46,10,42,DARK); r(x,y-45,8,40,OAK); r(x,y-45,2.4,40,PALE) }
        r(142,y-51,80,9,DARK); r(143,y-50,78,6.4,OAK); r(143,y-50,78,1.6,PALE); l(155,y-38,161,y-44,DARK,4); l(207,y-38,201,y-44,DARK,4)
      }],
    ],
    live({art,g,k,t,s,put,people}) {
      const {r,o,l,poly}=k, a=milling(t), fast=clamp(milling.speed||0,0,3)
      // Sails pass the window and their shadow runs over the floor.
      const [wx,wy,ww,wh]=window_, blade=n=>mod(a+n*PI/2,TAU), shade_=[0,1,2,3].some(n=>Math.abs(blade(n)-PI/2)<.2)
      // As dark outside as on the map: a night sky with stars, and moonlight on the floor.
      const dark=clamp((Math.abs((s?.scene?.minutes??720)/60-12)-5)/2,0,1), beam=dark>.5?'#9fb4ff':'#ffe9a8'
      put(-50,()=>{
        g.save(); g.beginPath(); g.rect(wx,wy,ww,wh); g.clip()
        o(wx+mod(t*1.6,40)-6,wy+8,8,3,'#ffffffcc'); o(wx+mod(t*1.6+18,44)-8,wy+15,6,2,'#ffffffaa'); o(wx+4,wy+wh+3,17,9,'#e0b84f'); o(wx+22,wy+wh+2,13,7,'#8fbf5a')
        for(let n=0;n<4;n++) { const q=blade(n), c=Math.cos(q), s=Math.sin(q), at=(d,e)=>[wx+12+c*d-s*e,wy-34+s*d+c*e]; poly([at(10,0),at(78,0),at(78,15),at(10,15)],'#f7ead0'); poly([at(4,-2),at(80,-2),at(80,1.4),at(4,1.4)],'#7a4a34'); for(let d=16;d<78;d+=9) poly([at(d,0),at(d+1.4,0),at(d+1.4,15),at(d,15)],'#a5673c') }
        if(dark) { g.globalAlpha=dark*.72; r(wx,wy,ww,wh,'#141c48'); g.globalAlpha=dark; for(const [u,v] of [[4,5],[10,12],[19,7],[15,18]]) r(wx+u,wy+v,1,1,'#fff6d8'); g.globalAlpha=1 }
        g.restore(); r(wx+ww/2-1,wy,2,wh,OAK); r(wx,wy+wh*.45,ww,2,OAK)
        poly([[wx,74],[wx+ww,74],[wx+ww+34,132],[wx+16,132]],beam+(shade_?'0c':dark>.5?'1c':'30'))
      })
      // The shaft from the cap with the great wheel, seen a little from below; over it a small one.
      const rim=(x,y,rx,ry,teeth,turn,h,c)=>{
        o(x,y+h,rx+1.4,ry+1.4,DARK); r(x-rx-1.4,y,rx*2+2.8,h,DARK); o(x,y,rx+1.4,ry+1.4,DARK)
        for(let u=-rx;u<rx;u++) { const v=Math.sqrt(1-(u/rx)**2)*ry; r(x+u,y+v-1,1,h,shade(c,.2-(u+rx)/(2*rx)*.5)) }
        o(x,y,rx,ry,shade(c,.24)); o(x,y,rx*.74,ry*.7,DARK)
        for(let n=0;n<4;n++) { const q=turn+n*PI/2; l(x,y,x+Math.cos(q)*rx*.82,y+Math.sin(q)*ry*.8,DARK,4); l(x,y,x+Math.cos(q)*rx*.82,y+Math.sin(q)*ry*.8,c,2.4) }
        for(let n=0;n<teeth;n++) { const q=mod(turn+n*TAU/teeth,TAU); if(q<PI) { const u=x+Math.cos(q)*rx, v=y+Math.sin(q)*ry; r(u-1.4,v+h-1,Math.max(1,Math.sin(q)*3),4,PALE) } }
      }
      const post=(x,y0,y1,w,turn,c)=>{ r(x-w/2-1,y0,w+2,y1-y0,DARK); r(x-w/2,y0,w,y1-y0,c); r(x-w/2,y0,w*.3,y1-y0,shade(c,.3)); r(x+w*.25,y0,w*.25,y1-y0,shade(c,-.25)); for(let n=0;n<4;n++) { const q=mod(turn+n*PI/2,TAU); if(Math.sin(q)>.1) r(x+Math.cos(q)*w*.45-.5,y0,1,y1-y0,shade(c,-.42)) } }
      put(143.1,()=>{
        const [x,y]=STONES, jog=Math.sin(t*18)*fast*.3
        // The hopper on its trestle shakes the grain into the eye of the stone.
        for(const s of [-1,1]) { l(x+s*19,y-26,x+s*15,y-45,DARK,4); l(x+s*19,y-26,x+s*15,y-45,PALE,2) }
        post(x,-1,y-25,8,a*2.6,OAK); rim(AXLE,WHEEL,38,9,22,a*2.6,6,OAK)
        poly([[x-19+jog,y-50],[x+19+jog,y-50],[x+7+jog,y-31],[x-7+jog,y-31]],DARK); poly([[x-17+jog,y-49],[x+17+jog,y-49],[x+6+jog,y-32],[x-6+jog,y-32]],OAK); poly([[x-17+jog,y-49],[x-9+jog,y-49],[x-3+jog,y-32],[x-6+jog,y-32]],PALE); o(x+jog,y-50,18,4.6,DARK); o(x+jog,y-50,16,3.4,'#eebd49'); o(x-4+jog,y-51,8,1.8,'#ffdf8a'); post(x,y-62,y-51,7,a*2.6,OAK)
        for(let n=0;n<5;n++) { const q=mod(t*2.2+n/5,1); r(x-3+n*1.4,y-31+q*7,1,2,'#ffd873') }
        // Flour runs down the spout, more of it when the wind is strong.
        for(let n=0;n<3+fast*3;n++) { const q=mod(t*1.7+n*.29,1); r(x+17+q*4+mod(n*5,4),y+5+q*9,1.6,2,'#fffdf6') }
        for(let n=0;n<5;n++) { const q=mod(t*.22+n/5,1); g.globalAlpha=.4*Math.sin(q*PI)*Math.min(1,.4+fast*.4); o(x+24+Math.sin(n*4+t*.5)*14,y+10-q*34,3+q*7,2+q*4,'#fffaf0') } g.globalAlpha=1
      })
      put(-40,()=>{ const x=AXLE+51; post(x,-1,12,4,-a*7,IRON); rim(x,WHEEL+1,11,3,8,-a*7,8,PALE); l(x+4,8,HOIST[0]+26,8,DARK,4.4); l(x+4,7.6,HOIST[0]+26,7.6,IRON,2.4); for(let n=0;n<10;n++) r(x+8+mod(n*10+a*9,100),7,3,1,shade(IRON,.5)) })
      put(HOIST[1]+1.2,()=>{
        const y=HOIST[1]-24
        gear(g,170,y,14,a*2.2,IRON,14,.3); gear(g,192,y+3,9,-a*2.2*1.4-.2,'#b98a3a',9,.34)
        // The rope goes up to the shaft under the ceiling and lifts a sack to the bins.
        l(204,9,204,y-19,DARK,2.4); l(204,9,204,y-19,'#e9cf98',1.2); for(let n=0;n<14;n++) r(203.4,mod(n*9-a*14,y-36)+10,1.4,3,'#a07c4a')
        art.glow(155,y-6,11+Math.sin(t*5),'#ffcf7a66'); k.lamp(155,y-6)
      })
      // Whoever stands under the great wheel gets a little flour on the head.
      if(fast>1) for(const [x,y] of people) if(Math.hypot(x-AXLE,(y-120)*1.3)<62) put(y+1,()=>{ for(let n=0;n<3;n++) { const q=mod(t*.8+n/3,1); r(x-7+n*6,y-44+q*18,1.4,1.4,'#fffdf6') } })
    },
  },
}
