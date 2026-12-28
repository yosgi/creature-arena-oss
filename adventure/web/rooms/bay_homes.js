// The five huts of the fishing village after the fire: new planks, mended things, the sea in every
// window. Same form as town_homes.js.
import { shell, shade, noise, mod, clamp, steam, PI, DARK, CREAM, GOLD } from './kit.js'
import { skyNow } from './daylight.js'
const SEA='#5fb0c8'
// The hour in a window [x, y, w, h] painted for the day: warm in the evening, dark with stars at night.
const outside=({g,s,now},x,y,w,h)=>{
  const S=skyNow(s.scene.minutes??720), early=clamp(1-Math.abs(S.h-6)/1.2,0,1), warm=Math.max(S.dusk,early)
  const wash=(a,c,v=h)=>{ if(a>.02) { g.globalAlpha=a; g.fillStyle=c; g.fillRect(x,y,w,v) } }
  g.save(); wash(.42*warm,'#f08a5a',h*.55); wash(.24*warm,'#c86a7a'); wash(.8*S.night,'#18204c')
  if(S.night>.3) { g.fillStyle='#fff6d8'; for(let n=0;n<8;n++) { g.globalAlpha=S.night*(.6+.3*Math.sin(now*1.4+n*2)); g.fillRect(Math.round(x+1+noise(n,2)*(w-3)),Math.round(y+1+noise(2,n)*h*.36),1,1) } }
  g.restore()
}
// The bay through a window: water, the wreck's mast and, now and then, a big friendly shape.
const bay=(k,boat)=>(x,y,w,h)=>{ const {r,o,l,poly}=k; r(x,y,w,h*.5,'#bfe6ee'); r(x,y+h*.5,w,h*.5,SEA); r(x,y+h*.5,w,1,'#d8f4f4'); for(let n=0;n<4;n++) r(x+noise(n,x)*w*.8,y+h*(.62+n*.09),5,1,'#a8dce4'); if(boat) { poly([[x+w*.6,y+h*.5],[x+w*.6,y+h*.12],[x+w*.84,y+h*.46]],'#fffaf0'); r(x+w*.5,y+h*.5,w*.36,3,'#8a5638') } else { l(x+w*.7,y+h*.55,x+w*.78,y+h*.16,'#5a4a4a',1.6); l(x+w*.66,y+h*.3,x+w*.86,y+h*.34,'#5a4a4a',1) } }
// New wood among the old: some planks of the wall are fresh and pale.
const patches=(k,W,seed)=>{ for(let n=0;n<7;n++) { const x=18+noise(n,seed)*(W-70), y=14+Math.floor(noise(seed,n)*4)*9, w=22+noise(n,n)*18; k.r(x,y,w,8,'#e8c48a'); k.r(x,y,w,1,'#fff0c8'); k.r(x+1.4,y+3,1.4,1.4,'#7a5a42'); k.r(x+w-3,y+3,1.4,1.4,'#7a5a42') } }
const float=(k,x,y,c)=>{ k.o(x,y,4,4.6,DARK); k.o(x,y,3,3.6,c); k.r(x-3,y-.6,6,1.4,'#fffaf0') }
const net=(g,pts,c='#d8c49a')=>{ g.save(); g.beginPath(); for(const [x,y] of pts) g.lineTo(x,y); g.closePath(); g.clip(); const X=pts.map(p=>p[0]), Y=pts.map(p=>p[1]), a=Math.min(...X), b=Math.max(...X), t=Math.min(...Y), e=Math.max(...Y); g.strokeStyle=c; g.lineWidth=.9; g.beginPath(); for(let n=a-(e-t);n<b+(e-t);n+=6) { g.moveTo(n,t); g.lineTo(n+(e-t),e); g.moveTo(n,e); g.lineTo(n+(e-t),t) } g.stroke(); g.restore(); g.strokeStyle='#a8906a'; g.lineWidth=1.6; g.beginPath(); for(const [x,y] of pts) g.lineTo(x,y); g.closePath(); g.stroke() }
const fish=(k,x,y,c)=>{ const {o,poly}=k; o(x,y+5,3.4,6.6,DARK); o(x,y+5,2.4,5.6,c); poly([[x-3,y+14],[x,y+9],[x+3,y+14]],DARK); poly([[x-1.8,y+13.4],[x,y+10],[x+1.8,y+13.4]],c); o(x-.8,y+2,.7,.7,DARK); o(x+.8,y+6,.8,3,'#ffffff88') }
const bowl=(k,x,y,c,full)=>{ k.o(x,y+.6,5.6,3.4,DARK); k.o(x,y,4.8,2.8,c); k.o(x,y-.6,3.8,1.9,full?'#f0c070':shade(c,-.3)); if(full) k.o(x-1,y-.8,1.2,.8,'#7fae5a') }

