// The five houses of Tide Town one can enter. Each looks inside like what it is outside: the dome and
// the glass house of the research house, the skylight of the photo studio, the boat timbers of the
// tackle shop, the oven left of the door in the bakery and the round tower of the lighthouse.
// Furniture stands exactly on the cells listed in server/world/furniture.py.
import { shell, shade, noise, mod, steam, PI, DARK, CREAM, GOLD } from './kit.js'

const range=(n,f)=>{ for(let i=0;i<n;i++) f(i) }
const SEA=(r,o)=>(x,y,w,h)=>{ r(x,y,w,h,'#a9dcea'); r(x,y+h*.5,w,h*.5,'#3f8fae'); r(x,y+h*.5,w,1,'#e8f8fa'); o(x+w*.3,y+h*.28,w*.16,2,'#ffffffcc'); r(x+w*.55,y+h*.66,w*.2,1,'#bfe8f0') }
// A round window in a brass ring, the sea outside.
const porthole=({r,o,g},x,y,q,c=GOLD)=>{ o(x,y,q+4,q+4,DARK); o(x,y,q+3,q+3,shade(c,-.15)); o(x-1,y-1,q+1.6,q+1.6,shade(c,.3)); g.save(); g.beginPath(); g.arc(x,y,q,0,7); g.clip(); SEA(r,o)(x-q,y-q,q*2,q*2); g.restore(); range(6,n=>o(x+Math.cos(n*PI/3)*(q+2.2),y+Math.sin(n*PI/3)*(q+2.2),.9,.9,DARK)) }
// The narrow counter under the middle of the wall, where the page's button for the shop is.
const counter=(k,c,top)=>{ k.chest(104,46,56,26,c,8); top?.() }

