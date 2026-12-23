// The inn, the central station and the bakery of Maple Bridge, painted like the houses in
// town_homes.js. Their people and games are still drawn by town_rooms.js.
import { shell, shade, noise, mod, PI, DARK, CREAM, GOLD } from './kit.js'
import { leafShape, lantern } from './town_homes.js'
const LEAVES=['#d9572f','#ee8a34','#f3b545','#c23f34']
export const REMADE={
  'room.homing_tent':{
    lights:[[118,34,46],[204,150,44],[48,60,36,'#ffc88a']],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#f3dcb0',paper:'stripe',low:'#b8674a',trim:'#fff0d0',beam:'#7a4634',floor:['boards','#cc905e'],mat:'#c8553a'})
      k.pane(80,20,25,23,'#fff0d0',{cloth:'#d8604a'}); k.pane(157,20,22,23,'#fff0d0',{cloth:'#d8604a'})
      // Guest book on its ledge, keys on hooks.
      r(114,16,36,14,DARK); r(115,17,34,12,'#a9683e'); for(let n=0;n<5;n++) { o(119+n*6.6,20,1,1,GOLD); l(119+n*6.6,20,119+n*6.6,25,GOLD,1); r(117.6+n*6.6,24,3,3,LEAVES[n%4]) } r(112,42,40,4,DARK); r(112,42,40,2.6,'#e0b27a'); poly([[118,42],[121,33],[131.4,34],[131.4,42]],DARK); poly([[146,42],[143,33],[131.4,34],[131.4,42]],DARK); poly([[119.4,41],[122,34],[131,35],[131,41]],'#fffaf0'); poly([[144.6,41],[142,34],[132,35],[132,41]],'#fff2dc'); for(let n=0;n<3;n++) { r(123,36+n*1.8,6,.8,'#8a7a70'); r(134,36+n*1.8,6,.8,'#8a7a70') }
      // Bunk bed with quilts, a ladder and a curtain.
      k.shadow(25,119,46); r(24,32,48,86,DARK); r(25,33,46,84,'#a9683e'); r(25,33,3,84,'#d89a6a'); for(const [y,c,d] of [[42,'#6fa8c8','#fff2d8'],[80,'#e8806a','#ffe0b0']]) { r(28,y,40,30,'#6a3c28'); r(28,y+4,40,24,'#fffaf0'); r(30,y+5,13,10,DARK); r(31,y+6,11,8,'#fffdf4'); r(45,y+4,23,24,c); for(let j=0;j<3;j++) for(let n=0;n<3;n++) if((j+n)%2) r(45+n*7.7,y+4+j*8,7.7,8,shade(c,.3)); r(45,y+4,3,24,d); r(28,y+28,40,3,'#d89a6a') } for(const u of [57,68]) { r(u,36,3,80,DARK); r(u+.6,36,1.8,80,'#f0c890') } for(let n=0;n<8;n++) { r(57,42+n*9.4,14,3,DARK); r(58,42.6+n*9.4,12,1.6,'#f0c890') } for(const u of [27,69]) { o(u,31,3,3,DARK); o(u,31,2,2,GOLD) }
      // Prize shelf: three boards, a fallen leaf garland above.
      k.shadow(190,119,50); r(189,29,52,89,DARK); r(190,30,50,87,'#a56a45'); r(190,30,50,2,'#e0a878'); for(let n=0;n<4;n++) { r(193,34+n*20,44,17,'#5f3a2c'); r(193,34+n*20,44,2,'#4a2a22'); r(190,51+n*20,50,3,'#e0b27a'); r(190,51+n*20,50,1,'#ffe0b0') } for(let n=0;n<3;n++) k.parcel(196+n*14,96+n%2,11,14-n%2,['#d1a066','#e0b880','#c89058'][n],['#e0584a','#5a8ac8','#5fae8a'][n]); for(let n=0;n<8;n++) leafShape(g,194+n*6,28+n%2*2,3.4,n,LEAVES[n%4])
      // Round table with cocoa, unlike chairs; suitcases by the wall.
      k.rug(114,152,52,26,'#c8553a','#f2c88a',{round:true}); o(204,166,37,14,'#1a122838'); o(204,162,36,14,DARK); o(204,159,35,13,'#a9683e'); o(204,157,34,12,'#e0a868'); o(204,157,24,8,'#c8553a'); o(204,157,22,7,'#fff2d8'); for(const x of [192,216]) { r(x-5,146,10,10,DARK); r(x-4,147,8,8,x>200?'#7fb0c8':'#fffaf0'); o(x,148,4,1.8,'#7a4a2c'); o(x-1,147.6,1.6,.8,'#fff'); o(x+6.6,151,2.6,2.6,DARK); o(x+6.6,151,1.2,1.2,'#fff2d8') } for(const [a,b] of [[200,161],[206,162],[204,159]]) { o(a,b,2.6,2,'#a8743a'); o(a,b-.4,2,1.4,'#e8b46a') }
      for(const [x,y,w,h,c] of [[25,149,23,17,'#8a5638'],[27,137,18,12,'#5a7a92']]) { o(x+w/2,y+h,w/2+3,3,'#1a122838'); r(x+w/2-5,y-4,10,5,DARK); k.block(x,y,w,h,c,1.6); r(x+5,y,3,h,shade(c,-.3)); r(x+w-8,y,3,h,shade(c,-.3)); o(x+w/2,y+4,1.6,1.6,GOLD); leafShape(g,x+w/2,y+h*.6,3,.2,LEAVES[1]) }
    },
    live({art,g,k,now}) { for(const [u,c] of [[110,'#f0a04a'],[186,'#e87a5a']]) { const a=Math.sin(now+u)*.05; g.save(); g.translate(u,11); g.rotate(a); lantern(k,0,2,12,13,c); g.restore() } }
  },
  'room.maple_station':{
    lights:[[48,50,44],[210,60,44],[132,130,50]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#ecd9b0',paper:'stripe',low:'#8a3a34',trim:GOLD,beam:'#5a3430',floor:['tiles','#f0e2c4','#d89a78','#c8604e'],mat:'#7a3a32'})
      // Route map: a loop of rails shaped like a maple leaf.
      k.frame(24,19,48,38,'#8a5638',()=>{ r(24,19,48,38,'#24485a'); for(let n=0;n<14;n++) r(26+noise(n,1)*44,21+noise(1,n)*34,1,1,'#4f7f92'); g.strokeStyle=GOLD; g.lineWidth=2.4; g.beginPath(); for(const [a,b] of [[48,24],[52,31],[58,29],[57,35],[64,38],[57,42],[58,48],[51,46],[48,54],[45,46],[38,48],[39,42],[32,38],[39,35],[38,29],[44,31]]) g.lineTo(a,b); g.closePath(); g.stroke() }); for(const [x,y,c] of [[48,24,'#e2563f'],[64,38,'#57b79c'],[48,54,'#d8912c'],[32,38,'#7a5a9a']]) { o(x,y,4,4,DARK); o(x,y,3,3,c); o(x-1,y-1,1,1,'#fff') }
      k.chest(25,76,46,18,'#a9683e',7); for(let n=0;n<3;n++) { r(29+n*14,68,11,10,DARK); r(30+n*14,69,9,8,['#fffaf0','#ffe0a8','#d8ecf0'][n]); r(31+n*14,71,7,1.4,'#c8483c'); r(31+n*14,74,5,1,'#8a7a70') }
      // Frames on the wall, by the young painter.
      for(let n=0;n<4;n++) { const x=86+n*25, y=n%2?22:17; r(x-2,y-2,24,28,DARK); r(x-1,y-1,22,26,'#d8a25a'); r(x-1,y-1,22,1,'#ffe0a0'); r(x,y,20,24,'#fffaf0') }
      // Table of the model train.
      k.chest(188,56,46,38,'#a9683e',14); r(190,57,42,11,'#8fc07a'); k.doors(190,74,42,17,2,'#a9683e'); for(const [u,v] of [[193,60],[228,60]]) { r(u-.6,v,1.4,2,'#6a4334'); poly([[u-3,v],[u,v-7],[u+3,v]],'#3f7a4a') }
      // Waiting bench like a carriage, luggage, a line for queueing.
      k.shadow(170,170,70); r(169,143,72,28,DARK); r(170,144,70,14,'#c8553a'); r(170,144,70,2,'#ff9a7a'); r(170,150,70,1.6,GOLD); for(let n=0;n<4;n++) { r(174+n*17,146,12,8,DARK); r(175+n*17,147,10,6,'#ffe9b8') } r(170,158,70,7,'#e0a868'); r(170,158,70,2,'#ffd8a0'); for(const u of [176,196,216,234]) { o(u,168,3.6,3.6,DARK); o(u,168,1.8,1.8,GOLD) }
      for(const [x,y,w,h,c] of [[25,148,26,18,'#5a7a92'],[29,136,18,12,'#c8964a'],[54,154,17,12,'#8a5638']]) { o(x+w/2,y+h,w/2+2,2.4,'#1a122838'); k.block(x,y,w,h,c,1.4); r(x+4,y,2,h,shade(c,-.3)); r(x+w-6,y,2,h,shade(c,-.3)); o(x+w/2,y+3,1.4,1.4,GOLD) } 
    },
    live({art,g,k,now,s}) { const {r,o,l}=k, m=s.scene.minutes??720; l(150,11,150,16,DARK,2) ; o(196,34,11,11,DARK); o(196,34,9.6,9.6,GOLD); o(196,34,8,8,'#fffaf0'); const a=m/720*PI*2-PI/2, b=m/60*PI*2-PI/2; l(196,34,196+Math.cos(a)*4,34+Math.sin(a)*4,DARK,1.8); l(196,34,196+Math.cos(b)*6.4,34+Math.sin(b)*6.4,DARK,1); const c=mod(now,60)/60*PI*2-PI/2; l(196,34,196+Math.cos(c)*6.6,34+Math.sin(c)*6.6,'#d8483c',.7) }
  },
  'room.maple_bakery':{
    lights:[[59,96,56,'#ff9a4a'],[138,50,44],[215,80,44]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#ffe6bc',paper:'dots',low:'#e0a058',trim:'#fff6e0',beam:'#8a5238',floor:['tiles','#ffe3b4','#f0b878'],mat:'#e59a3c'})
      // Brick oven with loaves on its ledge.
      k.shadow(20,119,78); r(20,22,78,97,DARK); for(let j=0;j<12;j++) for(let n=0;n<6;n++) { const x=22+n*13-(n?(j%2)*5:0), w=Math.min(96-x,n?12:12-(j%2)*5), c=shade('#c2694a',(noise(j,n)-.5)*.36); r(x,24+j*8,w,7,c); r(x,24+j*8,w,1,shade(c,.3)) } r(17,17,84,9,DARK); r(18,18,82,7,'#a85a42'); r(18,18,82,2,'#d88a6a'); for(let n=0;n<4;n++) { o(30+n*18,17,7,4.4,'#7a3e1e'); o(30+n*18,16,6,3.4,'#e0a050'); l(27+n*18,15,32+n*18,14,'#fff0c0',1) }
      g.fillStyle=DARK; g.beginPath(); g.arc(59,96,26,PI,0); g.lineTo(85,118); g.lineTo(33,118); g.fill(); for(let n=0;n<9;n++) { const a=PI+(n+.5)*PI/9; g.save(); g.translate(59+Math.cos(a)*23,96+Math.sin(a)*23); g.rotate(a); r(-3,-3.4,6,6.8,n%2?'#e0a078':'#c8805c'); g.restore() } g.fillStyle='#5a2222'; g.beginPath(); g.arc(59,97,19,PI,0); g.lineTo(78,114); g.lineTo(40,114); g.fill(); for(const u of [48,59,70]) { o(u,113,6,2.6,'#3a1a1a'); o(u,112,5,2,'#8a4a2c') }
      l(104,72,104,104,DARK,3); l(104,72,104,103,'#d8a868',1.6); r(100,100,9,13,DARK); r(101,101,7,11,'#e8c48a')
      // Counter: buy by standing in front of it.
      k.chest(104,42,68,30,'#e8a04a',7); for(let n=0;n<7;n++) r(105+n*9.7,50,5,20,'#fff2d8'); r(106,30,48,12,'#dff4f466'); for(let n=0;n<5;n++) { o(112+n*13,40,6,4.4,'#8a4a22'); o(112+n*13,39,5,3.4,['#e7a24a','#f2c87a'][n%2]); r(110+n*13,37.6,3,1,'#fff0c0') }
      k.frame(121,15,32,15,'#a9683e',()=>{ r(121,15,32,15,'#2f4a42'); for(let n=0;n<3;n++) r(125,17.6+n*4,n===1?16:22,1.4,'#e8f4ea'); leafShape(g,148,25,3.4,.2,'#ee8a34') })
      // Bread shelf, the lowest board for loaves that got too dark.
      k.shelf(190,34,50,108,4,'#a56a45',(i,j,u,v)=>{ if(!j&&i===2) return; const dark=j===3, c=dark?'#6a4030':'#e7a24a', e=dark?'#2f1c18':'#8a4a22'; if(j===1) { r(u-3,v-15,6,15,e); r(u-2,v-14,4,13,c); for(const q of [3,6,9]) l(u-2,v-q,u+2,v-q-2,'#fff0c0',1) } else { o(u,v-5,7,5.4,e); o(u,v-6,6,4.4,c); g.strokeStyle=dark?'#4a2a20':'#a8622c'; g.lineWidth=1.3; g.beginPath(); for(let a=0;a<8;a+=.4) g.lineTo(u+Math.cos(a)*a*.6,v-6+Math.sin(a)*a*.45); g.stroke() } },3)
      // Tasting table, flour sacks, a floury trail of paws.
      k.chest(48,146,48,20,'#fff2dc',10); r(48,156,48,3,'#e2563f'); for(let n=0;n<3;n++) { o(57+n*15,152,6,3,'#c9d3d6'); o(57+n*15,151.4,5,2.2,'#fff'); o(57+n*15,150,3.6,2.6,'#8a4a22'); o(57+n*15,149.4,2.8,1.9,'#e7a24a') }
      for(const [u,v] of [[228,187]]) { o(u,v+3,11,3.4,'#1a122838'); r(u-9,v-16,18,20,DARK); r(u-8,v-15,16,18,'#f4e6c8'); r(u-8,v-15,3,18,'#fffaf0'); r(u-6,v-19,12,5,DARK); r(u-5,v-18,10,3,'#e8d4a8'); leafShape(g,u,v-6,4,.1,'#e0a04a') } for(let n=0;n<7;n++) { const u=196-n*13, v=178+Math.sin(n)*4; g.globalAlpha=.8; o(u,v,2.2,1.6,'#fffaf0'); for(const q of [-2,0,2]) o(u-2.6,v+q,.9,.8,'#fffaf0') } g.globalAlpha=1
    }
  },
}