export const BAY_HOMES={
  'room.bay_gate':{
    forms:['marill'], lights:[[60,70,54,'#ff9a4a'],[216,60,40],[180,160,44]],
    paint(k,map) {
      const {r,o,l,g,poly}=k, {W}=shell(k,map,{wall:'#c89a68',paper:'plank',low:'#a87448',trim:'#f0dcb0',beam:'#7a5238',floor:['boards','#d0a06c'],mat:'#3f8a9a'}); patches(k,W,2)
      k.pane(158,18,26,24,'#fff2d8',{cloth:'#e8806a',view:bay(k)})
      // Recipe with a bowl drawn on it.
      k.frame(119,18,26,26,'#a9744c',()=>{ r(119,18,26,26,'#fff6dc'); for(let n=0;n<4;n++) r(122,30+n*3.2,n%2?14:19,1.2,'#a89a88'); bowl(k,132,24,'#5a9ab0',1) })
      // Brick stove with the pot the whole village eats from.
      k.chest(25,62,70,32,'#c8785a',9); for(let j=0;j<3;j++) for(let n=0;n<6;n++) r(26+n*12-(j%2)*5+(n?0:j%2*5),73+j*7,10.4,6,shade('#c8785a',(noise(j,n)-.5)*.4)); o(60,90,13,10,DARK); r(47,90,26,4,DARK); o(60,91,11,8,'#4a2020'); r(72,20,14,44,DARK); r(73,20,12,43,'#b0684c'); r(73,20,3,43,'#d8907a'); r(70,17,18,5,DARK); r(71,18,16,3,'#d8907a')
      for(const u of [31,42]) { l(u,26,u,38,DARK,1.4); if(u<40) { o(u,42,4,4.6,DARK); o(u,42,3,3.6,'#a8b4bc') } else { r(u-3,38,6,8,DARK); r(u-2,39,4,6,'#c8a05a') } } r(26,24,24,3,DARK); r(26,24,24,1.6,'#a9744c')
      // Dish cupboard, mended bowls in front.
      k.shelf(193,42,46,52,3,'#9a6a48',(i,j,u,v)=>{ const c=['#7fb8c8','#f0dcb8','#e8907a','#a8c08a','#c8a8d8','#f0c060'][(i+j*4)%6]; if(j===2) { bowl(k,u,v-3,c); l(u-2,v-4,u+1,v-.6,GOLD,1); l(u,v-2.4,u+3,v-3.4,GOLD,1) } else if(j) bowl(k,u,v-3,c); else { o(u,v-5,5,5,DARK); o(u,v-5,4.2,4.2,c); o(u,v-5,2.4,2.4,shade(c,.4)) } })
      k.basket(204,32,22,9); for(let n=0;n<4;n++) o(208+n*5,31,3,2.8,['#e8883a','#d8c08a','#e8883a','#8fb85a'][n])
      // Long table with eight unlike bowls, chairs that do not match.
      k.rug(134,146,92,58,'#3f8a9a','#f0dcb0'); k.chest(146,166,68,24,'#b07a4c',17); for(let n=0;n<8;n++) bowl(k,154+n%4*17,172+(n>>2)*7,['#e8907a','#7fb8c8','#f0c060','#a8c08a','#c8a8d8','#fffaf0','#6f9ac0','#d8a878'][n],n!==5); for(const [u,c] of [[156,'#d8604e'],[180,'#5a8a9a'],[204,'#e0b04a']]) k.stool(u,205,c); k.stool(168,166,'#8fb070'); k.stool(194,166,'#a86a3c')
    },
    tall:[
      [167,17,112,64,58,k=>{ const {r,o,l}=k; k.shadow(25,167,46); for(const u of [26,68]) { l(u,166,u+3,118,DARK,4); l(u,166,u+3,118,'#a9744c',2.4) } r(25,121,48,4,DARK); r(25,121,48,2.6,'#c8965a'); for(let n=0;n<5;n++) { const u=34+n*8.2; l(u,124,u,128,'#fff2d8',1); fish(k,u,127,['#8fb0c4','#e8a07a','#8fb0c4','#c8b08a','#8fb0c4'][n]); if(n===4) { o(u+3,137,3,3,'#d0a06c') } } }]],
    over:{home_soup:64},
    live({art,g,k,now,s,pet,put,since}) {
      outside({g,s,now},158,18,26,24)
      const {r,o,l}=k, age=since('home_soup'), a=now*.6+(age<3?age*5:0)
      for(let n=0;n<4;n++) { const f=Math.sin(now*9+n*2); o(52+n*5.4,93-Math.abs(f)*2,3,4+f,'#ff8a3a'); o(52+n*5.4,94,1.7,2.4,'#ffe08a') } art.glow(60,90,24+Math.sin(now*7)*2,'#ff9a4a66')
      o(60,63,19,5,DARK); r(42,50,36,14,DARK); o(60,63,17.6,4.2,'#4a5a66'); r(43,50,34,13,'#4a5a66'); r(43,50,5,12,'#7a8c98'); o(60,50,18.4,6,DARK); o(60,50,17,5,'#7a8c98'); o(60,50.4,15,4,'#f0b860'); for(let n=0;n<6;n++) { const q=a+n*1.05; o(60+Math.cos(q)*(5+n%3*3.4),50.4+Math.sin(q)*(1.4+n%3*.8),1.6,1.1,['#e8703a','#7fae5a','#fffaf0'][n%3]) } l(60+Math.cos(a)*8,50+Math.sin(a)*2,68+Math.cos(a)*3,30,DARK,3.6); l(60+Math.cos(a)*8,50+Math.sin(a)*2,68+Math.cos(a)*3,30,'#d8a868',2); for(const s of [-1,1]) o(60+s*20,56,2.6,3,DARK)
      steam(art,g,56,46,now,{n:6,rise:age<4?40:26,size:age<4?1.5:1,alpha:.6})
      // Marill at the washing-up.
      pet('marill',108,161,{scale:.84,lift:Math.abs(Math.sin(now*5))*1.2}); put(166,()=>{ o(108,167,17,4,'#1a122838'); r(92,157,32,10,DARK); o(108,167,16,4,DARK); r(93,157,30,9,'#b07a4c'); o(108,166,15,3.4,'#b07a4c'); r(93,161,30,1.6,'#7a5238'); for(let n=0;n<9;n++) { const q=n*1.7; o(96+n*3,156+Math.sin(now*2+q)*1.2,3.6+noise(n,3)*1.6,3.2,n%3?'#ffffff':'#d8f0fa') } for(let n=0;n<4;n++) { const z=mod(now*.3+n/4,1); g.globalAlpha=1-z; g.strokeStyle='#d8f4ff'; g.lineWidth=1; g.beginPath(); g.arc(98+n*7+Math.sin(now+n)*3,152-z*26,1.4+n%2*1.4,0,7); g.stroke() } g.globalAlpha=1 })
    }
  },

  'room.bay_street':{
    forms:['krabby'], lights:[[60,50,46],[192,60,44],[120,130,44]],
    paint(k,map) {
      const {r,o,l,g,poly}=k, {W}=shell(k,map,{wall:'#a8c0b8',paper:'plank',low:'#6f8a86',trim:'#f4ead0',beam:'#6a5444',floor:['boards','#c89a6a'],mat:'#c8604e'}); patches(k,W,5)
      // Samples of knots.
      k.frame(117,17,30,27,'#8a5a3a',()=>{ r(117,17,30,27,'#fff2d8'); for(let n=0;n<6;n++) { const u=122.6+n%3*9, v=24+(n/3|0)*12; g.strokeStyle='#a8743a'; g.lineWidth=1.6; g.beginPath(); if(n===5) { o(u-2.4,v,2.4,1.8,'#d8483c'); o(u+2.4,v,2.4,1.8,'#d8483c'); l(u,v,u-2,v+5,'#d8483c',1.2); l(u,v,u+2,v+5,'#d8483c',1.2) } else { g.arc(u,v,2.8,n,n+5); g.moveTo(u-4,v-3+n%2*4); g.quadraticCurveTo(u,v+n%3*2,u+4,v+3); g.stroke() } } })
      // The frame with the big net; its free corner is being mended.
      k.shadow(25,95,70); for(const u of [27,91]) { r(u-2,16,6,79,DARK); r(u-1,17,4,77,'#a9744c'); r(u-1,17,1.4,77,'#d8a878') } r(23,18,76,6,DARK); r(23,19,76,4,'#b98458'); r(27,84,66,5,DARK); r(27,85,66,3,'#b98458'); net(g,[[30,24],[90,24],[90,76],[72,70],[54,80],[30,74]]); for(let n=0;n<5;n++) float(k,34+n*13,25,['#e8604e','#f0b84a','#5a9ab0','#e8604e','#7fae7a'][n])
      // Coils of rope, a window to the street.
      k.pane(160,17,28,22,'#fff6e0',{view:bay(k,1)}); for(const [u,v,q] of [[180,88,11],[202,89,10],[191,74,10]]) for(let n=0;n<4;n++) { o(u,v-n*3.4,q,q*.42,DARK); o(u,v-n*3.4,q-1,q*.42-.8,n%2?'#e0be86':'#c89e62'); if(n===3) { o(u,v-n*3.4,q*.45,q*.18,DARK); g.strokeStyle='#fff0c8'; g.lineWidth=.8; g.beginPath(); g.ellipse(u,v-n*3.4,q*.72,q*.28,0,3,6); g.stroke() } } l(202,20,202,54,DARK,3); o(203,56,3,2.6,DARK); for(const [u,c] of [[198,'#e8604e'],[206,'#f0b84a'],[202,'#5a9ab0']]) float(k,u,c==='#5a9ab0'?49:40,c)
      k.rug(80,122,88,50,'#c8604e','#f4ead0'); k.basket(100,130,17,10); for(const [u,c] of [[104,'#e88a9a'],[109,'#7fb8c8'],[113,'#f0c04a']]) { o(u,130,3.4,3,DARK); o(u,130,2.6,2.2,c) }
    },
    tall:[[190,166,152,54,42,k=>{ const {r,o}=k; k.shadow(169,191,46); r(168,158,48,32,DARK); r(169,159,46,30,'#a9744c'); r(171,163,42,23,'#fffaf0'); r(173,164,10,20,'#f4ead0'); r(173,164,10,2,'#fff'); r(185,163,28,23,'#5a9ab0'); for(let j=0;j<3;j++) for(let n=0;n<4;n++) r(186+n*7,164+j*7.4,6,6.4,['#e8907a','#f0c060','#7fb8c8','#a8c08a','#fffaf0'][(n+j*3)%5]); r(168,186,48,4,DARK); r(169,186,46,2.4,'#c8965a'); for(let n=0;n<4;n++) float(k,176+n*11,159,['#f0b84a','#e8604e','#7fae7a','#e8604e'][n]) }]],
    over:{home_net:70},
    live({art,g,k,now,s,pet,put,since}) {
      outside({g,s,now},160,17,28,22)
      const {r,o,l}=k, age=since('home_net'), sway=Math.sin(now*1.2)*1.4
      net(g,[[60,68],[88,68],[86+sway,82],[70+sway,86],[58+sway*.6,80]],'#f0dca8')
      if(age<2.6) { const q=age/2.6, a=q*9; put(97,()=>{ const x=70+Math.cos(a)*9*(1-q*.5), y=72+Math.sin(a)*6; l(60,60,x,y,'#fffaf0',1.2); r(x-5,y-2,10,4,DARK); r(x-4,y-1,8,2,'#e8b05a'); if(q>.8) { art.glow(70,72,14,'#ffe9a8cc'); o(70,72,2.2,2,'#d8483c') } }) }
      // Rocking chair with the net blanket.
      put(190,()=>{ const w=Math.sin(now*1.3)*.07; o(36,191,14,3,'#1a122838'); g.save(); g.translate(36,190); g.rotate(w); g.strokeStyle=DARK; g.lineWidth=4; g.beginPath(); g.arc(0,-28,29,.95,PI-.95); g.stroke(); g.strokeStyle='#8a5638'; g.lineWidth=2; g.beginPath(); g.arc(0,-28,29,.95,PI-.95); g.stroke(); r(-12,-38,24,32,DARK); r(-11,-37,22,30,'#b98458'); for(const u of [-7,-1,5]) r(u,-34,2.4,17,'#7a5238'); r(-13,-16,26,7,DARK); r(-12,-15,24,5,'#e8907a'); r(-12,-15,24,1.6,'#ffc0a8'); r(-13,-39,17,15,DARK); r(-12,-38,15,13,'#6fa8b8'); g.restore(); g.save(); g.translate(36,190); g.rotate(w); for(let n=0;n<4;n++) { l(-12+n*4,-38,-12+n*4,-25,'#c8e8ec',.8); l(-12,-37+n*3.6,3,-37+n*3.6,'#c8e8ec',.8) } for(let n=0;n<5;n++) l(-11+n*3.4,-25,-11+n*3.4,-21,'#6fa8b8',1); g.restore() })
      // Krabby snips threads and holds its scarf.
      const x=108+Math.sin(now*.7)*5; pet('krabby',x,189,{scale:.86,walk:true,phase:now}); put(190,()=>{ const s=Math.abs(Math.sin(now*5))*2; l(x+12,170,x+19,164-s,'#c9d3da',1.4); l(x+12,170,x+19,164+s,'#c9d3da',1.4); l(x-13,172,x-15+Math.sin(now*2),186,'#e88a9a',3.6); r(x-17,176,4,1.4,'#fffaf0'); r(x-17,181,4,1.4,'#fffaf0') })
    }
  },

  'room.bay_east':{
    forms:['sentret'], lights:[[48,70,46],[132,60,56,'#fff0c0'],[216,60,42]],
    paint(k,map) {
      const {r,o,l,g,poly}=k, {W}=shell(k,map,{wall:'#ecc88c',paper:'plank',low:'#dcae70',trim:'#fff6dc',beam:'#c8925a',floor:['boards','#e4b87c'],mat:'#7fae5a'})
      // The beam with everyone's names and a free space at its end.
      r(110,18,44,26,DARK); r(111,19,42,24,'#d8a468'); r(111,19,42,2,'#fff0c8'); for(let j=0;j<4;j++) for(let n=0;n<(j===3?1:3);n++) { const u=114+n*13, v=24+j*5; r(u,v,8,1.2,'#8a5a34'); r(u,v+2,5,1,'#8a5a34') } g.strokeStyle='#8a5a34'; g.lineWidth=.8; g.setLineDash([2,2]); g.strokeRect(128,38,22,4); g.setLineDash([]); for(const u of [113,151]) o(u,21,1.2,1.2,'#7a6a5a')
      k.pane(78,18,24,24,'#fff6e0',{view:bay(k)})
      // Clean white plaster to leave a hand on.
      r(156,14,38,54,'#c8a878'); r(157,15,36,52,'#fffaf0'); r(157,15,36,2,'#fff'); for(let n=0;n<8;n++) r(159+noise(n,3)*28,18+noise(3,n)*44,5,1,'#f0e6d4'); for(let n=0;n<4;n++) { r(196+0,.1,.1,.1,'#0000') }
      // New bed, quilt of four families.
      k.shadow(25,119,46); r(24,54,48,64,DARK); r(25,55,46,62,'#d09a5e'); r(25,55,46,10,'#ecc088'); r(25,55,46,2,'#fff0c8'); r(28,66,40,46,'#fffaf0'); r(31,67,34,11,DARK); r(32,68,32,9,'#fffdf4'); for(let j=0;j<4;j++) for(let n=0;n<5;n++) { const c=['#e8806a','#6fb0c8','#f0c050','#8fba78'][(n>2?1:0)+(j>1?2:0)]; r(28+n*8,81+j*8,8,8,(n+j)%2?c:shade(c,.35)); r(28+n*8,81+j*8,8,.8,'#ffffff55') } r(25,112,46,5,'#ecc088'); for(const u of [27,67]) { r(u-3,50,6,68,DARK); r(u-2,51,4,66,'#ecc088'); o(u,49,3.4,3.4,DARK); o(u,49,2.4,2.4,'#fff0c8') }
      // Shavings under the plane, tools on the wall.
      r(200,22,42,4,DARK); r(200,22,42,2.4,'#c8925a'); l(206,25,206,38,'#a9744c',2); r(202,37,8,5,DARK); r(203,38,6,3,'#8a98a2'); poly([[216,26],[232,26],[219,42]],DARK); poly([[217.6,27],[229,27],[219,40]],'#c9d3da'); l(237,25,237,42,DARK,3); l(237,25,237,41,'#e0a868',1.4)
      for(let n=0;n<16;n++) { const u=212+noise(n,1)*30, v=148+noise(1,n)*16; g.strokeStyle=n%2?'#fff0c0':'#e8c07c'; g.lineWidth=2; g.beginPath(); g.arc(u,v,2.6,n,n+4.4); g.stroke() } o(228,163,13,5,'#d8a86a66')
      k.rug(98,134,66,46,'#7fae5a','#fff2d8',{round:false}); k.crate(82,176,20,14,'#d8a468'); l(86,176,83,168,'#8a98a2',2); l(94,177,99,166,'#a9744c',3)
    },
    tall:[[190,165,148,54,46,k=>{ const {r,o,l,poly}=k; k.chest(169,170,46,20,'#c8925a',12); for(const [u,s] of [[176,1],[187,.8]]) { o(u,170,6*s,3*s,DARK); r(u-6*s,164-3*s,12*s,8*s,DARK); r(u-5*s,165-3*s,10*s,6*s,s===1?'#5a6a78':'#c8785a'); o(u,164-2.6*s,6*s,2*s,DARK); o(u,164-3*s,5*s,1.4*s,'#a8b4bc') } o(204,172,8,4,DARK); o(204,171.6,7,3,'#7fb8c8'); o(202,170,5,2,'#e8a07a'); o(206,169,5,2,'#8fb0c4'); poly([[210,171],[214,168],[214,173]],'#e8a07a'); r(195,155,12,2,DARK); r(196,176,8,6,'#fffaf0'); poly([[208,178],[212,175],[212,181]],'#d8483c'); poly([[208,178],[204,175],[204,181]],'#d8483c') }]],
    over:{home_print:66},
    live({art,g,k,now,s,h,pet,put,since,by}) {
      outside({g,s,now},78,18,24,24)
      const {r,o,l}=k, age=since('home_print')
      // Handprints of the two, and a small paw beside them.
      const hand=(x,y,c,s=1)=>{ o(x,y,4.4*s,4.6*s,c); for(let n=0;n<4;n++) l(x-3.4*s+n*2.3*s,y-3*s,x-4.4*s+n*3*s,y-(9.4-Math.abs(n-1.5)*1.2)*s,c,1.9*s); l(x+3.6*s,y+1*s,x+8*s,y-2.6*s,c,2*s) }
      if(h.prints?.[0]) hand(167,38,'#e2604e'); if(h.prints?.[1]) hand(183,45,'#4a9ab0'); if(h.prints?.some(q=>q)) { o(171,57,2.6,2.2,'#e0a040'); for(const u of [-3,0,3]) o(171+u,53.6-(u?0:.8),1.1,1.2,'#e0a040') }
      if(age<1.4) { const u=by('home_print')?183:167; art.glow(u,40,26*(1-age/1.4)+4,'#fff2b8cc'); for(let n=0;n<6;n++) { const a=n*PI/3; g.globalAlpha=1-age/1.4; o(u+Math.cos(a)*age*20,40+Math.sin(a)*age*16,1.4,1.4,n%2?'#e2604e':'#4a9ab0') } g.globalAlpha=1 }
      // The cradle rocks a little, a mobile of shells turns over it.
      put(94,()=>{ const w=Math.sin(now*1.1)*.06; o(216,95,22,3.4,'#1a122838'); g.save(); g.translate(216,92); g.rotate(w); g.strokeStyle=DARK; g.lineWidth=4; g.beginPath(); g.arc(0,-26,28,.9,PI-.9); g.stroke(); g.strokeStyle='#d09a5e'; g.lineWidth=2; g.beginPath(); g.arc(0,-26,28,.9,PI-.9); g.stroke(); r(-21,-24,42,18,DARK); r(-20,-23,40,16,'#ecc088'); for(let n=0;n<6;n++) r(-17+n*6.6,-20,2,12,'#c8925a'); r(-20,-26,40,6,DARK); r(-19,-25,38,4,'#fffaf0'); r(-5,-25,24,4,'#a8d8c8'); r(-22,-36,7,30,DARK); r(-21,-35,5,28,'#ecc088'); o(-18.4,-36,3,3,'#e8806a'); g.restore() })
      for(let n=0;n<3;n++) { const a=now*.6+n*2.1, x=216+Math.cos(a)*11, y=50+Math.sin(a)*2; l(216,43,x,y,'#8a6a4a',.8); l(x,y,x,y+5,'#8a6a4a',.8); o(x,y+7,2.8,2.6,DARK); o(x,y+7,2,1.9,['#ff9ab0','#ffd36b','#8fd0e0'][n]) }
      pet('sentret',60,189,{face:1,scale:.86}); const q=mod(now/6,1); if(q<.5) put(170,()=>{ const x=228-q*30+Math.sin(q*18)*4, y=140+q*44; g.strokeStyle='#fff0c0'; g.lineWidth=1.8; g.beginPath(); g.arc(x,y,2.4,q*12,q*12+4.4); g.stroke() })
    }
  },

  'room.bay_inlet':{
    forms:['corsola'], lights:[[48,70,44,'#a8e8e8'],[110,60,48],[180,60,40]],
    paint(k,map) {
      const {r,o,l,g,poly}=k, {W}=shell(k,map,{wall:'#a8d8d0',paper:'plank',low:'#6fb0b0',trim:'#fff6e4',beam:'#8a6a54',floor:['boards','#dcb888'],mat:'#e8907a'}); patches(k,W,9)
      k.pane(28,18,30,26,'#fff6e4',{view:bay(k)})
      const shell1=(x,y,c,s)=>{ poly([[x-4*s,y+3*s],[x-5*s,y-1*s],[x-2.6*s,y-4*s],[x,y-5*s],[x+2.6*s,y-4*s],[x+5*s,y-1*s],[x+4*s,y+3*s]],DARK); poly([[x-3*s,y+2*s],[x-4*s,y-1*s],[x-2*s,y-3*s],[x,y-4*s],[x+2*s,y-3*s],[x+4*s,y-1*s],[x+3*s,y+2*s]],c); for(const q of [-2,0,2]) l(x,y+2*s,x+q*s,y-3*s,shade(c,-.25),.7) }
      k.frame(117,17,30,27,'#c89a6a',()=>{ r(117,17,30,27,'#fff8ea'); for(let j=0;j<3;j++) for(let n=0;n<3;n++) shell1(123+n*9,23+j*8,['#ffb0a0','#ffd890','#a8d8e8','#d8b8e8','#fff0d8'][(j*2+n)%5],.7) })
      // Tub for the coral, towels.
      o(48,95,26,4,'#1a122838'); r(24,72,48,20,DARK); o(48,92,24,4,DARK); r(25,73,46,18,'#b98458'); o(48,91,23,3.4,'#b98458'); for(let n=0;n<7;n++) r(28+n*6.6,74,1,18,'#8a5a3a'); r(25,78,46,2.4,'#8a98a2'); r(25,87,46,2.4,'#8a98a2'); o(48,72,24,6.4,DARK); o(48,71.6,22.6,5.4,'#7fd0dc')
      
      // Shell path on the floor, posts of the hammock.
      for(let n=0;n<13;n++) { const u=82+noise(n,2)*100, v=110+noise(2,n)*84; shell1(u,v,['#ffd0c0','#fff0d8','#c8e4ec'][n%3],.6) } k.rug(120,150,38,20,'#e8907a','#fff6e4',{round:true})
      for(const u of [148,212]) { r(u-3,30,7,65,DARK); r(u-2,31,5,63,'#a9744c'); r(u-2,31,1.6,63,'#d8a878') }
      // Shelf of driftwood with shells beside the hammock.
      r(158,30,46,4,DARK); r(158,30,46,2.6,'#c8a078'); for(let n=0;n<4;n++) shell1(164+n*11,26,['#a8d8e8','#ffb0a0','#ffd890','#d8b8e8'][n],.9)
    },
    tall:[
      [190,21,158,54,34,k=>{ const {r,o,poly}=k; k.chest(25,176,46,14,'#c89a6a',7); for(let n=0;n<5;n++) { const u=30+n*9, c=['#8fd0b8','#a8d8e8','#d8e8b0','#c8c0e8','#ffd8c0'][n]; r(u-3.6,166,7.4,13,DARK); r(u-1.8,161,3.8,6,DARK); r(u-2.8,167,5.6,11,c); r(u-1.2,162,2.4,5,c); r(u-1.4,160,3,3,'#a9744c'); r(u-1.4,169,3,7,'#fffaf0'); r(u-2.6,168,1,8,'#ffffffaa') } }],
      [190,163,150,56,44,k=>{ const {r,o,poly}=k; k.shadow(169,191,46); r(168,168,48,22,DARK); r(169,169,46,20,'#a9744c'); r(171,171,42,15,'#f0dcaa'); poly([[195,171],[213,171],[213,186],[201,186]],'#7fd0dc'); poly([[193,171],[196,171],[202,186],[199,186]],'#fffaf0'); for(const [u,v,c] of [[175,176,'#e8806a'],[183,174,'#6fb0c8'],[190,178,'#f0c050'],[178,182,'#8fba78'],[188,184,'#d89ac0']]) { r(u-2,v-1,5,4,DARK); r(u-1.4,v-.6,3.8,3,'#fffaf0'); poly([[u-3,v],[u+.5,v-4],[u+4,v]],c) } o(206,180,2.4,1.6,'#4a7ab0'); r(171,171,42,1.4,'#d8bc84') }]],
    over:{home_shell:52},
    live({art,g,k,now,s,pet,put,since,count}) {
      outside({g,s,now},28,18,30,26)
      const {r,o,l,poly}=k, age=since('home_shell')
      const spit=mod(now,7); pet('corsola',48,78+Math.sin(now*1.6)*.8,{scale:.84,sort:93}); put(94,()=>{ o(48,75.4,21,3,'#a8e8ec'); o(40+Math.sin(now)*3,75,6,1,'#fff'); if(spit<1.1) for(let n=0;n<6;n++) { const q=clamp(spit*1.2-n*.04,0,1); if(q<1) { g.globalAlpha=1-q*.6; o(56+q*30,62-Math.sin(q*PI)*18+q*26,1.8,1.8,'#a8e8f8') } } g.globalAlpha=1 })
      // Hammock.
      put(94.5,()=>{ const w=Math.sin(now*.9)*1.6; for(let n=0;n<5;n++) { l(150,44+n*1.4,163,60+n*2+w,'#e8d4a8',1); l(211,44+n*1.4,198,60+n*2+w,'#e8d4a8',1) } poly([[160,58+w],[171,70+w],[181,73+w],[191,70+w],[201,58+w],[196,76+w],[181,84+w],[165,76+w]],DARK); poly([[161.4,61+w],[171,72+w],[181,75+w],[191,72+w],[199.6,61+w],[195,75+w],[181,82.6+w],[166,75+w]],'#e8907a'); for(const [u,v] of [[168,72],[176,77],[186,77],[193,72]]) r(u,v+w-1,3,7,'#fff6e4'); o(166,64+w,6,4.4,DARK); o(166,64+w,5,3.4,'#fffaf0') })
      // Shell chime from the ceiling.
      const hit=age<4?(1-age/4):0; put(110,()=>{ r(78,11,30,4,DARK); r(78,12,30,2,'#c8a078'); for(let n=0;n<6;n++) { const a=Math.sin(now*1.3+n)*.05+Math.sin(age*9+n*1.3)*.34*hit, L=18+[8,16,24,22,14,6][n], x=81+n*5; g.save(); g.translate(x,14); g.rotate(a); l(0,0,0,L,'#fffaf0',.9); for(let q=8;q<L;q+=8) o(0,q,1.7,1.7,'#a8d8e8'); o(0,L+2,3.2,2.9,DARK); o(0,L+2,2.4,2.1,['#ffb0a0','#ffd890','#a8d8e8','#fff0d8','#d8b8e8','#ffb0a0'][n]); g.restore() } if(hit>.2) { const n=mod(count('home_shell')-1,3); g.globalAlpha=hit; g.strokeStyle=['#fff2b8','#a8e8f8','#d8b8f8'][n]; g.lineWidth=1.6; for(let q=0;q<3;q++) { const z=mod(age*(1.2-n*.35)+q/3,1); g.globalAlpha=(1-z)*hit; g.beginPath(); g.ellipse(93,42,8+z*44,6+z*26,0,0,7); g.stroke() } g.globalAlpha=1 } })
    }
  },

  'room.bay_shore':{
    forms:['chinchou'], lights:[[48,50,56,'#ffe08a'],[36,176,34,'#ff9a4a'],[84,154,34,'#a8e8ff'],[168,60,36]],
    paint(k,map) {
      const {r,o,l,g,poly}=k, {W}=shell(k,map,{wall:'#5f7f9a',paper:'plank',low:'#46617a',trim:'#e8dcb8',beam:'#5a4438',floor:['boards','#a87a54'],mat:'#e0a83a'}); patches(k,W,13)
      // Old photograph.
      k.frame(119,19,26,23,'#8a5a3a',()=>{ r(119,19,26,23,'#e8d8b4'); r(119,33,26,9,'#b8a47c'); poly([[124,34],[138,34],[135,38],[127,38]],'#7a644a'); o(138,27,5,4,'#a08a64'); r(136,28,4,8,'#a08a64'); o(136.6,26,.8,.8,'#4a3a2a'); r(141,22,2,3,'#a08a64'); for(const u of [128,132]) { o(u,31,1.6,1.8,'#5a4a38') } })
      // Broad window over the bay with a deep sill.
      k.pane(27,17,42,38,'#e8dcb8',{view:(x,y,w,h)=>{ r(x,y,w,h*.55,'#a8daea'); r(x,y+h*.4,w,h*.15,'#e4f3ee'); r(x,y+h*.55,w,h*.45,SEA); r(x,y+h*.55,w,1,'#d8f4f4'); for(let n=0;n<5;n++) r(x+noise(n,x)*w*.8,y+h*(.64+n*.07),6,1,'#a8dce4'); poly([[x,y+h*.58],[x+13,y+h*.46],[x+17,y+h*.58]],'#6f8f86') }})
      k.chest(25,68,46,26,'#8a5a3a',10); k.doors(27,81,42,11,2,'#8a5a3a')
      // Ship model on its shelf.
      k.chest(145,72,46,22,'#8a5a3a',7); k.books(147,92,40,8,10); poly([[149,58],[187,58],[181,69],[155,69]],DARK); poly([[150.6,59],[185.4,59],[180,68],[156,68]],'#b06a44'); r(152,61,32,1.6,'#fff2d8'); for(const u of [160,174]) { l(u,58,u,28,DARK,2.4); l(u,58,u,29,'#d8a878',1.2) } poly([[150,54],[158.6,32],[158.6,54]],DARK); poly([[151.6,53],[157.8,35],[157.8,53]],'#fffaf0'); poly([[162,54],[162,31],[173,54]],DARK); poly([[163,53],[163,34],[171.4,53]],'#fff2dc'); poly([[176,54],[176,32],[186,54]],DARK); poly([[177,53],[177,35],[184.4,53]],'#fffaf0'); o(180,49,2.2,1.4,'#e2483c'); poly([[177.6,49],[176.8,47.4],[176.8,50.6]],'#e2483c'); r(160,69,18,3,DARK)
      k.rug(98,112,72,44,'#3f6f86','#e8dcb8')
      for(let n=0;n<3;n++) { const v=112+n*9; l(196,v,200,v+3,'#e8dcb8',1) }
    },
    tall:[
      [190,20,134,34,58,k=>{ const {r,o}=k; o(36,191,14,3.4,'#1a122840'); r(32,134,8,20,DARK); r(33,134,6,20,'#4a5058'); r(24,152,24,34,DARK); r(25,153,22,32,'#4a5058'); r(25,153,22,3,'#7a848c'); r(28,162,16,14,DARK); r(29,163,14,12,'#5a2222'); for(const u of [26,43]) r(u,185,4,5,DARK); r(22,150,28,4,DARK); r(23,150.6,26,2,'#7a848c'); r(27,179,18,3,'#5a636c') }],
      [190,142,152,54,42,k=>{ const {r,o,l,g}=k; k.chest(145,164,46,26,'#a9744c',16); r(147,166,40,13,'#f4e6c0'); r(147,166,40,1,'#fffaf0'); r(147,174,40,5,'#b8d8d8'); l(150,170,162,172,'#a8906a',1); l(162,172,180,169,'#a8906a',1); g.strokeStyle='#3f7fb8'; g.lineWidth=2.4; g.beginPath(); for(let n=0;n<22;n++) g.lineTo(158+n,171.4+Math.sin(n*.55)*2.4); g.stroke(); o(181,170,3,2.6,'#3f7fb8'); o(181.6,169.4,.7,.7,'#fff'); r(180,171.4,2.4,.8,'#fffaf0'); r(185,160,4,8,DARK); r(186,161,2,6,'#c8a45a'); o(151,164,4,2.6,DARK); o(151,163.6,3,1.8,GOLD); l(151,163.6,152,162,'#d8483c',1) }]],
    over:{home_lamp:78},
    live({art,g,k,now,s,h,pet,put,since}) {
      outside({g,s,now},27,17,42,38)
      const {r,o,l,poly}=k, on=h.lamp, age=since('home_lamp'), f=on?.9+.1*Math.sin(now*6):0
      // A boat far out, a golden road on the water once the lamp burns.
      g.save(); g.beginPath(); g.rect(27,17,42,38); g.clip(); if(on) for(let n=0;n<7;n++) { g.globalAlpha=.55+.3*Math.sin(now*2+n); r(47-(3+n)+Math.sin(now*1.6+n)*1.6,39+n*2.2,6+n*2,1.2,'#ffd98a') } g.globalAlpha=1; const x=32+mod(now*.8,44), y=39+Math.sin(now*1.3)*.6; poly([[x-4,y],[x+4,y],[x+2.6,y+2.4],[x-2.6,y+2.4]],'#2a2438'); l(x,y,x,y-7,'#2a2438',1); if(on) o(x,y-7,1.2,1.2,'#ffe9a8'); g.restore()
      if(on) { art.glow(48,56,40*f+(age<1.5?20:0),'#ffd98a99'); g.globalAlpha=.16; poly([[44,52],[52,52],[84,214],[14,214]],'#ffe9a8'); g.globalAlpha=1 }
      r(41,66,14,5,DARK); r(42,67,12,3,'#c8a45a'); r(42,50,12,17,DARK); r(43,51,10,15,on?'#ffe9a8':'#7a93a4'); r(43,51,2.4,15,'#ffffff88'); if(on) { o(48,59,2.6,5*f,'#ff9a3a'); o(48,60.6,1.5,3*f,'#fff6d8') } poly([[40,51],[56,51],[51,44],[45,44]],DARK); poly([[41.6,50],[54.4,50],[50,45],[46,45]],'#c8a45a'); g.strokeStyle='#c8a45a'; g.lineWidth=1.4; g.beginPath(); g.arc(48,43,4,PI,0); g.stroke()
      // Kettle on the stove.
      put(191,()=>{ for(let n=0;n<3;n++) o(32+n*4,174-Math.abs(Math.sin(now*8+n))*2,2.4,3.6,n%2?'#ffd36b':'#ff8a3a'); art.glow(36,170,18,'#ff9a4a77'); const j=Math.sin(now*22)*.5; o(36,145+j,8.4,6,DARK); o(36,145+j,7.2,4.9,'#c8604e'); o(34,143+j,2.6,1.6,'#ff9a8a'); r(34,138+j,4,2,DARK); l(43,145+j,47,141+j,DARK,2.6); g.strokeStyle=DARK; g.lineWidth=1.6; g.beginPath(); g.arc(36,140+j,5,PI,0); g.stroke(); steam(art,g,48,139,now,{n:4,rise:22}) })
      // The living lamp in its tank; it brightens with the other one.
      put(166,()=>{ o(84,167,18,4,'#1a122840'); r(67,160,34,7,DARK); r(68,161,32,5,'#8a5a3a'); r(67,136,34,26,DARK); r(68,137,32,24,'#3f86a8'); r(68,137,32,2,'#c8f0f8'); r(68,157,32,4,'#e0c890') ; for(const [u,n] of [[71,9],[74,6],[97,8]]) l(u,158,u+Math.sin(now*1.4+u)*1.6,158-n,'#5fae7a',2); for(let n=0;n<4;n++) { const z=mod(now*.4+n/4,1); g.globalAlpha=1-z; o(72+n*8,156-z*16,1,1,'#d8f6ff') } g.globalAlpha=1; art.glow(84,146,on?26:14,on?'#ffe9a8aa':'#ffe9a855') }); pet('chinchou',84+Math.sin(now*.6)*5,158+Math.sin(now*1.1)*1.6,{scale:.7,sort:166.5}); put(167,()=>{ g.globalAlpha=.22; r(68,138,32,23,'#7fd0f0'); g.globalAlpha=.6; r(70,139,1.6,18,'#fff'); g.globalAlpha=1 })
    }
  },
}
