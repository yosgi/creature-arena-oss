// The houses of Maple Bridge (furniture cells in server/world/furniture.py): paint() is the baked
// room, tall lists pieces one can stand behind as [sorting line, left, top, width, height, paint],
// live() draws what moves.
import { shell, shade, noise, mod, clamp, steam, gear, PI, DARK, CREAM, GOLD, RED, LEAF } from './kit.js'
const LEAVES=['#d9572f','#ee8a34','#f3b545','#c23f34']
const pop=q=>q<1?1-(1-q)**3:1
export function leafShape(g,x,y,s,a,c) { g.save(); g.translate(x,y); g.rotate(a); g.fillStyle=c; g.beginPath(); for(let k=0;k<10;k++) { const n=-PI/2+k*PI/5, q=(k%2?.42:1)*s; g.lineTo(Math.cos(n)*q,Math.sin(n)*q) } g.closePath(); g.fill(); g.fillRect(-.5,s*.3,1,s*.9); g.restore() }
export function star(g,x,y,s,c) { g.fillStyle=c; g.beginPath(); for(let k=0;k<8;k++) { const n=k*PI/4, q=k%2?s*.3:s; g.lineTo(x+Math.cos(n)*q,y+Math.sin(n)*q) } g.fill() }
// A paper lantern hanging from (x, y); lit 0..1.
export function lantern(k,x,y,w,h,c,lit=1) { const {r,o}=k; o(x,y+h/2,w/2+1,h/2+1,DARK); o(x,y+h/2,w/2,h/2,lit?c:shade(c,-.34)); if(lit) o(x,y+h/2+1,w*.3,h*.34,shade(c,.6)); for(const q of [-.26,.26]) o(x+q*w,y+h/2,.8,h*.44,shade(c,-.25)); r(x-w*.28,y-1,w*.56,3,DARK); r(x-w*.28,y+h-2,w*.56,3,DARK); r(x-.5,y+h+1,1,5,GOLD) }