export const TIDE_ROOMS={
  'room.lab':{
    lights:[[132,34,50,'#d8f0ff'],[206,40,44,'#e4ffd8'],[190,132,34]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#eef0e4',paper:'plank',low:'#6fa69a',trim:'#d9cfae',beam:'#5a7f86',floor:['tiles','#dfe9e2','#a9c9c4'],mat:'#3f8f7c'})
      // The copper dome over the middle, open to the stars, with the telescope in its slit.
      g.save(); g.beginPath(); g.rect(80,4,104,46); g.clip(); o(132,52,50,48,DARK); o(132,52,47,45,'#5fa58f'); range(7,n=>{ const a=PI+(n+.5)*PI/7; l(132,52,132+Math.cos(a)*47,52+Math.sin(a)*45,'#3f7f70',1.6) }); o(132,52,44,42,'#7fc0aa55')
      poly([[121,52],[125,6],[141,6],[145,52]],DARK); poly([[123,52],[127,8],[139,8],[143,52]],'#24386a'); range(12,n=>r(126+noise(n,2)*14,10+noise(3,n)*34,1,1,'#fff6c8')); g.restore()
      l(128,48,148,18,DARK,9); l(128,48,148,18,GOLD,6); l(127,46,146,17,'#fff0a8',1.6); l(146,21,151,14,DARK,11); l(146,21,151,14,'#c98f2e',8)
      // The glass house: seedlings behind panes on the right.
      r(166,12,80,40,DARK); r(168,14,76,37,'#bfe6d6'); range(9,n=>k.fern(173+n*8.6,50,.62+noise(n,4)*.4,n%3?'#5fa05a':'#8cbf5a')); range(5,n=>k.flower(178+n*15,49,['#e58fa8','#f2c33c','#b79cf0'][n%3],10+n%2*6)); range(5,n=>r(168+n*19,14,1.6,37,'#f7fbf4')); r(168,30,76,1.6,'#f7fbf4'); poly([[172,50],[190,14],[198,14],[180,50]],'#ffffff44')
      // Tide tables and a drawn Mareep on the left.
      k.frame(27,18,24,26,'#7f9a8f',()=>{ r(27,18,24,26,'#3c5450'); range(3,n=>{ for(let x=0;x<20;x++) r(29+x,25+n*7+Math.sin(x*.6+n)*2.4,1.4,1,['#f2e6c0','#8fc7d8','#e8a35c'][n]) }) })
      k.frame(60,20,18,20,'#c9964f',()=>{ o(69,31,6,5,'#f2d86a'); o(66,28,3,2.6,'#f7eab0'); o(71,28,3,2.6,'#f7eab0'); r(66,34,1.6,4,DARK); r(71,34,1.6,4,DARK) })
      counter(k,'#8fb0a4',()=>{ r(118,38,28,9,DARK); poly([[119,45],[119,39],[132,41],[145,39],[145,45],[132,47]],'#fffaf0'); range(3,n=>{ r(122,41+n*1.4,7,.6,'#8aa0a8'); r(135,41+n*1.4,7,.6,'#8aa0a8') }); k.jar(152,46,'#8fc7d8',8) })
      // Aquarium, a cabinet of bottles, the bench with a microscope.
      k.shadow(25,96,46); r(24,64,48,31,DARK); r(26,66,44,21,'#4fa6c4'); r(26,66,44,3,'#d8f4f8'); r(26,83,44,4,'#e3c98f'); range(5,n=>l(30+n*9,84,29+n*9+n%2*3,74-n%3*3,'#4f9a5c',2)); r(25,88,46,6,'#7a5a3a'); r(25,88,46,1,'#c99a62')
      k.shelf(169,56,70,39,2,'#8a6a4a',(i,j,u,v)=>j===1&&i===5?k.jar(u,v,'#fffaf0',6):k.jar(u,v,['#e8a35c','#8fc7d8','#b79cf0','#8cbf5a'][(i+j*2)%4],10),6)
      k.chest(169,122,46,44,'#c9b48a',20); r(174,118,3,14,DARK); l(177,120,184,126,DARK,4); l(177,120,184,126,'#6d7480',2); r(172,131,14,3,DARK); k.jar(196,136,'#e58fa8',8); k.jar(206,138,'#8fc7d8',11); r(188,140,10,5,'#fffaf0'); k.doors(171,146,42,17,2,'#b89a6a')
      k.pot(234,186); k.bush(234,172,1); k.pot(30,184); k.fern(30,174,1.1)
    },
    live({art,g,k,now}) {
      const {o,r}=k
      range(3,n=>{ const x=32+mod(now*7+n*15,36), up=Math.sin(now*1.3+n*2)*4; o(x,76+up,3,1.8,['#ef8a4a','#f2d86a','#e58fa8'][n]); r(x-5,75+up,2,2.4,['#ef8a4a','#f2d86a','#e58fa8'][n]) })
      range(4,n=>{ const q=mod(now*.5+n/4,1); o(36+n*9,84-q*16,1,1,'#eafcff') })
      const s=mod(now,9); if(s<1) o(128+s*12,12+s*18,1.2,1.2,'#fffbe0')
      steam(art,g,206,126,now,{n:3,rise:12,size:.6})
    }
  },
  'room.photo_studio':{
    lights:[[48,96,34,'#ff5a4a'],[212,44,48,'#fff4d8'],[132,44,40]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#e4d2dc',paper:'stripe',low:'#7a5468',trim:'#f2d9b0',beam:'#5b4a5e',floor:['boards','#b98a74'],mat:'#8a5a86'})
      // The skylight of the mansard roof, daylight falling in a slanting patch.
      r(82,8,100,32,DARK); poly([[88,10],[176,10],[180,38],[84,38]],'#bfe4f0'); range(5,n=>l(92+n*20,10,90+n*21,38,CREAM,1.6)); l(86,24,178,24,CREAM,1.6); poly([[96,72],[168,72],[204,190],[120,190]],'#fff6d018')
      // A painted backdrop with the sea on a roller, where people pose.
      r(172,14,70,6,DARK); r(173,15,68,3,'#c99a62'); r(176,19,62,64,DARK); r(177,20,60,62,'#bfe0ea'); o(222,34,7,7,'#fff3c0'); r(177,52,60,30,'#4f9ab8'); range(7,n=>r(180+n*8,56+n%3*8,8,1,'#dff4f6')); poly([[192,62],[210,62],[206,68],[196,68]],'#c8483c'); poly([[200,60],[200,40],[212,58]],'#fffaf0'); r(174,81,66,4,'#c99a62'); range(3,n=>r(178+n*22,85,18,3,'#e9d3b0'))
      // Finished pictures over the counter's side.
      for(const [x,y,c,d] of [[28,16,'#bfe0ea','#3f86bd'],[52,20,'#f6c98a','#7a5c86']]) k.frame(x,y,16,18,'#c98f2e',()=>{ r(x,y,16,18,c); r(x,y+10,16,8,d); o(x+8,y+8,3,3,'#fff3c0') })
      counter(k,'#a5788f',()=>{ k.block(110,36,17,11,'#6b4a5e',1); o(118,41,3.6,3.6,'#28405e'); range(3,n=>{ r(134+n*7,38-n%2*2,6,8,DARK); r(134.6+n*7,38.6-n%2*2,5,7,'#fffaf0'); r(135.4+n*7,39.4-n%2*2,3.4,4,['#8fc7d8','#e8a35c','#8cbf5a'][n]) }) })
      // The darkroom: a black booth, its curtain not quite closed.
      k.shadow(25,143,46); r(24,48,48,95,DARK); r(26,50,44,91,'#3b2f42'); r(26,50,44,5,'#6b5872'); r(30,60,36,79,'#2a1418'); r(30,60,36,30,'#7a2024'); r(32,118,32,3,'#8a5a3a'); r(35,113,9,5,'#5f8aa0'); r(50,112,8,6,'#c9b48a'); range(4,n=>r(48+n*5,60,4,79,shade('#5a3f6a',n%2?.16:-.1))); r(32,52,20,4,'#c8483c')
      // The big camera on its tripod.
      o(108,142,14,3.4,'#1a122840'); for(const x of [97,108,119]) { l(108,122,x,142,DARK,4); l(108,122,x,142,'#b07a48',2) } k.block(98,98,20,18,'#7d5238',2); range(4,n=>r(101+n*1.8,116,1,4,DARK)); poly([[100,116],[116,116],[113,123],[103,123]],DARK); o(108,107,6.6,6.6,DARK); o(108,107,5.4,5.4,GOLD); o(108,107,4,4,'#28405e'); o(106.6,105.6,1.2,1,'#f4fbff'); poly([[96,98],[120,98],[123,106],[118,103],[112,99]],'#4a3a5a')
      // The bench for those who wait, with two paw marks; props in a chest.
      k.chest(169,142,70,24,'#8a5a86',11); r(171,143,66,8,'#d99ab0'); r(171,143,66,1.6,'#ffd8e0'); for(const x of [198,212]) { o(x,148,2,1.6,'#a8687f'); range(3,n=>o(x-2+n*2,145.6,.7,.7,'#a8687f')) }
      k.basket(226,176,14,10); o(233,175,6,3.4,'#f2c33c'); r(228,170,9,4,'#c8483c'); k.pot(30,186,'#8a5a86'); k.fern(30,176,1)
    },
    live({art,g,k,now}) {
      const {r,l,o}=k; l(28,68,68,70,'#d9c49a',1); range(4,n=>{ const a=Math.sin(now*1.2+n)*.12; g.save(); g.translate(33+n*9,69); g.rotate(a); r(-3,0,6,8,'#f0c0b8'); r(-2,1,4,5,['#a85a5a','#8a3a4a'][n%2]); g.restore() })
      art.glow(48,64,18+Math.sin(now*3)*1.5,'#ff5a4a66')
      const q=mod(now+4,14); if(q<.25) { art.glow(108,100,46,'#ffffffcc'); o(108,96,5,3,'#ffffff') }
      if(q<.25) for(const x of [186,230]) o(x,26,3,3,'#ffffff')
    }
  },
  'room.tackle_shop':{
    lights:[[72,34,42],[192,78,48,'#a8ecff'],[132,40,40]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#8fb0ac',paper:'plank',low:'#5f7f88',trim:'#e8d9b0',beam:'#7a5a40',floor:['boards','#a58a70'],mat:'#2f6f86'})
      // Timbers of the boat whose planks became this house, bent up to the ceiling.
      for(const [a,b] of [[16,40],[92,74],[172,190],[248,224]]) { g.strokeStyle=DARK; g.lineWidth=9; g.beginPath(); g.moveTo(a,72); g.quadraticCurveTo(a,16,b,5); g.stroke(); g.strokeStyle='#b0835a'; g.lineWidth=6; g.beginPath(); g.moveTo(a,72); g.quadraticCurveTo(a,16,b,5); g.stroke() }
      porthole(k,54,32,12); porthole(k,210,30,12)
      // Rods on hooks and a carved fish as the sign of the house.
      range(4,n=>{ l(100+n*4,44,112+n*17,12,DARK,2.6); l(100+n*4,44,112+n*17,12,['#c99a62','#8a5a34','#d8b070','#5a8a6a'][n],1.4); o(103+n*4,39,2,2,GOLD) }); 
      counter(k,'#7f9a98',()=>{ r(108,37,22,10,DARK); r(109,38,20,8,'#fffaf0'); range(3,n=>r(111,39.6+n*2,16,.8,'#6f8fa0')); range(4,n=>{ o(137+n*5.6,43,2.4,2.4,DARK); o(137+n*5.6,43,1.8,1.8,['#c8483c','#f2c33c','#3f8f92','#fffaf0'][n]) }) })
      // The baskets, and the board with the unfinished game under them.
      k.shadow(25,143,22); r(24,132,24,11,DARK); r(25,133,22,9,'#d8b070'); range(8,n=>r(26+n%4*5.2,134+Math.floor(n/4)*4,2.6,3.6,'#6b4630')); k.basket(26,114,19,17); k.basket(28,98,16,15,'#b9803f'); l(34,99,30,88,'#7f8f98',2); l(40,99,43,90,'#5f8aa0',2)
      // The long tank.
      k.shadow(145,96,94); r(144,58,96,38,DARK); r(146,60,92,26,'#4fb0cc'); r(146,60,92,3,'#e4f8fa'); r(146,81,92,5,'#e3c98f'); range(9,n=>l(152+n*10,82,150+n*10+n%3*3,70-n%4*3,n%2?'#4f9a5c':'#7fb86a',2)); o(172,82,7,4,'#8f8a86'); o(212,82,5,3,'#b0a79c'); r(145,87,94,8,'#6f5238'); r(145,87,94,1.4,'#c99a62')
      // The net with too large meshes, on its frame, floats along the rim.
      k.shadow(169,167,70); r(168,118,72,4,DARK); r(169,119,70,2,'#c99a62'); r(168,118,4,48,DARK); r(236,118,4,48,DARK); g.save(); g.beginPath(); g.moveTo(171,122); g.lineTo(237,122); g.lineTo(237,146); g.quadraticCurveTo(204,176,171,150); g.clip(); range(24,n=>{ l(112+n*8,120,162+n*8,170,'#e6d2a4',1); l(170+n*8,120,120+n*8,170,'#cdb27c',1) }); g.restore(); range(6,n=>{ o(176+n*12,123,3.4,3,DARK); o(176+n*12,122.6,2.6,2.4,n%2?'#c8483c':'#fffaf0') }); r(168,163,72,3,DARK)
      for(const [x,y] of [[226,184],[36,184]]) { o(x,y+3,11,3,'#1a122838'); range(4,n=>{ g.strokeStyle=n%2?'#e6d2a4':'#b89a62'; g.lineWidth=2; g.beginPath(); g.ellipse(x,y-n*2,10-n,4,0,0,7); g.stroke() }) }
    },
    live({k,now}) {
      const {o,r}=k
      range(5,n=>{ const f=Math.sin(now*.35+n*1.7), x=192+f*36, d=Math.cos(now*.35+n*1.7)>0?1:-1, y=66+n*3+Math.sin(now+n)*1.6, c=['#ef8a4a','#f2d86a','#c8483c','#e8e2f0','#8a6ab0'][n]; o(x,y,4,2.2,c); r(x-d*6-1,y-1.6,2.4,3.2,c); r(x+d*2,y-1,1,1,DARK) })
      range(5,n=>{ const q=mod(now*.45+n/5,1); o(156+n*18,80-q*17,1.1,1.1,'#eafcff') })
      const q=mod(now,13); if(q<3) { o(212,80-Math.sin(q/3*PI)*2,5,2,'#f0c8b0'); r(210,79,1,1,DARK); r(214,79,1,1,DARK) }
    }
  },
  'room.bakery':{
    lights:[[60,100,58,'#ff9a4a'],[132,44,44],[214,90,40]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#f3dfb4',paper:'plaster',low:'#c9824c',trim:'#fff0d0',beam:'#9a6240',floor:['tiles','#f2d3a0','#d98a5a'],mat:'#c8483c'})
      // The oven, as round and red as its back in the street, with the foot of the tall chimney.
      const brick=(x,y,w,h)=>{ for(let j=0;j*6<h;j++) for(let n=-(j%2)*5;n<w;n+=11) { const a=Math.max(0,n), b=Math.min(w,n+10); if(b>a) { r(x+a,y+j*6,b-a,Math.min(5,h-j*6),shade('#b86f52',(noise(j,n+x)-.5)*.34)) } } }
      k.shadow(24,119,72); r(42,4,36,40,DARK); r(43,5,34,39,'#8a4a3a'); brick(44,5,32,38)
      g.save(); g.fillStyle=DARK; g.beginPath(); g.ellipse(60,74,38,40,0,PI,0); g.lineTo(98,118); g.lineTo(22,118); g.fill(); g.beginPath(); g.ellipse(60,74,36,38,0,PI,0); g.lineTo(96,117); g.lineTo(24,117); g.clip(); r(22,34,76,84,'#8a4a3a'); brick(24,36,72,81); g.restore()
      g.fillStyle=DARK; g.beginPath(); g.arc(60,96,22,PI,0); g.lineTo(82,112); g.lineTo(38,112); g.fill(); g.fillStyle='#5a241c'; g.beginPath(); g.arc(60,96,18,PI,0); g.lineTo(78,109); g.lineTo(42,109); g.fill(); r(32,110,56,7,DARK); r(33,111,54,4,'#cfc6b4')
      l(90,74,90,112,DARK,3); l(90,74,90,111,'#d8a868',1.6); r(86,106,9,12,DARK); r(87,107,7,10,'#e8c48a')
      // The bay window with its loaves, from within, and a pretzel on a cord.
      k.pane(182,18,52,22,'#9a6240',{sky:'#bfe4f0',cloth:'#c8483c'}); range(4,n=>{ o(190+n*12,38,5,3,'#8a4a22'); o(190+n*12,37.4,4,2.2,n%2?'#e6b566':'#c98a43') })
      counter(k,'#d9964c',()=>{ range(5,n=>{ o(112+n*10,44,4.6,3.2,'#8a4a22'); o(112+n*10,43.4,3.8,2.4,n===2?'#6a4030':'#e7a24a') }); r(108,30,1.4,14,GOLD) })
      k.frame(104,14,56,18,'#9a6240',()=>{ r(104,14,56,18,'#2f4a42'); range(3,n=>{ o(112,19+n*4.6,2,1.4,'#e7a24a'); r(118,18.4+n*4.6,n%2?20:28,1.2,'#e8f4ea') }); o(152,23,3.4,3,'#f2d86a') })
      // The bread rack, whose lowest board is for the burnt ones.
      k.shelf(193,58,46,84,3,'#a56a45',(i,j,u,v)=>{ if(j===0&&i===1) return; const c=j===2?'#5a382c':['#e7a24a','#c98a43'][(i+j)%2]; o(u,v-4,6.4,4.6,shade(c,-.5)); o(u,v-4.4,5.4,3.6,c); r(u-3,v-6.4,5,1,shade(c,.4)) },3)
      // The kneading table: flour, a small hand print, a rolling pin; sacks beside the door.
      k.chest(49,142,70,24,'#fff2dc',11); o(68,147,11,3,'#ffffff'); r(64,144,3.4,3.4,'#e8d4b0'); range(4,n=>r(63+n*1.6,142.4,1,2,'#e8d4b0')); l(88,150,108,145,DARK,5); l(88,150,108,145,'#d8a868',3); r(50,155,68,2,'#c8483c')
      for(const [u,v] of [[226,186],[210,188]]) { o(u,v+2,11,3,'#1a122838'); r(u-9,v-17,18,20,DARK); r(u-8,v-16,16,18,'#f4e6c8'); r(u-8,v-16,3,18,'#fffaf0'); r(u-6,v-20,12,5,DARK); r(u-5,v-19,10,3,'#e8d4a8'); r(u-3,v-10,6,5,'#c8483c') }
    },
    live({art,g,k,now}) {
      const {o}=k
      range(7,n=>{ const q=mod(now*1.5+n/7,1), x=60+Math.sin(n*2.4)*12; o(x+Math.sin(now*5+n)*1.4,109-q*20,4*(1-q)+1,5*(1-q)+1,['#ff7a2a','#ffae3a','#ffe07a'][n%3]) })
      art.glow(60,102,34+Math.sin(now*8)*3,'#ff8f3066'); steam(art,g,118,40,now,{n:3,rise:16,size:.7}); steam(art,g,146,40,now+2,{n:3,rise:16,size:.7})
    }
  },
  'room.lighthouse':{
    lights:[[204,100,66,'#fff3b8'],[60,30,34,'#a8dcef'],[132,34,38]],
    paint(k,map) {
      const {r,o,l,g,poly}=k
      shell(k,map,{wall:'#e9dfcc',paper:'brick',low:'#cf5a48',trim:'#fff6e0',beam:'#8f857a',floor:['stone','#b8ab9c'],mat:'#c8483c'})
      // A round room: the stones of the floor lie in rings, the walls close in at the corners.
      g.save(); g.beginPath(); g.rect(14,72,236,117); g.clip(); range(6,n=>{ g.strokeStyle='#5a4a4a66'; g.lineWidth=1.6; g.beginPath(); g.ellipse(132,132,22+n*22,12+n*13,0,0,7); g.stroke() }); range(6,j=>range(8+j*6,n=>{ const a=n/(8+j*6)*2*PI+j*.3, q=(22+j*22)/22; l(132+Math.cos(a)*22*q,132+Math.sin(a)*(12+j*13),132+Math.cos(a)*(44+j*22),132+Math.sin(a)*(25+j*13),'#5a4a4a44',1) })); g.restore()
      for(const s of [-1,1]) { const x=s<0?14:250; g.fillStyle='#122631'; g.beginPath(); g.moveTo(x-s*-7,2); g.lineTo(x+s*-34,2); g.quadraticCurveTo(x+s*-4,14,x,60); g.lineTo(x+s*8,60); g.fill(); g.strokeStyle=DARK; g.lineWidth=3; g.beginPath(); g.moveTo(x+s*-34,3); g.quadraticCurveTo(x+s*-4,14,x+s*1,60); g.stroke() }
      for(const s of [-1,1]) { const x=s<0?0:264, at=n=>x-s*n; g.fillStyle='#122631'; g.beginPath(); g.moveTo(at(0),58); g.lineTo(at(9),58); g.lineTo(at(9),158); g.quadraticCurveTo(at(12),196,at(38),201); g.lineTo(at(0),201); g.fill(); for(const [w,c] of [[9,DARK],[6,'#8f857a'],[2,'#c9bfae']]) { g.strokeStyle=c; g.lineWidth=w; g.beginPath(); g.moveTo(at(11),56); g.lineTo(at(11),158); g.quadraticCurveTo(at(14),190,at(40),195); g.stroke() } }
      porthole(k,134,26,11); porthole(k,194,30,11)
      k.rug(132,146,40,19,'#2f5f86','#f2c33c',{round:true}); range(8,n=>{ const a=n*PI/4, q=n%2?9:17; poly([[132+Math.cos(a)*q,146+Math.sin(a)*q*.5],[132+Math.cos(a+.4)*4,146+Math.sin(a+.4)*2.4],[132,146],[132+Math.cos(a-.4)*4,146+Math.sin(a-.4)*2.4]],n%2?'#8fc7d8':'#fff2cf') })
      counter(k,'#8f7a5a',()=>{ k.lamp(114,42); r(126,38,24,9,DARK); poly([[127,45],[127,39],[138,41],[149,39],[149,45],[138,47]],'#fff6dc'); range(3,n=>{ r(129,41+n*1.4,7,.6,'#8a7a70'); r(140,41+n*1.4,7,.6,'#8a7a70') }) })
      // The stair winds up along the wall, its steps getting smaller.
      k.shadow(24,119,70); range(9,n=>{ const x=24+n*6, y=108-n*9.4, w=72-n*6.2; r(x-1,y-1,w+2,12,DARK); r(x,y,w,4,shade('#b5aa9a',.2-n*.03)); r(x,y+4,w,6,shade('#8f857a',-n*.03)); r(x,y,w,1,'#f2e8d4') }); l(27,84,78,8,DARK,4); l(27,84,78,8,'#c99a62',2); range(5,n=>l(30+n*10,80-n*15,30+n*10,100-n*16,DARK,1.6)); r(76,4,20,20,DARK); r(78,4,16,19,'#1c2a3c')
      // The old lens: rings of glass in a brass cage, taken down when the new one came.
      k.shadow(170,143,68); k.chest(172,122,64,21,'#8a6a4a',7); range(4,n=>o(180+n*16,136,1.4,1.4,GOLD)); o(204,92,34,35,DARK); o(204,92,32,33,'#c98f2e'); o(204,92,30,31,'#e8c25a'); range(5,n=>{ o(204,92,28-n*5,29-n*5.2,n%2?'#dff6ee':'#9fd8d0'); o(202,90,25-n*5,26-n*5.2,n%2?'#f4fffa':'#bfeae2') }); o(204,92,4,4,'#fff6c0'); for(const a of [-.8,.8,2.34,3.94]) l(204+Math.cos(a)*8,92+Math.sin(a)*8,204+Math.cos(a)*31,92+Math.sin(a)*32,'#a8742a',2)
      // The chart table, the red line leading to the wreck.
      k.chest(25,146,46,42,'#8a5a3a',28); r(28,148,40,23,'#f4e4b8'); poly([[30,150],[42,149],[47,156],[40,163],[31,162]],'#8cbf7a'); poly([[56,162],[66,158],[66,170],[54,170]],'#8cbf7a'); r(48,150,18,7,'#a9d8e4'); l(41,157,48,163,'#c8483c',1.4); l(48,163,58,160,'#c8483c',1.4); l(56,158,60,162,'#c8483c',1.6); l(60,158,56,162,'#c8483c',1.6); r(26,170,6,4,DARK); o(66,150,2.4,2.4,GOLD)
      for(const x of [236]) { r(x-6,160,12,24,DARK); r(x-5,161,10,22,'#f2c33c'); r(x-5,161,3,22,'#fff0a0'); r(x-7,158,14,4,DARK); r(x-2,150,4,9,DARK) }
    },
    live({art,g,k,now,s}) {
      const {o,l}=k, a=now*.7
      range(3,n=>{ const q=a+n*2.1; g.globalAlpha=.55; o(204+Math.cos(q)*17,92+Math.sin(q)*18,4,2.4,'#ffffff'); g.globalAlpha=1 })
      art.glow(204,92,26+Math.sin(now*1.4)*3,'#fff3b866')
      // The rainbow that the glass throws wanders over the floor.
      const x=140+Math.sin(now*.23)*34; g.globalAlpha=.2; ['#e0584a','#f2a33c','#f2e05a','#6fbf6a','#4f9fd0','#8a6ac0'].forEach((c,n)=>l(x+n*3,112,x-16+n*3.4,136,c,3)); g.globalAlpha=1
      const m=s.scene.minutes??720; if(m<330||m>1140) for(const [u,v] of [[134,26],[194,30]]) { const b=Math.max(0,Math.cos(now*.45+u*.01)); o(u,v,11,11,'#14204acc'); if(b>.7) { g.globalAlpha=(b-.7)*2; o(u,v,11,4,'#fff3b8'); g.globalAlpha=1 } }
    }
  }
}