export const TOWN_HOMES={
  'room.maple_tea':{
    forms:[], lights:[[84,44,46,'#ffc878'],[216,72,50,'#ff9a4a'],[132,150,40]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#efe0be',paper:'plaster',low:'#7c5238',trim:'#5c3a2c',beam:'#5c3a2c',floor:['tatami','#cfc17e'],mat:'#5a7a52'})
      // Round window with a maple branch behind it.
      o(84,32,21,20,DARK); o(84,32,19.4,18.4,'#7c5238'); o(84,32,17,16,'#bfe4e6'); g.save(); g.beginPath(); g.ellipse(84,32,17,16,0,0,7); g.clip(); o(76,47,16,8,'#8fbf7a'); o(96,49,14,9,'#73a868'); l(102,16,80,30,'#5c3a2c',2.4); l(90,24,84,38,'#5c3a2c',1.6); for(let n=0;n<16;n++) leafShape(g,74+noise(n,1)*26,18+noise(1,n)*20,3.4,noise(n,n)*6,LEAVES[n%4]); g.restore(); r(83,16,2,32,'#7c5238'); r(67,31,34,2,'#7c5238')
      // Scroll with the two cups.
      r(118,13,28,3,DARK); r(119,14,26,30,'#8f3b34'); r(122,16,20,26,'#fffaf0'); for(const [u,c] of [[127,'#7a9a8a'],[136,'#c8764a']]) { r(u-3,30,7,6,shade(c,-.3)); r(u-2,30,5,5,c); l(u,27,u+1,23,'#8a8a94',1) } r(125,37,14,1,'#8a7a70'); r(118,43,28,3,DARK)
      // Cups on a wall board, dried herbs.
      r(158,34,50,4,DARK); r(159,34,48,2,'#a9744c'); for(let n=0;n<6;n++) { const u=163+n*8, c=['#5f8f8a','#c8764a','#e8dcc0','#7a5a92','#b5493f','#5a8a58'][n]; r(u-3,27,7,7,DARK); r(u-2,28,5,5,c); r(u-2,28,5,1,shade(c,.4)) }
      for(let n=0;n<3;n++) { const u=222+n*8; l(u,12,u,22,'#5c3a2c',1); for(let q=0;q<5;q++) o(u+(q%2?2:-2),23+q*3,2.4,2.4,n===1?'#c89a4a':'#7f9a5a') }
      // Tea cabinet: thirty little drawers, jars on top.
      k.chest(25,46,46,48,'#8a5638',6); for(let j=0;j<5;j++) for(let n=0;n<5;n++) { r(27+n*8.6,54+j*7.6,8,7,'#4a2c24'); r(28+n*8.6,55+j*7.6,6,5,noise(j,n)>.7?'#b87a4a':'#a4693f'); o(31+n*8.6,57.5+j*7.6,1,1,GOLD) }
      k.jar(33,47,'#6f8f4a',11); k.jar(43,47,'#a4532f',9); k.jar(53,47,'#c9a24a',11); k.jar(63,47,'#58734a',8)
      // Clay stove with the iron kettle.
      k.chest(194,70,45,24,'#b98a62',7); for(const u of [205,227]) { o(u,85,7,5.6,DARK); o(u,86,5.6,4.4,'#5a2222') } for(let n=0;n<4;n++) r(197+n*11,72,7,1,shade('#b98a62',.6))
      o(206,69,11,4,DARK); o(206,62,10.6,8.6,DARK); o(206,61.6,9.4,7.4,'#4a4a56'); o(203,58,4,2.4,'#7d7d8c'); r(202,52,8,2.4,DARK); l(197,57,199,50,DARK,2); l(215,57,213,50,DARK,2); l(199,50,213,50,DARK,2.4); l(215,62,221,57,DARK,3.4)
      k.basket(222,60,14,9)
      // Woven mat and the low table with four cushions.
      k.rug(66,130,132,60,'#a8583c','#e0b070',{fringe:true})
      for(const [u,v,c] of [[84,157,'#3f7f86'],[180,157,'#c8964a'],[112,181,'#6f8f4a'],[152,182,'#b5493f']]) k.cushion(u,v,c)
      o(132,160,38,17,'#1a122833'); o(132,156,37,15,DARK); o(132,154,36,14,'#7a452e'); o(132,151.6,36,13.6,'#a4623c'); o(132,151,31,10.6,'#b8744a'); g.strokeStyle='#93532f'; g.lineWidth=1; for(const q of [12,20]) { g.beginPath(); g.ellipse(128,150.6,q,q*.34,0,.4,5.6); g.stroke() }
      o(132,150,9,5.4,DARK); r(124,144,16,6,DARK); o(132,144.6,8,5.4,'#4f7f6a'); r(125,144,14,4,'#4f7f6a'); o(132,141.6,5.4,2.2,'#7fae94'); o(132,139.4,1.6,1.6,GOLD); l(140,146,145,142,DARK,3.4); l(140,146,144.6,142.4,'#4f7f6a',1.8); l(122,143,118,148,DARK,2)
      k.cup(112,154,'#e8dcc0','#b8683a'); k.cup(156,155,'#c8764a','#b8683a'); k.cup(121,160,'#7fa8a0','#b8683a'); k.cup(147,161,'#e8dcc0','#b8683a'); o(132,160,6,2.4,'#fffaf0'); for(const u of [129,132,135]) o(u,159,1.7,1.5,'#e0a04a')
      // The duck's own corner: flat cushion and the old teapot.
      k.cushion(36,165,'#5a6f9a'); o(56,171,8,2.4,'#1a122840'); o(56,165,8,6.4,DARK); o(56,165,7,5.4,'#c9764a'); o(56,160,4,1.8,'#e09a68'); o(56,158,1.6,1.5,DARK); l(63,165,68,161,DARK,3); l(63,165,67.4,161.4,'#c9764a',1.6); r(51,163,3,1,'#eebd90')
    },
    tall:[[190,212,146,28,50,k=>{ const {r,o,l,g}=k; k.pot(226,190,'#3f6f86',.95); l(226,181,223,170,'#4a2c24',3.4); l(223,170,229,161,'#4a2c24',2.4); for(const [u,v,q] of [[219,166,7],[232,162,7],[225,157,8],[226,168,6]]) { o(u,v,q+1,q*.8+1,'#6b2430'); o(u,v,q,q*.8,'#c2452f') } for(let n=0;n<22;n++) leafShape(g,216+noise(n,2)*20,152+noise(3,n)*18,2.8,n,LEAVES[n%4]) }]],
    live({art,g,k,now,pet,put,since,count}) {
      for(const [u,y,c] of [[170,12,'#ee8a5a'],[48,12,'#f2c26a']]) { const a=Math.sin(now*.9+u)*.05; g.save(); g.translate(u,y); g.rotate(a); lantern(k,0,3,15,17,c); g.restore() }
      steam(art,g,222,56,now,{n:4,rise:26,alpha:.6}); for(const u of [205,227]) { const f=Math.sin(now*9+u); art.oval(u,87,4+f*.5,2.6,'#ff8a3a'); art.oval(u,88,2.4,1.6,'#ffe08a') }
      put(170,()=>{}); pet('psyduck',36,164,{face:7,scale:.86})
      // Leaves come off the little tree.
      const q=mod(now/7,1); if(q<.6) put(200,()=>leafShape(g,226-q*34+Math.sin(q*20)*4,166+q*40,2.8,q*12,LEAVES[Math.floor(now/7)%4]))
      const age=since('home_pour')
      put(172,()=>{ steam(art,g,112,148,now,{n:3,rise:15,size:.7}); steam(art,g,156,149,now+2,{n:3,rise:15,size:.7}) })
      if(age<4) put(173,()=>{
        const u=count('home_pour')%2?112:156, tip=clamp(age*3,0,1)*clamp((1.9-age)*3,0,1)
        if(tip>0) { g.save(); g.translate(u+12,136); g.scale(-1,1); g.rotate(tip*.55); art.oval(0,0,9,7,DARK); art.oval(0,0,8,6,'#4f7f6a'); art.oval(0,-4,5,2,'#7fae94'); art.oval(0,-6.4,1.6,1.6,GOLD); art.line(7,0,13,-4,DARK,3.4); art.line(7,0,12.6,-3.8,'#4f7f6a',1.8); g.restore(); if(tip>.7) art.line(u-1,139,u-1,149,'#c9824a',1.6) }
        g.globalAlpha=clamp(4-age,0,1); steam(art,g,u,149,now,{n:7,rise:34,size:1.2,alpha:.8}); g.globalAlpha=1
        if(age>1.8) { const w=(age-1.8)/2.2; g.globalAlpha=1-w; leafShape(g,u+Math.sin(w*8)*7,140-w*26,3.4,w*6,'#ee8a34'); g.globalAlpha=1 }
      })
    }
  },

  'room.maple_candy':{
    forms:['igglybuff'], lights:[[60,60,50,'#ffb8c8'],[132,60,50],[216,60,46,'#ffc0d8']],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#f9c6cf',paper:'dots',low:'#fff1e2',trim:'#ffffff',beam:'#8a4a52',floor:['tiles','#fff3e4','#f4b9c0','#fbdcd8'],mat:'#e8788a'})
      // Icing along the beam.
      for(let u=14;u<250;u+=11) { const n=5+noise(u,2)*6; r(u,11,11,3,'#fffaf4'); o(u+5.5,13+n*.4,4.6,n*.7,'#fffaf4') }
      k.pane(166,24,20,22,'#ffffff',{sky:'#bfe6f2'})
      // Timetable: a board with a clock and four candies.
      k.frame(116,19,32,24,'#c8785a',()=>{ r(116,19,32,24,'#4a3040'); for(let n=0;n<3;n++) { o(122,24+n*7,2.2,2.2,['#ff9aa8','#ffd36b','#a8e0c8'][n]); r(127,23+n*7,n===1?17:14,1.6,'#fff2e4') } })
      // Jars: three shelves of colour.
      k.shelf(25,24,46,70,3,'#b8665c',(i,j,u,v)=>k.jar(u,v,['#ef5a68','#7fcfa0','#ffd36b','#8fb8ec','#f59a4a','#c79ae0','#ff9ac0','#fff2cf','#6fc8c0','#e8788a','#b8d86a','#e6eef6'][i+j*4],j===1?14:15))
      r(24,18,48,5,DARK); for(let n=0;n<6;n++) r(25+n*8,18,8,4,n%2?'#ffffff':'#e8788a')
      // Candyfloss machine.
      k.chest(194,70,45,24,'#e2566a',6); for(let n=0;n<5;n++) r(197+n*9,78,4,13,'#fff2f0'); o(216,70,20,6.5,DARK); o(216,69,19,5.6,'#dfe8ee'); o(216,69,15,4,'#a9bac6'); for(const u of [199,233]) { o(u,96,4.6,4.6,DARK); o(u,96,3,3,GOLD) }
      r(196,24,2,46,DARK); r(235,24,2,46,DARK); poly([[190,28],[242,28],[236,16],[196,16]],DARK); for(let n=0;n<6;n++) poly([[196.4+n*6.6,17],[203+n*6.6,17],[200+n*8+(n>2?0:0),27],[192+n*8,27]],n%2?'#fffaf4':'#e2566a'); for(let n=0;n<6;n++) o(196+n*8,28,4,3,n%2?'#fffaf4':'#e2566a')
      // Round rug like a mint.
      k.rug(132,146,42,20,'#ef7a88','#fff6ee',{round:true}); for(let n=0;n<8;n++) { const a=n*PI/4; g.strokeStyle='#fff6ee'; g.lineWidth=3; g.beginPath(); g.moveTo(132+Math.cos(a)*8,146+Math.sin(a)*4); g.quadraticCurveTo(132+Math.cos(a+.4)*22,146+Math.sin(a+.4)*10,132+Math.cos(a+.5)*33,146+Math.sin(a+.5)*15); g.stroke() }
      // Pulling table with the ribbon, cut sweets.
      k.chest(25,166,70,28,'#d9c4b8',14); r(27,168,66,10,'#f6ece4'); for(let n=0;n<6;n++) { const c=['#ff9aa8','#fff2e4','#ffd36b'][n%3]; g.strokeStyle=c; g.lineWidth=2; g.beginPath(); for(let u=0;u<34;u+=2) g.lineTo(30+u,171+n+Math.sin(u*.4)*1.4); g.stroke() } for(let n=0;n<8;n++) { r(68+n%4*6,170+(n>>2)*5,4.6,3.6,DARK); r(68.6+n%4*6,170.4+(n>>2)*5,3.4,2.6,['#ff9aa8','#a8e0c8','#ffd36b','#c79ae0'][n%4]) }
      k.doors(27,182,66,10,4,'#d9c4b8','#e8788a')
      // Marshmallow sack.
      o(180,190,17,5,'#1a122838'); o(180,184,16,9,DARK); o(180,183,15,8,'#e6c9a0'); o(180,179,13,5.6,'#fff'); for(let n=0;n<7;n++) o(171+n*3,178+n%2*2,3,2.6,n%2?'#ffe0ea':'#ffffff')
      // Lollipops standing in the corners.
      for(const [u,v,c] of [[86,86,'#8fd0c0'],[178,86,'#ffb04a']]) { l(u,92,u,v-26,'#fff6ee',3); o(u,v-32,11,11,DARK); o(u,v-32,10,10,c); g.strokeStyle='#fffaf4'; g.lineWidth=2.6; g.beginPath(); for(let a=0;a<13;a+=.4) g.lineTo(u+Math.cos(a)*a*.72,v-32+Math.sin(a)*a*.72); g.stroke(); o(u,92,8,3,DARK); o(u,91,7,2.4,'#c8785a') }
    },
    tall:[[190,212,146,28,48,k=>{ const {r,o}=k; o(226,191,10,3,'#1a122840'); r(217,172,18,18,DARK); r(218,173,16,16,'#e2566a'); r(218,173,16,2,'#ff94a0'); r(223,178,6,6,DARK); r(224,179,4,4,'#dfe8ee'); r(222,186,8,3,DARK); o(226,162,11,11,DARK); o(226,162,10,10,'#e4f4f8'); for(let n=0;n<26;n++) { const a=noise(n,3)*PI*2, q=noise(3,n)*7.6; o(226+Math.cos(a)*q,164+Math.sin(a)*q*.8,1.9,1.9,['#ef5a68','#ffd36b','#6fc8a0','#7fa8ec','#c79ae0'][n%5]) } o(222,157,3,4,'#ffffffaa'); r(219,151,14,3,DARK); r(220,151,12,2,'#e2566a') }]],
    live({art,g,k,now,pet,put,since,count,by,people}) {
      // Floss turning in the bowl.
      const f=since('home_floss'), big=f<3?clamp(f/1.5,0,1):0
      for(let n=0;n<9;n++) { const a=now*5+n*.7; g.globalAlpha=.75; art.oval(216+Math.cos(a)*11,67+Math.sin(a)*3,5,2.6,n%2?'#ffb8d0':'#ffd9e6') } g.globalAlpha=1
      if(big) put(96,()=>{ const y=60-big*10; art.line(216,y+14,216,y,'#fff6ee',2); for(const [a,b,q] of [[0,0,10],[-7,3,7],[7,3,7],[-3,-7,7],[5,-5,6]]) { art.oval(216+a*big,y+b*big,q*big+1,q*big*.9+1,'#c8688a'); art.oval(216+a*big,y+b*big,q*big,q*big*.9,'#ffc4da') } art.oval(213,y-6*big,4*big,3*big,'#ffe8f2') })
      // The sweets hop when one is taken.
      const a=since('home_taste'); if(a<1.4) put(140,()=>{ const n=count('home_taste'), c=['#ef5a68','#7fcfa0','#ffd36b','#e8963a'][mod(n-1,4)], q=a/1.4, u=60-q*0, v=88-Math.sin(q*PI)*26+q*8; g.globalAlpha=q>.8?(1-q)*5:1; art.oval(u,v,4.6,4,DARK); art.oval(u,v,3.6,3,c); art.oval(u-1,v-1,1.4,1,'#fff'); for(const s of [-1,1]) art.line(u+s*4,v,u+s*8,v-2*s,c,2.4); g.globalAlpha=1 })
      const breath=(Math.sin(now*1.6)+1)/2; pet('igglybuff',180,181-breath,{scale:.8,phase:now*.3,sort:188})
      const z=mod(now*.4,1); put(400,()=>{ g.globalAlpha=1-z; art.oval(191+z*4,166-z*12,2+z*3.4,2+z*3.4,'#ffffffaa'); g.globalAlpha=1 })
      // Bubbles of sugar over the pulling hooks.
      for(let n=0;n<3;n++) { const u=98+n*34, w=Math.sin(now*1.3+n)*.12; g.save(); g.translate(u,14); g.rotate(w); art.line(0,0,0,9,'#fff',1); const c=['#ff9aa8','#ffd36b','#a8e0c8'][n]; art.oval(0,12,4.4,3.6,DARK); art.oval(0,12,3.6,2.8,c); art.line(-4,12,-8,10,c,2); art.line(4,12,8,14,c,2); g.restore() }
    }
  },

  'room.maple_post':{
    forms:['pidgey'], lights:[[60,56,50],[132,60,46],[204,56,50]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#8fb6a8',paper:'stripe',low:'#3f6a64',trim:'#f0e2bc',beam:'#6a4334',floor:['boards','#c08a58'],mat:'#c8483c'})
      // Pigeonholes, half of them with post.
      k.block(25,20,70,74,'#9a6240',2); for(let j=0;j<5;j++) for(let n=0;n<5;n++) { const u=28+n*13.2, v=24+j*13.6; r(u,v,12,11.6,'#4a2c24'); r(u,v,12,2,'#2f1a1c'); const q=noise(j,n); if(q>.25) for(let m=0;m<(q>.7?3:2);m++) { r(u+1+m*3.4,v+3+m%2,3.4,8.4-m%2,DARK); r(u+1.5+m*3.4,v+3.6+m%2,2.4,7.6-m%2,['#fff6e0','#f2c8b0','#cfe2ee','#ffe08a'][(j+n+m)%4]) } r(u+3,v+10,6,1.6,GOLD) }
      // Stamps in frames.
      k.frame(113,17,38,27,'#a9744c',()=>{ r(113,17,38,27,'#fbf0d8'); const c=['#7fb8d8','#e88a5a','#8fb870','#c8a0d8','#ffd36b','#e87a88']; for(let j=0;j<2;j++) for(let n=0;n<4;n++) { const u=115.4+n*9, v=19+j*12.6; r(u-.6,v-.6,8,10.6,'#fff'); r(u,v,7,9,c[(j*4+n)%6]); if(j+n===0) { o(u+3.4,v+5,3,1.8,'#fff'); o(u+2.4,v+4,1.8,1.6,'#fff') } else if(n%2) leafShape(g,u+3.4,v+4,2.6,n,'#fff6e0'); else o(u+3.4,v+4.4,2,2,'#fff6e0') } })
      k.pane(166,20,0.1,0.1,'#6a4334')
      r(160,16,14,8,'#8fb6a8')
      // Counter under a small roof, with scales, bell and seeds.
      k.chest(169,64,70,30,'#8a5638',8); k.doors(171,75,66,16,5,'#8a5638',GOLD); r(169,18,2,46,DARK); r(237,18,2,46,DARK); r(166,14,76,9,DARK); r(167,15,74,7,'#c8483c'); r(167,15,74,2,'#ee7a62'); r(190,16,28,5,'#fff6e0'); poly([[193,17],[204,20.4],[215,17]],'#c8a070')
      r(178,60,16,4,DARK); r(184,51,3,10,DARK); r(177,50,17,3,DARK); r(178,50,15,2,'#c9d3da'); r(180,44,10,6,'#fff6e0'); r(180,44,10,1,'#c8483c'); o(207,64,6,2,DARK); o(207,61,5.4,4.4,DARK); o(207,61,4.4,3.6,GOLD); r(206,55,2,2.4,DARK); o(225,63,8,3,DARK); o(225,62,7,2.4,'#c8764a'); for(let n=0;n<7;n++) r(220+n*1.6,61+n%2,1,1,'#ffe9a8')
      // Writing desk on a rug.
      k.rug(80,130,104,56,'#3f6f86','#f0d8a0'); k.chest(98,144,68,26,'#a9683e',13); for(const u of [101,157]) r(u,167,6,4,'#6a3c28')
      r(108,146,16,9,'#fffaf0'); r(109,148,11,1,'#8a90a8'); r(109,150,13,1,'#8a90a8'); r(109,152,8,1,'#8a90a8'); r(128,147,13,8,'#f6e4c0'); poly([[128,147],[134.5,152],[141,147]],'#d8b888'); r(146,144,7,7,DARK); r(147,145,5,5,'#2f4a78'); l(150,145,157,136,'#fff6e0',1.6); l(157,136,155,141,'#cfe2ee',2.4); r(156,150,7,5,DARK); r(157,151,5,3,'#e87a88')
      k.stool(84,164,'#c8764a'); k.stool(180,164,'#c8764a')
    },
    tall:[
      [170,22,132,30,40,k=>{ const {r,o}=k; o(36,170,11,3,'#1a122840'); r(34,150,4,20,DARK); r(35,150,2,19,'#a9744c'); r(25,149,22,4,DARK); r(26,149,20,2.4,'#c99a5e'); r(28,166,16,4,DARK); r(29,166,14,3,'#8a5638') }],
      [190,206,152,34,42,k=>{ const {r,o,poly}=k; o(226,191,15,3.4,'#1a122840'); o(220,180,11,11,DARK); o(220,180,10,10,'#c9a878'); poly([[214,172],[226,172],[230,162],[211,162]],DARK); poly([[215,172],[225,172],[228,163],[213,163]],'#e0c498'); for(let n=0;n<4;n++) { r(213+n*3.6,157+n%2*2,5,7,DARK); r(214+n*3.6,158+n%2*2,3.6,6,['#fff6e0','#ffe08a','#cfe2ee','#f2c8b0'][n]) } r(212,170,17,2.4,'#8a5638'); o(233,184,6.6,6.6,DARK); o(233,184,5.6,5.6,'#b8905e'); r(214,179,10,6,'#c8483c'); poly([[214,179],[219,183],[224,179]],'#ffb0a0') }]],
    live({art,g,now,pet,put,since,by,s}) {
      // The clock over the counter's side shows the hour of the game.
      const m=s.scene.minutes??720, a=m/720*PI*2-PI/2, b=m/60*PI*2-PI/2; art.oval(104,30,8.4,8.4,DARK); art.oval(104,30,7.2,7.2,'#fffaf0'); art.line(104,30,104+Math.cos(a)*3.6,30+Math.sin(a)*3.6,DARK,1.6); art.line(104,30,104+Math.cos(b)*5.6,30+Math.sin(b)*5.6,'#c8483c',1)
      const age=since('home_letter')
      if(age<4.2) {
        // Off with the card: round the room, out of the door, and back.
        const q=age/4.2, P=[[36,150],[92,104],[150,96],[190,140],[140,206],[80,180],[36,150]], n=Math.min(5,Math.floor(q*6)), f=q*6-n, [x0,y0]=P[n],[x1,y1]=P[n+1], x=x0+(x1-x0)*f, y=y0+(y1-y0)*f, face=(8+Math.round(Math.atan2(x0-x1,y1-y0)*4/PI))%8
        put(300,()=>{ art.oval(x,y+16,8,2.4,'#1a122840'); art.sprite('wild_pidgey',x,y-12,face,'Walk',.86,now*1.6,false,true); if(q<.72) { art.rect(x-5,y-13,10,7,DARK); art.rect(x-4,y-12,8,5,'#fffaf0'); art.rect(x-1,y-10,2,2,'#e2563f') } })
        if(age<1) put(200,()=>{ for(let n=0;n<5;n++) { const a=n*1.3; g.globalAlpha=1-age; art.rect(132+Math.cos(a)*age*22,140-Math.abs(Math.sin(a))*age*24,3,2,'#fff6e0') } g.globalAlpha=1 })
      } else pet('pidgey',36,151,{face:7,scale:.86,sort:171})
    }
  },

  'room.maple_florist':{
    forms:['hoppip','butterfree'], lights:[[60,60,50],[132,70,56,'#fff2c0'],[204,60,50]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#dcebc4',paper:'stripe',low:'#7fa872',trim:'#fffaf0',beam:'#6f8a5a',floor:['stone','#d8c8a8'],mat:'#6f9a5a'})
      k.pane(84,20,24,24,'#fffaf0',{sky:'#b8e6f0'}); 
      // Small blackboard with three flowers and what they say.
      k.frame(117,18,30,26,'#c99a5e',()=>{ r(117,18,30,26,'#34564a'); for(let n=0;n<3;n++) { const c=['#ffd36b','#fffaf0','#ff9ab0'][n]; o(122,23+n*8,2.6,2.4,c); o(122,23+n*8,1,1,'#8a5638'); r(127,22+n*8,n===1?11:15,1.4,'#e8f4e0') } })
      // Buckets on two steps.
      k.chest(25,58,70,18,'#b8875a',6); k.chest(25,76,70,18,'#a97848',6)
      const bucket=(u,v,c,m)=>{ for(let n=0;n<6;n++) k.flower(u-6+n*2.4,v-6-noise(n,u)*3,c[n%c.length],7+noise(u,n)*6); for(let n=0;n<4;n++) l(u-5+n*3.4,v-6,u-8+n*5,v-13,LEAF,1.6); r(u-7,v-8,14,10,DARK); r(u-6,v-7,12,8,m); r(u-6,v-7,12,2,shade(m,.4)); r(u-4,v-4,1.4,4,shade(m,.3)) }
      bucket(35,61,['#ffd36b','#ffb02e'],'#8fb0c0'); bucket(52,61,['#ff8fa8','#ffc4d4'],'#d8a878'); bucket(69,61,['#b89ae8','#dccaf8'],'#8fb0c0'); bucket(86,61,['#fffaf0','#e8f4ff'],'#c87a5a')
      bucket(35,83,['#f0604a','#ff9a6a'],'#d8a878'); bucket(52,83,['#7fb8f0','#c0e0ff'],'#c87a5a'); bucket(69,83,['#ffa04a','#ffe08a'],'#8fb0c0'); bucket(86,83,['#ef6a9a','#ffd0e0'],'#d8a878')
      // Wrapping counter: paper roll, twelve ribbons, a finished bunch.
      k.chest(169,66,70,28,'#fff2dc',8); for(let n=0;n<7;n++) r(172+n*9.6,77,5,15,n%2?'#bcd8a4':'#f4c4cc'); r(172,30,64,5,DARK); r(173,30,62,3.4,'#b8875a'); for(let n=0;n<12;n++) { const c=['#e2563f','#ff9a4a','#ffd36b','#a8cf6a','#5fae8a','#6fb8c8','#6f8fd8','#9a7ad0','#d88ac8','#ff9ab0','#fffaf0','#b88a5a'][n]; const u=177+n*5; o(u,38,2.6,4.4,DARK); o(u,38,1.9,3.6,c); l(u,41,u+(n%2?1:-1),46+n%3*3,c,1.2) }
      o(182,63,8,3.6,DARK); r(174,56,17,7,DARK); r(175,57,15,5,'#e8c9a0'); r(175,57,15,1.4,'#f8e4c4'); poly([[210,68],[232,68],[226,52],[216,52]],DARK); poly([[211.4,67],[230.6,67],[225,53],[217,53]],'#ffe9d8'); for(let n=0;n<8;n++) { const u=214+n*2, v=50-noise(n,7)*7; o(u,v,3.2,3,shade('#ff8fa8',-.3)); o(u,v,2.5,2.3,['#ff8fa8','#ffd36b','#fffaf0'][n%3]) } r(216,59,10,2.4,'#e2563f')
      // Bed of seedlings; the special one is drawn live.
      k.crate(25,157,46,16,'#a9744c'); r(27,155,42,9,DARK); r(28,156,40,7,'#5a3a2c'); for(const u of [33,63]) { l(u,160,u,153,'#5a8a4a',1.6); o(u-3,152,3,1.8,'#7fb85a'); o(u+3,151.6,3,1.8,'#8fc86a') }
      // Path of petals, a pot rack with ivy.
      for(let n=0;n<26;n++) { const u=90+noise(n,4)*110, v=122+noise(4,n)*66; g.globalAlpha=.85; o(u,v,1.8,1.1,['#ff9ab0','#ffd36b','#fffaf0'][n%3]); g.globalAlpha=1 }
      k.basket(100,176,20,12); for(let n=0;n<7;n++) k.flower(103+n*2.4,178,['#ffd36b','#fffaf0','#ff8fa8'][n%3],6+n%3*2)
      o(152,190,7,2.4,'#1a122840'); r(147,178,11,12,DARK); r(148,179,9,10,'#6fa8b8'); r(148,179,9,2,'#a8d8e0'); l(157,184,165,178,DARK,3); l(157,184,164.4,178.4,'#6fa8b8',1.6); o(152,177,3,3.4,DARK)
    },
    tall:[[190,164,150,34,46,k=>{ k.pot(180,190,'#c87a4a',1.05); k.fern(180,181,.55,'#6fae5a') }],
      [167,212,126,28,44,k=>{ const {r,o}=k; k.pot(226,166,'#d8a24a',.9); for(const [u,v,w,h] of [[226,148,7,11],[217,147,3.4,6],[235,144,3.4,6]]) { o(u,v,w+1,h+1,'#254a34'); o(u,v,w,h,'#5f9a5a'); o(u-w*.3,v-h*.1,w*.3,h*.7,'#8fc47a') } r(217,152,5,3,'#5f9a5a'); r(230,149,5,3,'#5f9a5a'); for(let n=0;n<9;n++) r(221+n%3*5,140+Math.floor(n/3)*7,1.4,1,'#fff6d8'); o(231,137,3,2.6,'#c8486a'); o(231,136.6,2,1.8,'#ff9ac0') }]],
    live({art,g,k,now,h,pet,put,since}) {
      const {o,l}=k, age=since('home_seedling'), n=h.seedling||0, w=Math.sin(now*1.5)*1.2+(age<2?Math.sin(age*9)*2*(1-age/2):0)
      // The seedling: sprout, leaves, bud, evening flower.
      put(150,()=>{ const x=48, y=161, H=[6,13,20,26][n]; l(x,y,x+w,y-H,'#4f8a4a',2); if(n>0) for(const s of [-1,1]) { o(x+s*5+w*.4,y-H*.45,5,2.4,'#4f8a4a'); o(x+s*5+w*.4,y-H*.45-.6,4.2,1.7,'#8fc86a') } else { o(x-2.6,y-6,2.6,1.6,'#8fc86a'); o(x+2.6,y-6.4,2.6,1.6,'#8fc86a') }
        if(n===2) { o(x+w,y-H-2,3.8,5,'#7a4a8a'); o(x+w,y-H-1,3,3.8,'#e88a9a') }
        if(n>=3) { art.glow(x+w,y-H,20,'#ffb08a55'); for(let q=0;q<8;q++) { const a=q*PI/4+Math.sin(now)*.05; o(x+w+Math.cos(a)*5.6,y-H-1+Math.sin(a)*5,3.8,3.2,q%2?'#f08a6a':'#c878b0') } o(x+w,y-H-1,3.2,3,GOLD) } })
      if(age<1.9) put(151,()=>{ const q=clamp(age*3,0,1)*clamp((1.9-age)*4,0,1); g.save(); g.translate(70,128); g.rotate(-q*.5); art.rect(-7,-6,13,11,DARK); art.rect(-6,-5,11,9,'#6fa8b8'); art.rect(-6,-5,11,2,'#a8d8e0'); art.line(-6,0,-14,-5,DARK,3.4); art.line(-6,0,-13.6,-4.8,'#6fa8b8',1.8); g.restore(); if(q>.6) for(let m=0;m<9;m++) { const z=mod(age*2+m/9,1); art.rect(56-m%3*4,126+z*28,1.4,3,'#a8e0f4') } })
      if(n>=3 && age<3) put(400,()=>{ for(let m=0;m<10;m++) { const a=m*PI/5+age; g.globalAlpha=1-age/3; star(g,48+Math.cos(a)*age*14,132+Math.sin(a)*age*10,3,['#ffd36b','#ff9ac0'][m%2]) } g.globalAlpha=1 })
      pet('hoppip',180,181,{scale:.8,lift:Math.max(0,Math.sin(now*1.3))*5,sort:191})
      // One butterfly guest that never leaves.
      const a=now*.32, x=132+Math.cos(a)*78, y=112+Math.sin(a*2)*24; put(500,()=>art.sprite('wild_butterfree',x,y,Math.cos(a+PI/2)<0?2:6,'Walk',.62,now*1.4,false,true))
      for(const [u,c] of [[150,'#ff8fa8'],[164,'#ffd36b'],[72,'#b89ae8']]) { const b=Math.sin(now*.8+u)*.06; g.save(); g.translate(u,12); g.rotate(b); l(-5,0,-4,8,'#6f5a40',1); l(5,0,4,8,'#6f5a40',1); k.bush(0,15,.62,'#6fae5a',c); g.restore() }
    }
  },

  'room.maple_stars':{
    forms:['umbreon'], lights:[[96,30,46,'#a8b8ff'],[48,60,40],[204,170,30,'#ffe08a'],[216,60,34]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#34406e',paper:'plaster',low:'#28305a',trim:'#c8a45a',beam:'#4a3a5e',floor:['boards','#5a5a8c'],mat:'#c8a45a'})
      for(let n=0;n<34;n++) { const u=18+noise(n,1)*226, v=13+noise(1,n)*32; if(noise(n,n)>.8) star(g,u,v,2.6,'#ffe9a8'); else r(u,v,1,1,'#dfe6ff') }
      // Arched window onto the sky; stars twinkle live.
      o(90,26,24,17,DARK); r(66,26,48,21,DARK); o(90,26,22.4,15.4,'#c8a45a'); r(67.6,26,45,19,'#c8a45a'); o(90,26,20,13,'#16204c'); r(70,26,40,17,'#16204c'); o(90,46,24,7,'#2a3a72'); 
      // Star chart.
      k.frame(119,17,27,27,'#c8a45a',()=>{ r(119,17,27,27,'#f0e6c8'); o(132.5,30.5,12,12,'#24305e'); g.strokeStyle='#8fa0d8'; g.lineWidth=.8; for(const q of [4,8]) { g.beginPath(); g.arc(132.5,30.5,q,0,7); g.stroke() } for(let n=0;n<13;n++) r(124+noise(n,8)*17,22+noise(8,n)*17,1.4,1.4,'#ffe9a8') })
      // Book piles and a globe.
      k.books(158,46,28,3,13); r(156,46,32,3,'#c8a45a')
      for(let q=0;q<2;q++) for(let n=0;n<(q?4:7);n++) { const u=197+q*22+noise(n,q)*3, v=90-n*5.4; r(u-1,v-1,19,6.4,DARK); r(u,v,17,4.4,['#b5493f','#3f7f86','#c8964a','#6f5a9a','#5a8a58'][(n+q)%5]); r(u+14,v+.6,3,3.2,'#f0e6c8') } o(228,61,8,8,DARK); o(228,61,7,7,'#5f9ac8'); o(225,59,3,2.6,'#8fc47a'); o(231,64,2.6,2,'#8fc47a'); r(224,69,8,3,'#c8a45a')
      // Round rug of the sky, platform under the telescope.
      k.rug(132,150,74,40,'#28305a','#c8a45a',{round:true})
      for(const pts of [[[70,150],[84,136],[100,130]],[[164,184],[180,172],[190,158]]]) { g.strokeStyle='#ffe9a866'; g.lineWidth=1; g.beginPath(); for(const [u,v] of pts) g.lineTo(u,v); g.stroke(); for(const [u,v] of pts) star(g,u,v,3,'#ffe9a8') }
      o(132,157,37,14,DARK); o(132,154,36,13.4,'#6f5a78'); o(132,152,34,12,'#8a7494')
      // Day bed.
      o(48,218,1,1,'#0000'); k.block(25,196,46,17,'#4a3a5e',1); r(26,197,44,14,'#4f6fb0'); r(26,197,12,14,'#fffaf0'); o(32,204,3.4,3.4,'#ffd36b'); for(let n=0;n<5;n++) star(g,43+n*6,202+n%2*5,2.4,'#ffe9a8'); r(38,197,2,14,'#8fa8e0')
    },
    tall:[[160,92,82,84,80,k=>{ const {r,o,l,g,poly}=k // telescope, eyepiece to the left
      for(const u of [117,147]) { l(132,132,u,157,DARK,5); l(132,132,u,157,'#a9744c',2.6) } l(132,130,132,158,DARK,5); l(132,130,132,157,'#c08a5a',2.6); o(132,130,6,5,DARK); o(132,130,4.6,3.8,GOLD)
      g.save(); g.translate(132,122); g.rotate(-.5); r(-32,-8,64,16,DARK); r(-31,-7,62,14,'#c8a45a'); r(-31,-7,62,4,'#f2d898'); r(-31,4,62,3,'#97713c'); r(27,-11,11,22,DARK); r(28,-10,9,20,'#e0c078'); r(28,-10,9,5,'#fff0c0'); o(37,0,3,9,'#a8d8f0'); r(-38,-5,8,10,DARK); r(-37,-4,7,8,'#6f5a78'); r(-43,-3,6,6,DARK); r(-14,-8.6,5,17,'#97713c'); r(12,-8.6,5,17,'#97713c'); r(-8,-9,18,18,'#c8483c'); for(let n=0;n<4;n++) r(-8+n*5,-9,2,18,'#ee8a72'); g.restore(); r(134,132,7,14,DARK); r(135,132,5,13,'#c8483c'); r(135,142,5,1.4,'#ee8a72') }]],
    over:{home_scope:78},
    live({art,g,k,now,pet,put,since,count}) {
      const {o,l,r}=k
      for(let n=0;n<16;n++) { const v=Math.sin(now*(1+noise(n,3)*2)+n*3); g.globalAlpha=.55+v*.45; art.rect(72+noise(n,5)*36,17+noise(5,n)*25,n%4?1:2,n%4?1:2,'#fff6d8') } g.globalAlpha=1; art.oval(101,25,4.6,4.6,'#fff2b8'); art.oval(99,24,4,4,'#16204c')
      const m=mod(now/9,1); if(m<.08) art.line(74+m*420,16+m*120,68+m*420,13+m*120,'#fffbe0',1.2)
      // Orrery.
      o(48,93,14,3.4,'#1a122840'); r(46,70,4,22,DARK); r(47,70,2,21,GOLD); o(48,92,10,3,DARK); o(48,91,9,2.4,'#c8a45a'); g.strokeStyle='#c8a45a'; g.lineWidth=1.3; for(const [a,b] of [[20,7],[13,4.6],[7,2.6]]) { g.beginPath(); g.ellipse(48,64,a,b,-.12,0,7); g.stroke() } art.glow(48,64,14,'#ffd36b66'); o(48,64,5,5,'#ffb83a'); o(46.6,62.6,2,2,'#fff2b8')
      for(const [a,b,v,q,c] of [[20,7,.4,3.4,'#7fb8e0'],[13,4.6,.8,2.6,'#e88a6a'],[7,2.6,1.9,1.7,'#dfe6ff']]) { const n=now*v+a; o(48+Math.cos(n)*a,64+Math.sin(n)*b,q+1,q+1,DARK); o(48+Math.cos(n)*a,64+Math.sin(n)*b,q,q,c) }
      const glow=.5+.5*Math.sin(now*1.4); put(180,()=>art.glow(204,178,30,'#ffe08a'+Math.round(40+glow*70).toString(16).padStart(2,'0'))); pet('umbreon',204,187,{face:1,scale:.84,phase:now*.5})
      // What the telescope shows, as a round picture over it.
      const age=since('home_scope')
      if(age<6.5) put(9000,()=>{
        const q=pop(clamp(age*2.4,0,1))*clamp((6.5-age)*2.4,0,1), x=190, y=112, R=40*q, n=mod(count('home_scope')-1,3)
        if(R<2) return
        g.save(); g.globalAlpha=.3*q; g.fillStyle='#fff6c8'; g.beginPath(); g.moveTo(166,102); g.lineTo(x-R*.7,y-R*.7); g.lineTo(x-R*.7,y+R*.7); g.fill(); g.globalAlpha=1; o(x,y,R+4,R+4,DARK); o(x,y,R+3,R+3,GOLD); o(x,y,R,R,'#111a44'); g.beginPath(); g.arc(x,y,R,0,7); g.clip(); g.translate(x,y); g.scale(q,q)
        for(let m=0;m<40;m++) { g.globalAlpha=.3+.4*Math.abs(Math.sin(now+m)); art.rect(-40+noise(m,2)*80,-40+noise(2,m)*80,1,1,'#cfd8ff') } g.globalAlpha=1
        const [P,E]=[[ [[-14,-8],[12,-8],[17,10],[-17,10],[22,-4],[31,-14],[-20,-2],[-27,4],[-19,8],[0,-14],[0,-20]], [[0,1],[1,2],[2,3],[3,0],[2,4],[4,5],[0,6],[6,7],[7,8],[0,9],[9,1],[9,10]] ],
          [ [[-34,8],[-25,2],[-16,6],[-7,-1],[2,4],[11,-4],[20,0],[29,-8],[29,2],[33,-14]], [[0,1],[1,2],[2,3],[3,4],[4,5],[5,6],[6,7],[7,8],[7,9]] ],
          [ [[-9,-16],[-9,-2],[-17,14],[-2,14],[-1,-4],[9,-16],[9,-2],[2,14],[17,14],[1,-5]], [[0,1],[1,2],[1,3],[1,4],[5,6],[6,7],[6,8],[6,9],[4,9]] ]][n]
        const seen=clamp((age-.6)*4.5,0,E.length); E.forEach(([a,b],m)=>{ const f=clamp(seen-m,0,1); if(f>0) art.line(P[a][0],P[a][1],P[a][0]+(P[b][0]-P[a][0])*f,P[a][1]+(P[b][1]-P[a][1])*f,'#9fb8ff',1) })
        P.forEach(([a,b],m)=>star(g,a,b,3+Math.sin(now*3+m)*.8,'#fff2b8')); g.restore()
      })
    }
  },

  'room.maple_flats':{
    forms:[], lights:[[48,60,44],[132,50,50],[216,70,50,'#ffd9a0'],[204,176,30]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#f0cf9a',paper:'stripe',low:'#a85a44',trim:'#fff2d8',beam:'#6a4334',floor:['tiles','#ecdcc0','#c98f74','#e2c8a8'],mat:'#5a7a92'})
      // Nine mailboxes; a sock hangs out of 203.
      k.block(114,15,36,30,'#6f8f9a',1.6); for(let j=0;j<3;j++) for(let n=0;n<3;n++) { const u=116+n*11.4, v=17+j*9; r(u,v,10,8,DARK); r(u+.8,v+.8,8.4,6.4,['#d8604e','#f0b85a','#7fb08a','#8fa8d8','#e8dcc0','#c88ab0','#f0b85a','#7fb08a','#d8604e'][j*3+n]); r(u+2.4,v+2.4,5,1.4,DARK); o(u+7.6,v+5.4,.8,.8,GOLD) } r(141,30,3,6,'#fffaf0'); r(141,35,5,2.6,'#fffaf0'); r(141,31,3,1,'#c8483c')
      // Doorbells with name plates.
      k.block(76,20,18,34,'#c8a45a',1.4); for(let n=0;n<4;n++) { r(79,23+n*7.6,8,5,'#fffaf0'); r(80,25+n*7.6,5,1,'#8a7a70'); o(90,25.6+n*7.6,2,2,DARK); o(90,25.4+n*7.6,1.4,1.4,'#e8604e') }
      // Shoe rack.
      k.shelf(25,60,46,34,3,'#a9744c',(i,j,u,v)=>{ const c=['#c8483c','#3f6f86','#f0b85a','#6f8f4a','#8a5a92','#e8dcc0','#4a4a56','#e88a9a'][(i+j*3)%8]; r(u-5,v-5,5,5,DARK); r(u-4.4,v-4.4,3.6,3.6,c); r(u-5,v-2,9.4,2.6,DARK); r(u-4.4,v-2,8,1.7,c); r(u-4.4,v-.6,8,.8,'#fff') },3)
      k.pot(34,59,'#7fa8a0',.7); k.bush(34,52,.62,'#6fae5a','#ff9ab0'); r(48,44,16,15,DARK); r(49,45,14,13,'#fff6e0'); r(51,47,10,1,'#8a7a70'); r(51,50,8,1,'#8a7a70'); r(51,53,9,1,'#8a7a70'); o(56,45,1.4,1.4,'#c8483c')
      // Umbrella stand.
      r(100,78,12,16,DARK); r(101,79,10,14,'#5a7a92'); r(101,79,10,2,'#9ab8c8'); for(const [u,c] of [[103,'#e2563f'],[106,'#ffd36b'],[109,'#7fb08a']]) { l(u,80,u-2,62,DARK,3); l(u,80,u-2,64,c,1.8); o(u-2,61,1.6,1.6,'#8a5638') }
      // Stairs up to the flats.
      r(192,13,50,106,DARK); r(193,14,48,104,'#d8b484'); r(193,14,48,20,'#6a4334'); for(let n=0;n<11;n++) { const v=112-n*8.4, w=40-n*1.1; r(216-w/2+2,v-2.6,w,8.6,shade('#c08a58',-.05*n)); r(216-w/2+2,v-2.6,w,2,shade('#f0c890',-.05*n)); r(216-10+2,v-2.6,20,8.6,shade('#c8483c',-.05*n)); r(208,v-2.6,20,1.6,shade('#ee8a72',-.05*n)) }
      l(196,112,199,24,DARK,5); l(196,112,199,24,'#a9683e',3); l(195.4,112,198.4,24,'#e0a868',1); for(let n=0;n<8;n++) l(196+n*.3,108-n*11,196+n*.3,118-n*11,'#fff2d8',1.4); o(196,110,4,4,DARK); o(196,110,3,3,GOLD)
      // Washing machine with a basket of laundry.
      k.chest(25,132,30,34,'#e8eef0',7); r(28,142,10,3,'#8fa8b0'); o(47,143.6,1.8,1.8,'#e2563f'); o(40,155,10.6,10,DARK); o(40,155,9.4,8.8,'#b8c8d0'); k.basket(57,154,14,12); o(61,154,5,3,'#fffaf0'); o(67,153,4,3,'#7fb8d8'); r(27,126,10,8,DARK); r(28,127,8,6,'#7fcfa0'); r(29,123,5,4,DARK); r(30,124,3,3,'#fff')
      k.rug(98,152,58,34,'#5a7a92','#f0d8a0')
    },
    tall:[[190,166,152,78,42,k=>{ const {r,o}=k; k.shadow(169,191,70); r(168,160,72,30,DARK); r(169,161,70,16,'#7f9a5a'); r(169,161,70,3,'#b0c88a'); for(const u of [192,215]) r(u,163,1,13,'#5f7a42'); r(169,176,70,8,'#94b06c'); r(169,176,70,2,'#c0d898'); r(169,183,70,3,'#5f7a42'); for(const u of [166,234]) { r(u,166,8,22,DARK); r(u+1,167,6,20,'#8aa662'); r(u+1,167,6,2,'#b8d08e') } for(const u of [171,230]) r(u,187,5,4,DARK); r(177,165,11,11,DARK); r(178,166,9,9,'#e8a04a'); r(178,166,9,2,'#ffd08a'); r(196,177,16,5,'#c8d8e0'); o(204,175,6,2.6,'#e2563f'); r(218,163,12,13,DARK); r(219,164,10,11,'#c8604e'); r(221,166,6,1,'#ffd0b0') }]],
    over:{home_bells:58},
    live({art,g,k,now,put,since,count,ids}) {
      const {r,o,l}=k
      // Washing goes round; the machine shakes a little.
      const a=now*2.4; g.save(); g.beginPath(); g.arc(40,155,8.4,0,7); g.clip(); r(30,145,20,20,'#5a8aa8'); o(40,162,11,6,'#9ad0e4'); for(const [q,c] of [[0,'#e2563f'],[2,'#ffd36b'],[4,'#fffaf0']]) o(40+Math.cos(a+q)*5,155+Math.sin(a+q)*4.6,3.6,2.6,c); g.restore(); if(mod(now,6)<1.4) { r(36,149,3,6,'#fffaf0'); r(36,154,5,2.6,'#fffaf0') } g.globalAlpha=.5; l(35,151,38,148,'#fff',1.6); g.globalAlpha=1
      // A lamp on the stairs, notes from the flute upstairs.
      art.glow(217,24,22,'#ffd98a88'); r(216,12,2,6,DARK); o(217,21,4.6,4,DARK); o(217,21,3.6,3,'#fff2b8')
      for(let n=0;n<3;n++) { const q=mod(now*.22+n/3,1); g.globalAlpha=Math.sin(q*PI)*.9; const x=206-q*22+Math.sin(now*2+n)*3, y=44-q*20; o(x,y,2.2,1.7,'#5a3a4a'); l(x+1.8,y,x+1.8,y-7,'#5a3a4a',1); if(n%2) l(x+1.8,y-7,x+5,y-5.6,'#5a3a4a',1.4) } g.globalAlpha=1
      if(ids.growlithe!=null) put(166,()=>{ art.sprite(ids.growlithe,108,165,0,'Idle',.82,now,false,true); const w=Math.sin(now*3)*.6; r(113,162+w,10,4,DARK); r(114,163+w,8,2.4,'#7fb8d8'); r(119,162+w,3.4,2,'#fffaf0') })
      // A bell: its window lights up, a little speaker crackles.
      const age=since('home_bells'); if(age<3) { const n=mod(count('home_bells')-1,4), v=25.4+n*7.6; art.glow(90,v,12,'#ffe08a'); o(90,v,1.8,1.8,'#fff6b8'); for(let q=0;q<3;q++) { const m=mod(age*1.4+q/3,1); g.globalAlpha=(1-m)*(age<2.4?1:0); g.strokeStyle='#fff2b8'; g.lineWidth=1.3; g.beginPath(); g.arc(95,v,4+m*9,-.8,.8); g.stroke() } g.globalAlpha=1 }
    }
  },

  'room.maple_lanterns':{
    forms:['vulpix'], lights:[[132,70,60,'#ffb060'],[60,150,40,'#ffc878'],[216,60,44,'#ffb060']],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#7a3a3a',paper:'plaster',low:'#4a2a34',trim:'#e0a24a',beam:'#3f2a30',floor:['boards','#a8683f'],mat:'#e0a24a'})
      // Pattern sheet, the last space empty.
      k.frame(117,17,30,27,'#c8964a',()=>{ r(117,17,30,27,'#fff2d8'); for(let j=0;j<3;j++) for(let n=0;n<4;n++) { const u=120.6+n*7.4, v=21.4+j*9; if(j===2&&n===3) { g.strokeStyle='#c8a878'; g.lineWidth=.8; g.strokeRect(u-3,v-3.4,6,7); continue } o(u,v,2.8,3.2,['#d8483c','#e89a3a','#5a8a7a','#7a5a92'][(j+n)%4]); if(n%2) r(u-2.6,v-.4,5.2,.9,'#fff2d8'); else o(u,v,1,1.2,'#fff2d8') } })
      // Bamboo strips, rings and frames.
      r(25,40,46,3,DARK); r(25,40,46,2,'#c8a05a'); for(const u of [27,66]) { r(u,16,4,78,DARK); r(u+1,17,2,76,'#c8a05a') } for(let n=0;n<13;n++) { const u=33+n*2.5; l(u,92,u+(noise(n,1)-.5)*5,20+noise(1,n)*8,shade('#a8b85a',(noise(n,2)-.5)*.5),1.8) } r(25,68,46,4,DARK); r(25,68,46,2.6,'#c8a05a'); r(24,88,48,7,DARK); r(25,89,46,5,'#8a5a3a')
      for(const [u,v,q] of [[82,30,9],[88,47,7]]) { g.strokeStyle='#d8b86a'; g.lineWidth=1.6; g.beginPath(); g.arc(u,v,q,0,7); g.stroke(); g.strokeStyle='#8a6a3a'; g.lineWidth=.7; g.beginPath(); g.arc(u,v,q-1.4,0,7); g.stroke() }
      // Paint shelf: pots, brushes, spills.
      k.shelf(193,44,46,50,2,'#8a5638',(i,j,u,v)=>{ const c=['#d8382e','#f0a030','#3f8a7a','#5a6fb0','#e8dcc0','#d8a020','#a84a7a','#4a3a44'][i+j*4]; r(u-4.6,v-9,9,9.4,DARK); r(u-3.8,v-8,7.4,8,'#e8dcc8'); r(u-3.8,v-8,7.4,2.4,c); o(u,v-3,2,2,c); if(i%2===0) l(u+1.6,v-3,u+1.6-3*i%4,v-7,c,1.4) })
      for(let n=0;n<5;n++) { const u=200+n*7; l(u,43,u+(n%2?2:-2),29,'#c8a05a',1.6); l(u+(n%2?1.6:-1.6),31,u+(n%2?2.4:-2.4),25,['#d8382e','#f0a030','#3f8a7a','#5a6fb0','#4a3a44'][n],2.8) } r(197,36,38,8,DARK); r(198,37,36,6,'#5a7a92'); r(198,37,36,1.6,'#8fb0c4')
      // Table with a half-covered lantern, paste and tissue.
      k.rug(98,122,78,56,'#8a3040','#e0a24a'); k.chest(25,142,70,24,'#a9683e',13); for(const u of [28,86]) r(u,162,6,5,'#5a3428')
      r(28,146,18,8,'#d8483c'); r(28,146,18,1.4,'#ff8a72'); r(33,144,16,7,'#f0b85a'); r(74,146,9,6,DARK); r(75,146,7,5,'#fff6e0'); l(80,147,86,140,'#c8a05a',1.6); r(85,150,7,3,DARK); r(86,150.4,5,1.8,'#c9d3da'); for(let n=0;n<6;n++) r(47+noise(n,3)*30,152+noise(3,n)*2,2.4,1.4,['#d8483c','#f0b85a','#fff6e0'][n%3])
      // Rolls of paper.
      o(228,167,11,3,'#1a122844')
    },
    tall:[[168,212,132,32,38,k=>{ const {r,o}=k; for(const [u,h,c] of [[219,26,'#d8382e'],[226,31,'#f0b85a'],[233,24,'#fff2d8']]) { r(u-4,166-h,8,h,DARK); r(u-3,167-h,6,h-1,c); r(u-3,167-h,1.6,h-1,shade(c,.4)); o(u,166-h,4,2.4,DARK); o(u,166-h,3,1.6,shade(c,.3)); o(u,166-h,1.2,.8,DARK) } r(216,156,23,4,DARK); r(217,157,21,2.4,'#a9683e'); r(231,147,5,1,'#c87a5a'); r(231,150,4,1,'#c87a5a') }]],
    over:{home_light:64},
    live({art,g,k,now,h,pet,put,since}) {
      const {r,o,l}=k, lit=h.lanterns||0, age=since('home_light')
      // The six on their string: dark until someone lights them.
      g.strokeStyle='#e0a24a'; g.lineWidth=1.2; g.beginPath(); for(let u=0;u<=20;u++) g.lineTo(74+u*5.9,52+Math.sin(u/20*PI)*14); g.stroke()
      ;[0,1,2,3,4,5].forEach(n=>{ const u=82+n*20, y=53+Math.sin((n+.65)/6.4*PI)*13, on=n<lit, c=['#e2483c','#f0a03a','#e87a4a','#e8b84a','#d85a7a','#ee8a3a'][n], a=Math.sin(now*1.1+n)*.07+(age<3?Math.sin(age*7+n*.7)*.22*(1-age/3):0)
        put(n<5?103:103,()=>{ if(on) art.glow(u,y+12,28,c+(n===lit-1&&age<1?'cc':'66')); g.save(); g.translate(u,y); g.rotate(a+(n===2?.16:0)); l(0,-2,0,2,'#e0a24a',1); lantern(k,0,3,15,16,c,on?1:0); if(on) { g.globalAlpha=.7; [()=>leafShape(g,0,11,4,0,'#fff2c0'),()=>{ o(0,11,3.6,3.6,'#fff2c0') },()=>{ for(const s of [-3,0,3]) r(s-.5,7,1,8,'#fff2c0') }][n%3](); g.globalAlpha=1 } g.restore() }) })
      // Maple shadows drift on the floor once all of them burn.
      if(lit>=6) for(let n=0;n<9;n++) { g.globalAlpha=.16+.06*Math.sin(now+n); leafShape(g,38+n*23+Math.sin(now*.5+n)*6,96+noise(n,4)*96,7,n+Math.sin(now*.4+n)*.4,'#ffd98a') } g.globalAlpha=1
      // The half-made one on the table glows through its paper.
      put(167,()=>{ art.glow(62,143,17,'#ffc87866'); o(62,142,9,9,DARK); o(62,142,8,8,'#ffd9a0'); o(60,142,5,7.6,'#d8483c'); for(const q of [-5,0,5]) l(62+q,135.6+Math.abs(q)*.3,62+q,148.6-Math.abs(q)*.3,'#a8743a',.8); r(57,150,10,3,DARK); o(65,139,1.2,1.2,DARK); o(65.4,138.6,.5,.5,'#fff') })
      pet('vulpix',180,189,{scale:.82,phase:now*.8})
      const f=.8+.2*Math.sin(now*11); put(191,()=>{ art.glow(196,186,14*f,'#ffb04a88'); r(193,186,6,5,DARK); r(194,187,4,3,'#c8a05a'); o(196,184-f,1.8,3*f,'#ffb04a'); o(196,184.6,1,1.6,'#fff2b8') })
    }
  },

  'room.maple_clock':{
    forms:['aipom'], lights:[[48,60,46],[172,56,40,'#ffd98a'],[48,196,36]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#b88a6a',paper:'brick',low:'#7a5a4a',trim:'#e0c08a',beam:'#4a3a3a',floor:['boards','#9a7454'],mat:'#c8964a'})
      // The town clock seen from behind: milk glass, numbers the wrong way round.
      o(94,37,22,22,DARK); o(94,37,20.6,20.6,'#c8a45a'); o(94,37,18,18,'#ffeec0'); for(let n=0;n<12;n++) { const a=n*PI/6; r(94+Math.cos(a)*15-1,37+Math.sin(a)*15-1,2,2,'#8a5a3a') } l(94,17,94,57,'#c8a45a88',1); l(74,37,114,37,'#c8a45a88',1)
      // Three books of ticks.
      k.frame(121,27,24,18,'#8a5638',()=>{ r(121,27,24,18,'#fffaf0'); r(121,27,24,3,'#c8604e'); for(let j=0;j<3;j++) for(let n=0;n<5;n++) { const u=124+n*4.2, v=33+j*4.6; if(j===1&&n===3) { r(u-1,v,3,1,'#8a7a70'); continue } l(u-1,v,u,v+1.4,'#3f8a6a',1); l(u,v+1.4,u+2,v-1.4,'#3f8a6a',1) } })
      // Case of the pendulum.
      k.shadow(151,95,42); r(151,14,42,81,DARK); r(152,15,40,79,'#7a4a34'); r(152,15,40,4,'#b8764a'); r(156,22,32,66,DARK); r(157,23,30,64,'#3a2430'); poly([[151,14],[172,7],[193,14]],DARK); r(150,90,44,6,DARK); r(151,91,42,3,'#a9683e')
      // Oak frame of the big gears.
      k.shadow(25,119,46); r(24,54,50,64,DARK); r(25,55,48,62,'#5a4038'); r(28,58,42,52,'#2f2228'); r(25,55,48,3,'#8a6450'); r(25,112,48,6,'#8a6450'); for(const u of [27,69]) for(const v of [60,114]) o(u,v,1.4,1.4,GOLD)
      // Bench with little clocks.
      k.chest(25,188,46,26,'#a9683e',11); k.doors(27,201,42,10,3,'#a9683e')
      // Sacks of sand as weights, spare hands on the wall, rug.
      k.rug(82,132,92,52,'#5a4a7a','#e0c08a')
      for(let n=0;n<4;n++) { l(19+n*0,82+n*0,19,82,'#000',1) } l(200,40,200,62,'#e0c08a',2); poly([[200,34],[204,44],[196,44]],'#e0c08a')
    },
    tall:[],
    over:{home_ring:56},
    live({art,g,k,now,s,pet,put,since}) {
      const {r,o,l,poly}=k, age=since('home_ring'), m=s.scene.minutes??720
      // Hands from behind run the other way.
      const a=PI+PI/2-(m/720)*PI*2+PI, b=-PI/2-(m/60)*PI*2; g.save(); l(94,37,94+Math.cos(-PI/2-(m/720)*PI*2)*9,37+Math.sin(-PI/2-(m/720)*PI*2)*9,'#5a3a34',2.6); l(94,37,94+Math.cos(b)*14,37+Math.sin(b)*14,'#5a3a34',1.6); o(94,37,2.4,2.4,'#8a5a3a'); g.restore()
      // Gears, each driving the next, one tooth at a time.
      const step=Math.floor(now)+clamp(mod(now,1)*5,0,1), q=step*.16; g.save(); g.beginPath(); g.rect(28,58,42,52); g.clip(); gear(g,40,73,14,q,'#c8964a',12); gear(g,60,86,10.5,-q*12/9+.2,'#b8705a',9); gear(g,42,99,10.5,q*12/9+.1,'#8a9aa0',9); g.restore(); gear(g,76,66,8,-q*2,'#d8b45a',7)
      // Pendulum.
      const w=Math.sin(now*PI)*.3, px=172+Math.sin(w)*46, py=26+Math.cos(w)*46; g.save(); g.beginPath(); g.rect(157,23,30,64); g.clip(); l(172,26,px,py,'#e0c08a',2); o(px,py,8,8,DARK); o(px,py,7,7,GOLD); o(px-2,py-2,2.6,2.6,'#fff6c8'); g.restore(); g.globalAlpha=.14; poly([[158,86],[170,23],[177,23],[165,86]],'#fff'); g.globalAlpha=1
      // The bell in the beams with its rope.
      const pull=age<.5?Math.sin(age/.5*PI)*14:0, sw=age<5?Math.sin(age*6)*.36*(1-age/5):0
      put(118,()=>{ g.save(); g.translate(133,5); g.rotate(sw); o(0,15,12,2.6,DARK); poly([[-11,15],[-7,1],[7,1],[11,15]],DARK); poly([[-10,14],[-6,2],[6,2],[10,14]],GOLD); poly([[-10,14],[-6,2],[-3,2],[-5,14]],'#fff2b8'); r(-10,11,20,2,'#c8893a'); o(Math.sin(age*6+1)*(age<5?4:0),17,2.6,2.6,DARK); g.restore(); const x=152; l(133,9,x,12,'#8a6a4a',2); l(x,12,x+Math.sin(now)*1,112+pull,'#6a4a34',3); l(x-.4,12,x-.4+Math.sin(now),112+pull,'#e0b87a',1.4); for(let n=0;n<3;n++) o(x+Math.sin(now),112+pull+n*3,3.4-n*.4,2,n%2?'#fff2d8':'#c8483c') })
      if(age<3) put(9000,()=>{ for(let n=0;n<3;n++) { const z=clamp((age-n*.35)/1.8,0,1); if(!z||z>=1) continue; g.globalAlpha=(1-z)*.6; g.strokeStyle='#ffe9a8'; g.lineWidth=2.4; g.beginPath(); g.ellipse(133,16,14+z*110,8+z*70,0,0,7); g.stroke() } g.globalAlpha=1 })
      // Small clocks: each ticks as it pleases.
      put(191,()=>{ [[34,'#c8604e',1],[48,'#5a8a9a',1.3],[62,'#7f9a5a',.8]].forEach(([u,c,v],n)=>{ const y=188+(mod(now*v,4)<.3?Math.sin(now*40)*.8:0); o(u,y-6,6.4,6.4,DARK); o(u,y-6,5.4,5.4,c); o(u,y-6,4,4,'#fffaf0'); const t=now*v+n; l(u,y-6,u+Math.cos(t)*2.8,y-6+Math.sin(t)*2.8,DARK,1); l(u,y-6,u+Math.cos(t/9)*2,y-6+Math.sin(t/9)*2,DARK,1); for(const s of [-1,1]) o(u+s*4,y-12,2,1.6,GOLD) }) })
      pet('aipom',180,166,{face:7,scale:.86}); put(168,()=>{ const t=Math.sin(now*4)*.3; g.save(); g.translate(193,150); g.rotate(t); r(-1.4,-8,3,12,DARK); r(-.6,-7,1.4,10,'#c9d3da'); o(0,-9,3.4,2.8,DARK); o(0,-9,2.4,1.8,'#c9d3da'); r(-.8,-12,1.8,3,DARK); g.restore() })
    }
  },

  'room.maple_toys':{
    forms:[], lights:[[60,60,48],[216,70,48,'#ffd9a0'],[132,140,44]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#a8d8e0',paper:'dots',low:'#f0c860',trim:'#fffaf0',beam:'#c8604e',floor:['boards','#d8a468'],mat:'#5a8ac8'})
      for(let u=20;u<246;u+=18) { l(u,12,u+18,12,'#fff',1); poly([[u+3,12],[u+15,12],[u+9,21]],['#e2563f','#ffd36b','#5fae8a','#7f8fd8'][(u/18|0)%4]) }
      k.frame(119,24,26,20,'#c8604e',()=>{ r(119,24,26,20,'#fffaf0'); r(122,27,12,1.4,'#8a7a70'); r(122,31,16,1.2,'#b8a898'); r(122,34,13,1.2,'#b8a898'); o(139,37,3.4,3.4,'#5fae8a'); l(137.4,37,138.8,38.6,'#fff',1); l(138.8,38.6,141,35.6,'#fff',1) })
      // Shelf of handmade friends.
      const toy=(n,u,v)=>{ const c=['#e88a6a','#7fb8d8','#f0c04a','#9ac07a','#c89ad8','#f0a0b8'][n%6], e=shade(c,-.4)
        if(n%6===0) { for(const s of [-1,1]) { o(u+s*4,v-14,2.8,2.8,e); o(u+s*4,v-14,1.8,1.8,c) } o(u,v-5,5.6,5.6,e); o(u,v-5,4.6,4.8,c); o(u,v-11,5.4,4.8,e); o(u,v-11,4.4,3.8,c); o(u,v-9.6,1.8,1.3,'#fff2d8') }
        else if(n%6===1) { o(u,v-6,7,5.6,e); o(u,v-6,6,4.6,c); poly([[u+5,v-6],[u+10,v-10],[u+10,v-2]],c); o(u-3,v-7,1,1,DARK); r(u-1,v-10,1,8,'#fff') }
        else if(n%6===2) { r(u-1,v-16,2,6,e); poly([[u-7,v-9],[u+7,v-9],[u,v]],e); poly([[u-6,v-8.4],[u+6,v-8.4],[u,v-1]],c); r(u-6,v-9,12,2,'#e2563f') }
        else if(n%6===3) { r(u-6,v-8,12,7,e); r(u-5,v-7,10,5,c); r(u-3,v-12,7,5,e); r(u-2,v-11,5,3.4,'#e4f4f8'); for(const s of [-3,3]) o(u+s,v-1,2.2,2.2,DARK) }
        else if(n%6===4) { for(const s of [-1,1]) { o(u+s*2.4,v-15,1.8,4.6,e); o(u+s*2.4,v-15,1,3.6,c) } o(u,v-5,4.6,5,e); o(u,v-5,3.8,4.2,c); o(u,v-9.6,4.4,3.8,e); o(u,v-9.6,3.5,3,c) }
        else { for(let q=0;q<3;q++) { o(u,v-2-q*4.4,6.4-q*1.5,2.6,e); o(u,v-2.4-q*4.4,5.6-q*1.5,1.9,['#e2563f','#ffd36b','#5fae8a'][q]) } o(u,v-15,2,2,c) } if(n%6===0||n%6===4) for(const s of [-1.6,1.6]) o(u+s,v-(n%6?10:11.6),.7,.8,DARK) }
      k.shelf(25,26,70,68,3,'#c8604e',(i,j,u,v)=>toy(i+j*5+(j>1?1:0),u,v),4)
      // Block castle.
      o(216,119,27,4,'#1a122838'); const b=(x,y,w,h,c)=>k.block(x,y,w,h,c,1.4); b(197,76,38,42,'#f0c860'); for(let j=0;j<4;j++) for(let n=0;n<4;n++) if((n+j)%2) r(197+n*9.5,78+j*10,9.5,10,'#e8b048'); for(const u of [193,229]) { b(u,58,10,60,'#7fb8d8'); r(u,78,10,2,'#5a90b0'); r(u,98,10,2,'#5a90b0'); poly([[u-3,58],[u+5,42],[u+13,58]],DARK); poly([[u-1,57],[u+5,44.6],[u+11,57]],'#e2563f'); r(u+3,66,4,6,DARK) } b(207,60,18,17,'#9ac07a'); for(let n=0;n<3;n++) b(207+n*7,55,4,5,'#9ac07a'); o(216,104,8,9,DARK); r(208,104,16,14,DARK); o(216,105,6.6,8,'#5a3a4a'); r(209.4,105,13.2,13,'#5a3a4a'); r(226,108,11,7,'#fffaf0'); r(228,110,7,1,'#8a7a70'); r(228,112,5,1,'#8a7a70'); l(216,55,216,40,DARK,1.6); poly([[216,40],[227,43.6],[216,47]],'#e2563f')
      // Train table: green baize, a tunnel, trees.
      k.chest(98,144,68,24,'#a9683e',18); r(100,145,64,15,'#8fc07a'); o(132,152,29,6.6,'#6a5a4a'); o(132,152,26.4,5,'#8fc07a'); for(let n=0;n<16;n++) { const a=n*PI/8; r(132+Math.cos(a)*27.6-1,152+Math.sin(a)*5.8-1,2,2,'#c8b08a') } for(const [u,v] of [[104,147],[160,147],[158,158]]) { r(u-.6,v-2,1.4,3,'#8a5638'); poly([[u-4,v-2],[u,v-10],[u+4,v-2]],'#3f7a4a') }
      k.rug(98,176,72,28,'#5a8ac8','#fff2d8',{fringe:false})
      for(const [u,v,c] of [[176,186,'#e2563f'],[186,190,'#ffd36b'],[80,176,'#5fae8a']]) { o(u+4,v+7,5,1.6,'#1a122833'); b(u,v-2,8,8,c); o(u+4,v+2,2,2,'#fffaf0') }
    },
    tall:[[190,212,152,32,42,k=>{ const {r,o}=k; k.shadow(216,191,24); r(215,170,26,20,DARK); r(216,171,24,18,'#d8483c'); r(216,171,24,3,'#ff8a72'); r(216,179,24,2,'#a83028'); r(224,164,8,3,DARK); r(222,164,2,8,DARK); r(232,164,2,8,DARK); r(226,178,4,4,GOLD); for(let n=0;n<5;n++) { o(218.6+n*4.6,174.6,1.8,1.8,['#fff','#ffd36b','#7fb8d8','#9ac07a','#4a3a44'][n]); o(218.6+n*4.6,174.6,.6,.6,DARK) } }]],
    live({art,g,k,now,put,since,count,ids}) {
      const {r,o,l,poly}=k
      // Train round Pichu.
      const a=now*1.1, cars=[0,.36,.68].map((d,n)=>[132+Math.cos(a-d)*27.6,151+Math.sin(a-d)*5.8,['#e2563f','#ffd36b','#5a8ac8'][n],n])
      const car=([x,y,c,n])=>{ r(x-4,y-7,8,7,DARK); r(x-3,y-6,6,5,c); r(x-3,y-6,6,1.4,shade(c,.4)); if(!n) { r(x-1,y-10,3,4,DARK); for(let q=0;q<2;q++) { const z=mod(now*1.3+q/2,1); g.globalAlpha=1-z; o(x+.5-Math.cos(a+PI/2)*z*6,y-12-z*9,1.6+z*2,1.6+z*2,'#fff'); g.globalAlpha=1 } } }
      put(168,()=>{ cars.filter(c=>c[1]<151).forEach(car); if(ids.pichu!=null) art.sprite(ids.pichu,132,155,mod(Math.round(-(a+PI/2)*4/PI),8),'Idle',.62,now,false,true); cars.filter(c=>c[1]>=151).forEach(car) })
      // Rocking horse.
      put(166,()=>{ const w=Math.sin(now*1.7)*.1; o(36,166,15,3,'#1a122838'); g.save(); g.translate(36,166); g.rotate(w); g.strokeStyle=DARK; g.lineWidth=5; g.beginPath(); g.arc(0,-22,24,.55,PI-.55); g.stroke(); g.strokeStyle='#e2563f'; g.lineWidth=2.8; g.beginPath(); g.arc(0,-22,24,.55,PI-.55); g.stroke(); for(const s of [-1,1]) { l(s*7,-14,s*9,-3,DARK,4.4); l(s*7,-14,s*9,-3,'#f0d8b0',2.6) } o(0,-17,12,7,DARK); o(0,-17,11,6,'#f0d8b0'); r(-5,-24,10,7,'#5a8ac8'); r(-5,-24,10,1.6,'#a8c8f0'); poly([[5,-18],[8,-34],[16,-33],[13,-16]],DARK); poly([[6.4,-18],[9,-32.6],[14.6,-32],[11.6,-17]],'#f0d8b0'); o(15,-31,6,4,DARK); o(15,-31,5,3,'#f0d8b0'); o(14,-32,.9,1,DARK); poly([[8,-34],[9.4,-40],[12,-34]],'#d8a878'); l(7,-33,4.6,-20,'#a8583c',3.4); l(-11,-19,-16,-11,'#a8583c',3.4); g.restore() })
      // The toy that was wound up runs across the floor, the friend's right behind.
      const age=since('home_windup'); for(let n=0;n<3;n++) { const run=age<5.2&&mod(count('home_windup')-1,3)===n, q=run?age/5.2:0, x=run?108+Math.sin(q*PI)*96:106+n*11, y=run?118:127, hop=run?(n===2?Math.abs(Math.sin(age*5))*9:Math.abs(Math.sin(age*9))*1.4):0, s=run&&q>.5?-1:1
        put(y+.1*n,()=>{ o(x,y+.6,5.6,1.8,'#1a122838'); g.save(); g.translate(x,y-hop); g.scale(s*(run?1.35:1),run?1.35:1)
          if(n===0) { r(-3,-5,6,5,DARK); r(-2.4,-4.4,4.8,4,'#5a8ac8'); o(0,-8,3.4,3.2,DARK); o(0,-8,2.6,2.4,'#ffdcc0'); r(-3,-13,6,4,DARK); r(-2.4,-12.4,4.8,3,'#e2563f'); o(4,-3.6,2.8,2.4,DARK); o(4,-3.6,2,1.7,'#fffaf0'); const d=run?Math.sin(age*14)*2:0; l(1,-5.6,5,-6.4+d,'#c8964a',1.2) }
          else if(n===1) { o(1,-2,6,2.2,DARK); o(1,-2,5,1.5,'#9ac07a'); o(-1,-6,4.6,4.4,DARK); o(-1,-6,3.6,3.4,'#e8b048'); g.strokeStyle='#a8683a'; g.lineWidth=1; g.beginPath(); g.arc(-1,-6,1.8,0,5); g.stroke(); l(5,-3,6.4,-7,DARK,1.2) }
          else { o(0,-3,5.4,3.4,DARK); o(0,-3,4.5,2.6,'#6fc07a'); for(const q of [-2,2]) { o(q+1,-6.4,1.9,1.9,DARK); o(q+1,-6.4,1.2,1.2,'#fff'); o(q+1.4,-6.4,.5,.6,DARK) } l(-3,-1,-6,0,DARK,2) }
          const w=run?age*10:0; l(-6,-4,-9,-4,'#c9d3da',1.2); o(-10,-4+Math.sin(w)*1.4,1.4,2,'#c9d3da'); g.restore(); if(run&&n===0&&mod(age*2.4,1)<.4) { o(x+7,y-20,1.6,1.3,'#5a3a4a'); l(x+8.4,y-20,x+8.4,y-26,'#5a3a4a',1) } }) }
    }
  },

  'room.maple_depot':{
    forms:['machop'], lights:[[60,60,46],[192,64,50],[132,150,40]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#e8c88a',paper:'plank',low:'#5a7a92',trim:'#fff2d8',beam:'#5a4a4a',floor:['stone','#b8b0a8'],mat:'#e0863a'})
      // Map with pins and threads.
      k.frame(115,16,34,28,'#8a5638',()=>{ r(115,16,34,28,'#dcecc8'); r(115,33,34,5,'#8fc8dc'); r(130,16,3,28,'#f0dcb0'); r(115,25,34,2.6,'#f0dcb0'); const p=[[119,20],[126,29],[138,21],[145,29],[121,41],[141,41]]; for(const [u,v] of p) l(132,26,u,v,'#d8483c',.7); for(const [u,v] of p) { o(u,v,1.6,1.6,DARK); o(u,v,1,1,'#ffd36b') } o(132,26,2,2,'#d8483c') })
      // Rack of parcels.
      k.shelf(25,22,70,72,3,'#6a7a84',(i,j,u,v)=>{ const h=j===2?17:j?13:9, w=j===2?15:12; if((i+j*2)%5===4) { r(u-5,v-11,10,11,DARK); r(u-4,v-10,8,10,'#7fb8d8'); r(u-4,v-10,8,2,'#c0e0f0'); return } k.parcel(u-w/2,v-h,w,h,['#d1a066','#e0b880','#b8855a','#f0dcb8'][(i+j)%4],['#e0584a','#5a8ac8','#5fae8a','#ffd36b'][(i*2+j)%4]) },4)
      // Conveyor: the belt runs live.
      k.shadow(145,95,94); r(144,66,96,28,DARK); r(145,67,94,12,'#4a4a56'); r(145,79,94,5,'#8a98a2'); r(145,79,94,1.4,'#c9d3da'); for(const u of [149,190,231]) { r(u,84,5,10,'#5a6a74'); r(u,84,1.6,10,'#8a98a2') } r(158,20,68,28,DARK); r(159,21,66,26,'#7a8a94'); r(159,21,66,3,'#b8c6cc'); r(164,28,56,19,DARK); for(let n=0;n<9;n++) r(165+n*6.2,28,5,14+n%2*2,n%2?'#e0863a':'#ffb05a'); for(let n=0;n<6;n++) poly([[160+n*11.6,47],[166+n*11.6,47],[163+n*11.6,51],[157+n*11.6,51]],n%2?DARK:GOLD)
      // Wrapping table: tape, paper, an orange feather.
      k.chest(25,168,46,22,'#a9744c',12); o(34,174,5,4,DARK); o(34,174,4,3,'#e8c87a'); o(34,174,1.6,1.2,DARK); l(38,174,46,176,'#e8c87a',2.4); l(47,177,53,172,'#e87a2a',2.4); l(47,177,52,173,'#ffb06a',1); r(56,170,12,7,'#c89a66'); r(56,170,12,1.4,'#e8c89a')
      // Lines on the floor for the carts, a hand truck.
      for(let n=0;n<8;n++) r(92+n*18,204,10,2.6,'#ffd36baa'); for(let n=0;n<5;n++) r(20,124+n*0,0.1,.1,'#0000')
      k.rug(100,142,60,24,'#5a7a92','#ffd36b',{fringe:false,plain:true})
    },
    tall:[[140,17,108,28,44,k=>{ const {r,o,l}=k; o(30,140,11,3,'#1a122838'); l(24,112,24,136,DARK,3.4); l(36,112,36,136,DARK,3.4); l(24,112,24,136,'#d8483c',1.8); l(36,112,36,136,'#d8483c',1.8); r(23,120,14,2.4,'#a83028'); r(20,136,20,3,DARK); k.parcel(22,121,16,15,'#e0b880','#5fae8a'); for(const u of [22,38]) { o(u,139,3,3,DARK); o(u,139,1.4,1.4,'#c9d3da') } }]],
    live({art,g,k,now,pet,put,since,count}) {
      const {r,o,l}=k
      g.save(); g.beginPath(); g.rect(145,40,94,54); g.clip(); for(let n=0;n<13;n++) r(145+mod(n*8+now*9,104)-6,68,1.4,10,'#6a6a78')
      for(let n=0;n<4;n++) { const x=139+mod(n*28+now*9,112), h=[13,10,15,11][n], w=[15,13,12,17][n]; k.parcel(x-w/2,75-h,w,h,['#d1a066','#f0dcb8','#b8855a','#e0b880'][n],['#e0584a','#5a8ac8','#ffd36b','#5fae8a'][n]) } g.restore()
      o(151,24,2.6,2.6,DARK); o(151,24,1.8,1.8,mod(now,1)<.5?'#8ff0b0':'#3f8a5a')
      // The stamp comes down on whatever passes.
      const age=since('home_stamp'), d=age<.5?Math.sin(age/.5*PI)*10:0
      put(100,()=>{ const x=180; r(x-6,44+d,12,9,DARK); r(x-5,45+d,10,7,'#d8483c'); r(x-2,34+d,4,11,DARK); r(x-1,35+d,2,10,'#c9d3da'); r(x-7,52+d,14,3,DARK) })
      if(age<2.4) put(9000,()=>{ const n=mod(count('home_stamp')-1,3), q=clamp((age-.25)*6,0,1); if(!q) return; g.globalAlpha=clamp((2.4-age)*2,0,1); g.save(); g.translate(180,24); g.rotate(-.14); g.scale(2-q,2-q); g.strokeStyle='#d8483c'; g.lineWidth=2; o(0,0,15,12,'#fffaf0'); g.beginPath(); g.ellipse(0,0,13,10,0,0,7); g.stroke(); if(n===0) { r(-4,-6,8,5,'#d8483c'); r(-1,-1,2,5,'#d8483c'); r(-3.4,4,7,1.6,'#d8483c') } else if(n===1) { r(-6,0,12,5,'#d8483c'); r(-6,-2,12,1.4,'#ff9a8a'); r(-.6,-7,1.2,5,'#d8483c') } else { o(-4,-2,1.3,1.6,'#d8483c'); o(4,-2,1.3,1.6,'#d8483c'); g.beginPath(); g.arc(0,0,5,.4,PI-.4); g.stroke() } g.restore(); g.globalAlpha=1 })
      // Delivery robot asleep on its charger.
      put(167,()=>{ const b=Math.sin(now*1.5); o(228,166,12,3,'#1a122840'); r(217,163,22,4,DARK); r(218,163,20,2.4,'#5a6a74'); r(218,145,20,17,DARK); r(219,146,18,15,'#f0f4f4'); r(219,146,18,3,'#ffb05a'); r(219,157,18,2,'#c9d3da'); o(228,138+b*.4,9.6,8,DARK); o(228,138+b*.4,8.4,7,'#f0f4f4'); r(221,134+b*.4,14,7,'#24485a'); for(const s of [-3.4,3.4]) { g.strokeStyle='#8ff0d2'; g.lineWidth=1.3; g.beginPath(); g.arc(228+s,137+b*.4,1.8,.2,PI-.2); g.stroke() } l(228,130+b*.4,228,126,DARK,1.4); o(228,125,1.8,1.8,mod(now,2)<1?'#8ff0b0':'#ffb05a'); for(const u of [222,234]) { o(u,163,3,3,DARK); o(u,163,1.3,1.3,'#c9d3da') } const z=mod(now*.3,1); g.globalAlpha=Math.sin(z*PI); k.parcel(238-4,118-z*12,9,7,'#e0b880','#e0584a'); g.globalAlpha=1 })
      // Machop with a parcel up in one hand, waving with the other.
      pet('machop',156,189,{scale:.9}); put(190,()=>{ const b=Math.sin(now*2)*1.2; k.parcel(148,158+b,16,11,'#d1a066','#5a8ac8') })
    }
  },

  'room.maple_greenhouse':{
    forms:['oddish'], lights:[],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      const {bottom}=shell(k,map,{wall:'#bfe8ec',paper:'plaster',trim:'#f4fbf4',beam:'#5f9a86',floor:['stone','#c8b48a'],mat:'#7fae5a'})
      // Glass wall: sky, the town's roofs, panes.
      g.save(); g.beginPath(); g.rect(14,12,236,60); g.clip()
      r(14,12,236,60,'#a8dcec'); r(14,42,236,30,'#d4f0ea'); for(let n=0;n<6;n++) o(34+n*42,24+n%2*8,14,4,'#ffffffcc'); for(let n=0;n<12;n++) { const u=20+n*21, v=58+noise(n,1)*5; r(u,v,15,16,'#e8d4b0'); poly([[u-2,v+1],[u+7.5,v-8],[u+17,v+1]],['#c8604e','#d8924a','#7a8aa0'][n%3]) } for(let n=0;n<14;n++) o(18+n*18,72,11,7,['#e88a3a','#d8602f','#8fb85a'][n%3]); r(14,12,236,60,'#e8fff826')
      g.restore()
      for(let u=14;u<=250;u+=29.5) { r(u-1.5,12,4,60,DARK); r(u-.5,12,2,60,'#f4fbf4') } r(14,38,236,4,DARK); r(14,39,236,2,'#f4fbf4'); r(14,66,236,6,DARK); r(14,67,236,4,'#7fb8a4'); r(14,67,236,1.4,'#c0e4d4'); for(let n=0;n<8;n++) poly([[20+n*29.5,38],[28+n*29.5,13],[33+n*29.5,13],[25+n*29.5,38]],'#ffffff44')
      // Vines along the top.
      for(let u=18;u<248;u+=7) { const v=15+Math.sin(u*.12)*3; o(u,v+1,5,3.4,'#2f6a42'); o(u,v,4,2.6,u%3?'#6fae5a':'#8fc86a') } for(const u of [44,104,162,226]) for(let n=0;n<4;n++) { o(u+n%2*3,20+n*4.6,2.6,2.2,'#6fae5a'); if(n===3) o(u+n%2*3,25+n*4.6,2.4,2.4,'#c89ae0') }
      // Name plates on the board.
      k.frame(119,20,26,24,'#a9744c',()=>{ r(119,20,26,24,'#fffaf0'); r(122,23,13,1.6,'#8a7a70'); r(122,27,17,1.2,'#b8a898'); r(121,32,22,9,'#dff0c8'); r(123,34,14,1.4,'#5a8a4a'); r(123,37,11,1.4,'#5a8a4a'); o(139,37,2,1.8,'#ff9ab0') })
      // Herbs.
      k.chest(25,72,46,22,'#a9744c',7); for(let n=0;n<4;n++) { k.pot(32+n*11,77,['#c87a4a','#7fa8a0','#e0b86a','#c87a4a'][n],.68); k.bush(32+n*11,70,.62,['#5fa05a','#8fc86a','#6f9a7a','#a8c86a'][n],n===2?'#c89ae0':undefined) } for(const u of [30,50]) r(u,84,9,6,'#fffaf0')
      // Lily pond with a stone edge.
      const E='#9aa098'; o(60,170,40,26,'#1a122840'); o(60,168,39,25,DARK); o(60,167,38,24,E); for(let n=0;n<20;n++) { const a=n*PI/10; o(60+Math.cos(a)*35,167+Math.sin(a)*21.4,5.6,4,shade(E,-.3)); o(60+Math.cos(a)*35,166.4+Math.sin(a)*21.4,4.8,3.2,shade(E,.1+noise(n,1)*.3)) } o(60,167,31,18,'#2f6f86'); o(60,168.4,30,16.6,'#4f9ab0')
      for(let n=0;n<30;n++) { const u=92+noise(n,4)*120, v=104+noise(4,n)*96; l(u,v,u+(n%2?1:-1),v-4,n%3?'#7fae5a':'#a8cc7a',1.2) } for(let n=0;n<9;n++) o(100+noise(n,7)*110,110+noise(7,n)*88,1.8,1.4,['#fff','#ffd36b','#ff9ab0'][n%3])
    },
    tall:[
      [95,166,26,78,72,k=>{ const {r,o,l,poly}=k; k.shadow(169,95,70); k.crate(169,80,70,14,'#a9744c'); r(171,78,66,5,'#5a3a2c'); for(let n=0;n<4;n++) { const u=177+n*18; l(u,80,u,30,DARK,3); l(u,80,u,30,'#d8b87a',1.6) } l(174,46,236,46,'#d8b87a',1.4); l(174,62,236,62,'#d8b87a',1.4); for(let n=0;n<26;n++) { const u=172+noise(n,1)*64, v=34+noise(1,n)*44; o(u,v+1,5,3.6,'#2f6a42'); o(u,v,4.2,2.8,n%3?'#5fa05a':'#8fc86a') } for(let n=0;n<11;n++) { const u=175+noise(n,8)*58, v=42+noise(8,n)*34, c=n%4===3?'#f0b84a':n%4===2?'#a8c84a':'#e2483c'; o(u,v,3.8,3.6,DARK); o(u,v,2.9,2.7,c); o(u-1,v-1,1,.8,'#fff') } o(214,54,5,4.8,DARK); o(214,54,4,3.8,'#f03a2e'); o(212.8,52.6,1.4,1.2,'#fff'); l(211,49,216,47,'#d8202a',1.4); l(216,47,219,52,'#d8202a',1.2) }],
      [191,206,118,42,74,k=>{ const {o,l,poly}=k; k.pot(228,190,'#5a7a92',1.25); for(const [x,y,s] of [[214,140,-1],[241,146,1],[226,128,1]]) { l(228,178,x,y+8,'#2f6a42',3.4); l(228,178,x,y+8,'#6fae5a',1.8); const c=s<0?'#5fa05a':'#6fb866'; poly([[x,y+16],[x-13,y+3],[x-10,y-9],[x,y-5],[x+10,y-9],[x+13,y+3]],DARK); poly([[x,y+14],[x-11,y+3],[x-8.6,y-7],[x,y-3],[x+8.6,y-7],[x+11,y+3]],c); l(x,y+12,x,y-2,'#b8dc8a',1.2); for(const q of [-1,1]) { l(x,y+6,x+q*8,y+1,'#b8dc8a',.8); l(x,y+2,x+q*7,y-3,'#b8dc8a',.8) } } }]],
    over:{home_mist:50},
    live({art,g,k,now,pet,put,since}) {
      const {r,o,l}=k, age=since('home_mist')
      // Sunbeams, pond, a fish that believes in hiding.
      for(let n=0;n<4;n++) { g.globalAlpha=.07+.03*Math.sin(now*.6+n); g.fillStyle='#fff6c0'; g.beginPath(); g.moveTo(50+n*50,72); g.lineTo(70+n*50,72); g.lineTo(40+n*50,214); g.lineTo(4+n*50,214); g.fill() } g.globalAlpha=1
      g.save(); g.beginPath(); g.ellipse(60,168.4,29,16,0,0,7); g.clip(); for(let n=0;n<3;n++) { const q=mod(now*.25+n/3,1); g.globalAlpha=(1-q)*.5; g.strokeStyle='#d8f4f8'; g.lineWidth=1; g.beginPath(); g.ellipse(50+n*11,166+n%2*5,q*13,q*6,0,0,7); g.stroke() } g.globalAlpha=1; const f=now*.5, fx=60+Math.cos(f)*16, fy=169+Math.sin(f)*7; o(fx,fy,4,2.2,'#e8703a'); o(fx-Math.sin(f)*1.6,fy-.4,1.6,1.2,'#fff'); l(fx+Math.sin(f)*4,fy-Math.cos(f)*1.6,fx+Math.sin(f)*7,fy-Math.cos(f)*3+Math.sin(now*8),'#e8703a',2)
      for(const [u,v,q,b] of [[46,162,8,1],[72,174,9,0],[66,159,6,1]]) { const y=v+Math.sin(now+u)*.6; o(u,y+1,q,q*.55,'#2f6a42'); o(u,y,q-.6,q*.5,'#6fb866'); l(u,y,u+q*.7,y-q*.3,'#4f9ab0',1.6); if(b) { for(const s of [-3,3]) o(u+s*.8,y-2,2.6,2,'#f0a8c8'); o(u,y-3,2.4,3,'#ffd0e4'); o(u,y-3,1,1,GOLD) } } g.restore()
      put(191,()=>{ k.pot(180,190,'#c87a4a',1.3) }); pet('oddish',180,186+(age<5?Math.sin(age*12)*1.4:0),{scale:.76,sort:190.5}); put(191.2,()=>{ r(172,181,17,9,DARK); r(173,182,15,7.4,'#c87a4a'); r(170,177,21,5,DARK); r(171,178,19,3.2,'#e09a68') })
      // Pipe with sprinklers and a brass wheel.
      put(104,()=>{ r(76,56,3,40,DARK); r(77,56,1.4,40,'#c8a45a'); const w=age<1.2?age*5:0; g.save(); g.translate(132,96); r(-2,-46,4,46,DARK); r(-1,-46,2,45,'#c8a45a'); g.translate(0,-22); g.rotate(w); g.strokeStyle=DARK; g.lineWidth=4; g.beginPath(); g.arc(0,0,6,0,7); g.stroke(); g.strokeStyle='#e2563f'; g.lineWidth=2.2; g.beginPath(); g.arc(0,0,6,0,7); g.stroke(); for(let n=0;n<2;n++) { const a=n*PI/2; l(-Math.cos(a)*6,-Math.sin(a)*6,Math.cos(a)*6,Math.sin(a)*6,'#e2563f',1.6) } o(0,0,2,2,GOLD); g.restore() })
      put(9000,()=>{ if(age<6) { const q=clamp(age*1.5,0,1)*clamp((6-age),0,1); for(let n=0;n<54;n++) { const z=mod(now*(.5+noise(n,2)*.4)+noise(n,1),1); g.globalAlpha=q*.55*(1-z); r(20+noise(n,3)*224+Math.sin(z*6+n)*3,46+z*140,1.2,2.6,'#e8fbff') } for(let n=0;n<7;n++) { g.globalAlpha=q*.06; o(40+n*32,110+n%2*40,30,14,'#ffffff') }
        ;['#f0605a','#f8a850','#f8e070','#7fd08a','#6fb0e8','#a88ae0'].forEach((c,n)=>{ g.globalAlpha=q*.42*clamp((age-.8),0,1); g.strokeStyle=c; g.lineWidth=3; g.beginPath(); g.arc(140,168,74-n*3,PI*1.02,PI*(1.02+.96*clamp((age-.6)*.8,0,1))); g.stroke() }); g.globalAlpha=1 } })
    }
  },
}
