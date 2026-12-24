// Buildings of Maple Bridge, one baked picture each; moving parts (Ferris wheel, carousel, clock,
// screens) are drawn every frame. The origin is the ground in the middle of the door (u =
// col*24+12, v = row*24+21), like prop in world/props.js. Homes and shops reuse the painted houses with
// new colours and signs; the clock tower, glass tower, greenhouse, stages and rides are drawn here.
import { tr } from './i18n.js'
import { recolour } from './town_houses.js'
import { bakedHouse } from './sprite_bakery.js'
const PI=Math.PI, DARK='#2c2233', GOLD='#ffd36b', CREAM='#fff2cf'
const mod=(a,b)=>((a%b)+b)%b
const noise=(x,y)=>{ const v=Math.sin(x*127.1+y*311.7)*43758.5; return v-Math.floor(v) }
// [painted house, width, height, recolour [hue from, hue to, rotation, saturation factor],
// decoration]
const PAINTED={
  town_inn:['hall',136,126,[140,220,-175,1.15],innSign],
  town_bread:['bakery',118,106,null,breadSign],
  town_tea:['herbalist',114,102,null,teaSign],
  town_candy:['photo_studio',114,106,[230,330,62,1.15],candySign],
  town_post:['tackle_shop',114,102,[150,215,170,1.1],postSign],
  town_flower:['herbalist',114,102,[20,50,-34,1.05],flowerSign],
  town_star:['lab',118,112,[330,390,-112,.95],starSign],
  town_lantern:['dojo',116,106,null,lanternSign],
  town_toy:['photo_studio',114,106,[230,330,-68,1.1],toySign],
  town_depot:['tackle_shop',114,102,[150,215,-138,1.1],depotSign],
}
const BUILT={town_flats:[150,150,flats],town_clock:[110,180,clockTower],town_green:[150,130,greenhouse],town_stage:[160,130,stage],
  town_wheel:[190,60,wheelBase],town_drums:[150,90,drumStage],town_carousel:[150,60,carouselBase],sprout:[210,250,sproutTower]}
export const TOWN_KINDS=new Set([...Object.keys(PAINTED),...Object.keys(BUILT)])
export const TALL={town_clock:[40,150],sprout:[88,205],town_wheel:[82,170],town_flats:[64,132]}

function board(art,g,x,y,text,back='#7a3328',ink=CREAM,size=9) {
  g.font='bold '+size+'px system-ui'; g.textAlign='center'
  const w=g.measureText(text).width+12
  art.rect(x-w/2-1,y-1,w+2,size+7,DARK); art.rect(x-w/2,y,w,size+5,back); art.rect(x-w/2,y,w,1,'#ffffff55')
  g.fillStyle=ink; g.fillText(text,x,y+size+1)
}
function awning(art,x,y,w,a,b) {
  const many=Math.round(w/9)
  for(let k=0;k<many;k++) { art.rect(x-w/2+k*9,y,9,8,k%2?b:a); art.oval(x-w/2+k*9+4.5,y+8,4.5,3.5,k%2?b:a) }
  art.rect(x-w/2,y-2,w,2,DARK)
}
const pot=(art,x,y,colors)=>{ art.rect(x-5,y-7,10,8,DARK); art.rect(x-4,y-6,8,7,'#c07a55'); for(let k=0;k<5;k++) { art.oval(x-5+k*2.6,y-9-(k%2)*3,2.8,2.6,'#4f8f56'); art.oval(x-5+k*2.6,y-11-(k%2)*3,1.8,1.8,colors[k%colors.length]) } }
function innSign(art,g) { board(art,g,0,-46,tr('红叶旅馆')); awning(art,0,-31,40,'#c8553a',CREAM); pot(art,-30,3,['#ff8f9c','#fff']); pot(art,30,3,['#ffd66b','#fff']) }
function breadSign(art,g) { board(art,g,0,-47,tr('枫糖面包店'),'#8a4a22'); awning(art,0,-32,60,'#e59a3c',CREAM)
  art.oval(38,-72,13,9,DARK); art.oval(38,-73,12,8,'#e7a24a'); for(const k of [-6,0,6]) art.line(38+k-2,-78,38+k+2,-69,'#9a5a24',1.6) }
function teaSign(art,g) { board(art,g,0,-45,tr('老茶屋'),'#3f6b4a'); for(let k=0;k<5;k++) art.rect(-20+k*8,-30,7,12,k%2?'#4f8f6a':'#3f7a58'); g.fillStyle=CREAM; g.font='bold 8px system-ui'; g.fillText(tr('茶'),0,-20)
  art.oval(-36,-4,9,7,DARK); art.oval(-36,-5,8,6,'#6b8f7a'); art.line(-28,-7,-23,-11,'#6b8f7a',3); art.rect(-38,-13,4,3,DARK) }
function candySign(art,g) { board(art,g,0,-46,tr('糖果屋'),'#d94f7c'); awning(art,0,-31,54,'#ff9fbd','#fffaf4')
  for(const s of [-1,1]) { for(let k=0;k<9;k++) art.rect(s*33-2.5,-k*4-3,5,4,k%2?'#fff':'#e2467a'); art.oval(s*33,-41,8,8,DARK); art.oval(s*33,-41,7,7,s>0?'#8fd9e8':'#ffd36b'); g.strokeStyle='#fff'; g.lineWidth=1.6; g.beginPath(); for(let a=0;a<9;a+=.3) g.lineTo(s*33+Math.cos(a)*a*.7,-41+Math.sin(a)*a*.7); g.stroke() } }
function postSign(art,g) { board(art,g,0,-45,tr('邮局'),'#8a2a2a'); art.rect(26,-22,16,24,DARK); art.rect(27,-21,14,22,'#d9493c'); art.oval(34,-21,7,4,'#ef6a55'); art.rect(29,-14,10,2,DARK); art.rect(30,-9,8,5,CREAM)
  art.rect(-44,-66,20,14,DARK); art.rect(-43,-65,18,12,CREAM); art.line(-43,-65,-34,-58,'#c23a34',1.4); art.line(-25,-65,-34,-58,'#c23a34',1.4) }
function flowerSign(art,g) { board(art,g,0,-45,tr('花店'),'#b5517a'); awning(art,0,-31,50,'#f29ab8',CREAM); for(let k=0;k<26;k++) { const x=-46+noise(k,1)*92, y=-88+noise(k,2)*34+Math.abs(x)*.32; art.oval(x,y+1,3.6,3,'#4f8f56'); art.oval(x,y-1,2.3,2.3,['#ff8f9c','#ffd66b','#fff4e4','#c79be8'][k%4]) } for(const x of [-38,-27,27,38]) pot(art,x,3,['#ff8f9c','#fff','#ffd66b','#c79be8']) }
function starSign(art,g) { board(art,g,0,-44,tr('观星台'),'#2f3a72','#fff6c0'); art.line(24,-100,46,-116,DARK,8); art.line(24,-100,46,-116,'#c9d4ea',5); art.oval(47,-117,4,5,'#8fd0f0') }
function lanternSign(art,g) { board(art,g,0,-46,tr('灯笼铺'),'#7a2a22'); for(let k=-2;k<=2;k++) { const x=k*20, y=-36+Math.abs(k)*3; if(!k) continue; art.line(x,y-6,x,y,DARK,1); art.oval(x,y+6,6.4,7.4,DARK); art.oval(x,y+6,5.4,6.4,['#ff9b4a','#ffc85a','#ff7f6b','#ffd98a'][k+2]||'#ff9b4a'); art.rect(x-3,y-1,6,2,GOLD); art.rect(x-2,y+13,1,4,'#e2563f') } }
function toySign(art,g) { board(art,g,0,-46,tr('玩具店'),'#2f6f9a'); awning(art,0,-31,54,'#4fa3cf','#ffd36b')
  for(const [x,y,c] of [[-40,2,'#e2563f'],[-30,2,'#f2c14e'],[-35,-7,'#3f9a94']]) { art.rect(x-5,y-10,10,10,DARK); art.rect(x-4,y-9,8,8,c); art.rect(x-4,y-9,8,2,'#ffffff66') }
  art.oval(34,-10,9,6,'#8a5a3a'); art.oval(41,-17,5,5,'#8a5a3a'); art.oval(34,-11,8,5,'#d9a06a'); art.oval(41,-18,4,4,'#d9a06a'); g.strokeStyle='#e2563f'; g.lineWidth=2.4; g.beginPath(); g.arc(35,-18,20,.6,2.4); g.stroke() }
function depotSign(art,g) { board(art,g,0,-45,tr('送货站'),'#31507a'); for(const [x,y,w] of [[34,3,15],[46,3,12],[37,-10,12],[-36,3,14]]) { art.rect(x-w/2-1,y-w*.8-1,w+2,w*.8+2,DARK); art.rect(x-w/2,y-w*.8,w,w*.8,'#d19a5e'); art.rect(x-1.5,y-w*.8,3,w*.8,'#4fa3cf') } }

function flats(art,g) {
  const {rect,oval}=art
  oval(0,1,60,9,'#163b3a4d'); rect(-57,-116,114,117,DARK); rect(-55,-114,110,113,'#e9d3b4'); rect(-55,-114,110,5,'#fff2dc'); rect(-60,-122,120,9,DARK); rect(-59,-121,118,7,'#5d8f9f')
  rect(-34,-134,20,14,DARK); rect(-33,-133,18,12,'#7fb0ba'); rect(20,-138,3,18,DARK); for(const k of [-138,-134,-130]) rect(15,k,13,1.5,DARK)
  for(let f=0;f<4;f++) for(let k=0;k<4;k++) {
    const x=-45+k*24, y=-106+f*25
    if(f===3 && (k===1||k===2)) continue
    rect(x,y,18,16,DARK); rect(x+1,y+1,16,14,noise(f,k)>.45?'#ffe3a0':'#9fd3dc'); rect(x+8,y+1,1.5,14,'#fff6e0'); rect(x+1,y+1,16,3,'#ffffff66')
    rect(x-2,y+16,22,3,['#c8553a','#3f9a94','#d8912c','#7a5a9a'][(f+k)%4]); if((f*3+k)%3===0) for(let q=0;q<4;q++) oval(x+2+q*5,y+15,2.6,2.4,q%2?'#4f8f56':'#ff8f9c')
  }
  // A clothes line with a row of small clothes.
  art.line(-44,-58,44,-58,'#8a7a70',1); for(let k=0;k<7;k++) rect(-38+k*12,-58,7,9,['#e2563f','#fff','#4fa3cf','#ffd36b','#c79be8','#fff','#5b9a55'][k])
  rect(-14,-31,28,32,DARK); rect(-12,-29,24,30,'#8a5a3a'); rect(-10,-27,9,18,'#bfe8ef'); rect(1,-27,9,18,'#bfe8ef'); awning(art,0,-37,36,'#5d8f9f',CREAM); pot(art,-28,3,['#ffd66b','#fff']); pot(art,28,3,['#ff8f9c','#fff'])
}
function clockTower(art,g) {
  const {rect,oval,line}=art
  oval(0,1,36,8,'#163b3a4d')
  rect(-33,-18,66,19,DARK); rect(-31,-16,62,16,'#b99b78'); for(let k=0;k<6;k++) rect(-30+k*10,-16,1,16,'#93775a')
  rect(-25,-112,50,96,DARK); rect(-23,-110,46,94,'#b0523c'); for(let j=0;j<15;j++) for(let k=0;k<5;k++) rect(-23+k*10+(j%2)*5,-108+j*6,Math.min(9,46-(k*10+(j%2)*5)),5,noise(j,k)>.5?'#bd5d44':'#a84a36')
  for(const x of [-25,19]) { rect(x,-112,6,96,DARK); rect(x+1,-111,4,94,'#ecd3a8') }
  for(const y of [-44,-28]) { rect(-6,y-10,12,14,DARK); rect(-5,y-9,10,12,'#ffe3a0'); rect(-.5,y-9,1,12,DARK) }
  rect(-29,-116,58,6,DARK); rect(-28,-115,56,4,'#ecd3a8'); rect(-27,-150,54,36,DARK); rect(-25,-148,50,33,'#ecd3a8')
  g.fillStyle=DARK; g.beginPath(); g.moveTo(-34,-148); g.lineTo(0,-178); g.lineTo(34,-148); g.fill(); g.fillStyle='#3f7a86'; g.beginPath(); g.moveTo(-30,-149); g.lineTo(0,-175); g.lineTo(30,-149); g.fill()
  g.fillStyle='#5fa3ad'; g.beginPath(); g.moveTo(-30,-149); g.lineTo(0,-175); g.lineTo(-6,-149); g.fill()
  rect(-10,-15,20,16,DARK); rect(-8,-13,16,14,'#6b4131'); oval(5,-5,1,1,GOLD)
  board(art,g,0,-76,tr('枫桥'),'#7a2a22'); oval(0,-131,15,15,DARK); oval(0,-131,13.4,13.4,'#fffaf0'); for(let k=0;k<12;k++) { const a=k*PI/6; rect(Math.cos(a)*11-.7,-131+Math.sin(a)*11-.7,1.6,1.6,'#b0523c') }
  line(0,-178,0,-188,DARK,2); rect(0,-188,10,6,'#e2563f')
}
function greenhouse(art,g) {
  const {rect,oval,line}=art
  oval(0,1,60,9,'#163b3a4d'); rect(-58,-60,116,61,DARK); rect(-56,-58,112,58,'#a9ddd2')
  for(let k=0;k<16;k++) { const x=-50+k*6.6, h=12+noise(k,2)*26; line(x,-4,x+noise(k,3)*4,-4-h,'#4f8f56',2); oval(x,-6-h,5,4.4,'#5fa866'); oval(x+3,-2-h*.6,4,3,'#7cc47a'); if(k%3===0) oval(x,-8-h,2.6,2.6,['#ffd66b','#ff8f9c','#fff'][k%9/3|0]) }
  g.fillStyle='#d8f6ee55'; g.fillRect(-56,-58,112,58); for(let k=0;k<=7;k++) rect(-57+k*16,-60,2,61,'#f4fbf8'); rect(-57,-34,114,2,'#f4fbf8')
  g.fillStyle=DARK; g.beginPath(); g.moveTo(-62,-59); g.quadraticCurveTo(0,-122,62,-59); g.fill(); g.fillStyle='#bfeee2'; g.beginPath(); g.moveTo(-58,-61); g.quadraticCurveTo(0,-117,58,-61); g.fill()
  for(let k=-3;k<=3;k++) { g.strokeStyle='#f4fbf8'; g.lineWidth=2; g.beginPath(); g.moveTo(k*16,-61); g.quadraticCurveTo(k*11,-82,k*2,-89); g.stroke() }
  g.fillStyle='#ffffff66'; g.beginPath(); g.moveTo(-40,-64); g.lineTo(-20,-82); g.lineTo(-10,-84); g.lineTo(-28,-64); g.fill()
  rect(-13,-32,26,33,DARK); rect(-11,-30,22,31,'#f4fbf8'); rect(-9,-28,8,27,'#a9ddd2'); rect(1,-28,8,27,'#a9ddd2'); board(art,g,0,-52,tr('玻璃温室'),'#3f8a6a')
}
function stage(art,g) {
  const {rect,oval}=art
  oval(0,2,64,9,'#163b3a4d'); rect(-62,-94,124,80,DARK); rect(-60,-92,120,78,'#8a2f4a'); for(let k=0;k<12;k++) rect(-60+k*10,-92,5,78,'#a43c5a')
  for(const s of [-1,1]) { g.fillStyle='#c94a68'; g.beginPath(); g.moveTo(s*60,-92); g.quadraticCurveTo(s*30,-70,s*48,-14); g.lineTo(s*60,-14); g.fill(); rect(s*49-3,-52,6,3,GOLD) }
  for(let k=0;k<7;k++) { oval(-51+k*17,-88,9.5,9,DARK); oval(-51+k*17,-89,8.5,8,k%2?'#f2c14e':'#e2563f') }
  rect(-66,-18,132,20,DARK); rect(-64,-16,128,8,'#e0b27a'); rect(-64,-8,128,9,'#a56a45'); for(let k=0;k<11;k++) { oval(-58+k*11.6,-4,2.4,2.4,DARK); oval(-58+k*11.6,-4,1.7,1.7,'#fff3b0') }
  rect(-52,-114,104,20,DARK); rect(-50,-112,100,16,'#ffd36b'); g.fillStyle='#9b2f28'; g.font='bold 11px system-ui'; g.textAlign='center'; g.fillText(tr('最可爱伙伴大赛'),0,-100)
  for(const s of [-1,1]) { g.fillStyle='#ff7f94'; g.beginPath(); g.arc(s*58,-106,6,0,7); g.fill() }
}
function wheelBase(art) {
  const {rect,oval}=art
  oval(0,2,70,9,'#163b3a4d'); rect(-62,-8,124,10,DARK); rect(-60,-6,120,7,'#d9b98a'); rect(-60,-6,120,2,'#f4deb4')
}
export function wheelAt(now) { return now*.11 }
function wheel(art,g,now,night) {
  // The big wheel: twelve cars that always hang upright.
  const R=66, cy=-92, a0=wheelAt(now)
  for(const s of [-1,1]) { art.line(s*40,-4,0,cy,DARK,8); art.line(s*40,-4,0,cy,'#f2f4ee',5) }
  g.strokeStyle=DARK; g.lineWidth=6; g.beginPath(); g.arc(0,cy,R,0,7); g.stroke(); g.strokeStyle='#f2c14e'; g.lineWidth=3.4; g.stroke(); g.strokeStyle='#e2563f'; g.lineWidth=2.4; g.beginPath(); g.arc(0,cy,R-13,0,7); g.stroke()
  for(let k=0;k<12;k++) { const a=a0+k*PI/6, x=Math.cos(a)*R, y=cy+Math.sin(a)*R; art.line(0,cy,x,y,'#f2f4ee',1.6); if(night) { art.glow(x*.8,cy+(y-cy)*.8,9,['#ffd36bcc','#ff8f9ccc','#8fe6d0cc'][k%3]) } art.oval(x*.8,cy+(y-cy)*.8,1.8,1.8,['#ffd36b','#ff8f9c','#8fe6d0'][k%3]) }
  for(let k=0;k<12;k++) { const a=a0+k*PI/6, x=Math.cos(a)*R, y=cy+Math.sin(a)*R, color=['#e2563f','#3f9a94','#d8912c','#7a5a9a','#4fa3cf','#d977a0'][k%6]
    art.rect(x-8,y+2,16,14,DARK); art.rect(x-7,y+3,14,12,color); art.rect(x-6,y+4,12,5,night?'#ffe9a0':'#d8f2f4'); art.oval(x,y+2,9,4,DARK); art.oval(x,y+1.6,8,3,CREAM) }
  art.oval(0,cy,9,9,DARK); art.oval(0,cy,7.4,7.4,'#e2563f'); art.oval(0,cy,3.6,3.6,GOLD)
}
function drumStage(art,g) {
  const {rect,oval,line}=art
  oval(0,2,64,9,'#163b3a4d'); rect(-62,-16,124,18,DARK); rect(-60,-14,120,7,'#e0b27a'); rect(-60,-7,120,8,'#a56a45')
  for(const s of [-1,1]) { rect(s*56-2,-76,5,62,DARK); rect(s*56-1,-75,3,60,'#c23a34') } rect(-62,-82,124,11,DARK); rect(-60,-80,120,7,'#c23a34')
  for(let k=0;k<5;k++) { oval(-44+k*22,-64,6.4,7.4,DARK); oval(-44+k*22,-64,5.4,6.4,k%2?'#ffc85a':'#ff9b4a') }
  for(const s of [-1,1]) { oval(s*27,-30,22,21,DARK); oval(s*27,-30,20,19,'#b8322f'); oval(s*27,-32,16,14.6,DARK); oval(s*27,-32,15,13.6,'#fbeed0'); line(s*27-10,-14,s*27-14,-8,'#6b4131',4); line(s*27+10,-14,s*27+14,-8,'#6b4131',4)
    g.fillStyle='#c8553a'; g.beginPath(); for(let n=0;n<5;n++) { const a=-PI/2+n*PI*.4; g.lineTo(s*27+Math.cos(a)*7,-32+Math.sin(a)*6); g.lineTo(s*27+Math.cos(a+.63)*3,-32+Math.sin(a+.63)*2.6) } g.fill() }
}
function carouselBase(art) { const {oval}=art; oval(0,2,62,15,'#163b3a4d'); oval(0,-3,60,15,DARK); oval(0,-5,58,13,'#f2d9a8'); oval(0,-5,44,9,'#e2563f') }
export function carouselAt(now) { return now*.55 }
function carousel(art,g,now,ids,night) {
  const a0=carouselAt(now), riders=['growlithe','eevee','pichu','marill','vulpix','togepi']
  const each=front=>riders.map((k,n)=>({k,n,a:a0+n*PI/3})).filter(q=>Math.sin(q.a)>0===front).sort((p,q)=>Math.sin(p.a)-Math.sin(q.a)).forEach(({k,n,a})=>{
    const x=Math.cos(a)*42, y=-9+Math.sin(a)*8, up=Math.sin(now*2.4+n*1.4)*5-10
    art.rect(x-1,y-52,2,52,'#f6d77f'); if(ids[k]) art.sprite(ids[k],x,y+up+4,Math.sin(a)>0?2:6,'Idle',.62,now,false,true)
  })
  each(false); art.rect(-9,-58,18,50,DARK); art.rect(-7,-57,14,48,'#fff2cf'); for(let k=0;k<4;k++) art.rect(-7+mod(k*5+now*8,14),-57,2,48,'#f0a0b4'); each(true)
  const top=(y,w,h,c)=>{ g.fillStyle=c; g.beginPath(); g.moveTo(-w,y); g.lineTo(0,y-h); g.lineTo(w,y); g.fill() }
  art.oval(0,-57,62,11,DARK); top(-57,62,42,DARK); top(-58,58,37,'#fff2cf')
  for(let k=0;k<6;k++) { const p=-58+k*19.3; g.fillStyle='#e2563f'; g.beginPath(); g.moveTo(p,-58); g.lineTo(0,-95); g.lineTo(p+9.6,-58); g.fill() }
  art.oval(0,-57,58,8,'#d9493c'); for(let k=0;k<13;k++) { const x=-54+k*9; if(night) art.glow(x,-54,8,'#ffe9a099'); art.oval(x,-54+Math.sqrt(Math.max(0,1-(x/58)**2))*5,2,2,mod(now*3+k,2)<1?'#fff6c0':GOLD) }
  art.oval(0,-99,4,4,GOLD)
}
function sproutTower(art,g) {
  const {rect,oval,line}=art
  // Sprout Bio: a bright glass tower with rounded corners, a roof garden and two round trees at the
  // door.
  oval(0,2,88,11,'#163b3a4d')
  const slab=(x,y,w,h,r,c)=>{ g.fillStyle=c; g.beginPath(); g.roundRect(x,y,w,h,r); g.fill() }
  slab(-56,-196,112,190,[26,26,0,0],'#4f7f86'); slab(-54,-194,108,186,[24,24,0,0],'#f3faf8')
  for(let f=0;f<8;f++) for(let k=0;k<6;k++) { const x=-48+k*16.4, y=-178+f*18; slab(x,y,14,13,3,['#a8e0de','#8fd2d6','#bdebe6'][Math.floor(noise(f,k)*3)]); rect(x+1.5,y+1.5,4,9,'#ffffff88') }
  g.fillStyle='#ffffff40'; g.beginPath(); g.moveTo(-54,-60); g.lineTo(10,-194); g.lineTo(34,-194); g.lineTo(-54,-14); g.fill()
  slab(-84,-60,168,62,[12,12,0,0],'#4f7f86'); slab(-82,-58,164,59,[10,10,0,0],'#fbfefd'); rect(-82,-50,164,3,'#57b79c')
  for(const s of [-1,1]) for(let k=0;k<3;k++) { const x=s*(30+k*17)-7; slab(x,-42,14,36,3,'#a8e0de'); rect(x+2,-40,3,31,'#ffffff99') }
  slab(-20,-44,40,45,4,'#4f7f86'); slab(-18,-42,36,43,3,'#cdf3ee'); rect(-.5,-42,1.5,43,'#4f7f86'); rect(-14,-39,4,34,'#ffffffaa'); rect(5,-39,4,34,'#ffffffaa')
  // Roof garden.
  for(let k=0;k<11;k++) { oval(-42+k*8.4,-197-(k%2)*3,6,5,'#5fae7c'); oval(-44+k*8.4,-199-(k%2)*3,3,2.4,'#8fd49a') }
  // Logo: two sprouting leaves.
  const leaf=(s)=>{ g.fillStyle=s>0?'#57b79c':'#7fd0a4'; g.beginPath(); g.moveTo(0,-128); g.quadraticCurveTo(s*4,-150,s*21,-148); g.quadraticCurveTo(s*20,-131,0,-128); g.fill() }
  oval(0,-136,28,25,'#4f7f86'); oval(0,-136,26.4,23.4,'#ffffff'); leaf(-1); leaf(1); line(0,-129,0,-120,'#57b79c',3)
  slab(-46,-72,92,17,5,'#4f7f86'); slab(-45,-71,90,15,4,'#57b79c'); g.fillStyle='#fff'; g.font='bold 11px system-ui'; g.textAlign='center'; g.fillText(tr('晨 芽 生 物'),0,-59.5)
  for(const s of [-1,1]) { rect(s*70-7,-9,14,11,'#4f7f86'); rect(s*70-6,-8,12,9,'#f3faf8'); rect(s*70-1,-16,2,8,'#7a5a3a'); oval(s*70,-23,11,11,'#3f8a66'); oval(s*70-2,-26,7.6,7,'#6fc08a') }
}

const cache=new Map()
// Houses in their new colours, asked for from the worker at the first look at the town. false: it
// could not, so paint here.
const recoloured=new Map()
function recolor(art,kind,[name,w,h,rule]) {
  if(!recoloured.has(kind)) {
    recoloured.set(kind,null)
    bakedHouse(name,w,h,rule).then(im=>recoloured.set(kind,im||false))
  }
  const im=recoloured.get(kind)
  if(im!==false) return im
  return art.bake(w*2,h*2,g=>recolour(g,art.imgs['world-houses'],name,w,h,rule),{willReadFrequently:!!rule})
}
function baked(art,kind) {
  if(cache.has(kind)) return cache.get(kind)
  const p=PAINTED[kind]
  if(p && !art.imgs['world-houses']) return null   // the house sheet has not loaded: nothing to draw, and do not use up this frame's bake
  const paint=p&&recolor(art,kind,p)
  if(p && !paint) return null                      // still being recoloured
  if(art.mayBake && !art.mayBake()) return null    // one was already baked this frame; wait for the next
  const [w,h]=p?[150,150]:[BUILT[kind][0]+20,BUILT[kind][1]+24]
  const img=art.bake(w*2,h*2,g=>{
    g.scale(2,2); g.translate(w/2,h-14)
    if(p) {
      art.oval(4,0,p[1]*.48,10,'#163b3a4d')
      g.imageSmoothingEnabled=true; g.imageSmoothingQuality='high'; g.drawImage(paint,-p[1]/2,4-p[2],p[1],p[2]); g.imageSmoothingEnabled=false
      p[4](art,g)
    } else BUILT[kind][2](art,g)
  })
  const out={img,w,h}
  cache.set(kind,out)
  recoloured.delete(kind)
  return out
}
// Draw one building; u, v is the ground at the door. ids provide the creatures on the carousel.
export function drawBuilding(art,g,kind,u,v,now,night,ids) {
  if(!cache.has(kind)) for(const [k,p] of Object.entries(PAINTED)) if(!cache.has(k)) recolor(art,k,p)
  const b=baked(art,kind)
  if(!b) return
  g.drawImage(b.img,u-b.w/2,v-b.h+14,b.w,b.h)
  const moving={town_wheel:()=>wheel(art,g,now,night),town_carousel:()=>carousel(art,g,now,ids,night),town_clock:()=>hands(art,now),sprout:()=>glass(art,g,now,night),
    town_flats:()=>{ if(night) art.glow(-20,-70,40,'#ffd98033') },town_drums:()=>{},town_stage:()=>{ for(const s of [-1,1]) { g.globalAlpha=.12+.05*Math.sin(now*2+s); g.fillStyle='#fff6c0'; g.beginPath(); g.moveTo(s*50,-90); g.lineTo(-s*26,-16); g.lineTo(s*18,-16); g.fill() } g.globalAlpha=1 }}[kind]
  if(!moving) return
  g.save(); g.translate(u,v); moving(); g.restore()
}
// What hides somebody behind a building, once it is painted. The parts that turn are drawn by code:
// they are added to a second picture as they stand at the start.
const TURNING={town_wheel:(art,g)=>wheel(art,g,0,false),town_carousel:(art,g)=>carousel(art,g,0,{},false)}
const whole=new Map()
export function townPicture(art,kind) {
  const b=cache.get(kind)
  if(!b) return null
  if(!TURNING[kind]) return [b.img,-b.w/2,14-b.h,b.w,b.h]
  if(!whole.has(kind)) whole.set(kind,art.bake(400,380,g=>{ g.scale(2,2); g.translate(100,176); g.drawImage(b.img,-b.w/2,14-b.h,b.w,b.h); TURNING[kind](art,g) }))
  return [whole.get(kind),-100,-176,200,190]
}
let minutes=720
export const setMinutes=v=>{ minutes=v??720 }
function hands(art) { const a=minutes/60*PI/6-PI/2, b=minutes/60*PI*2-PI/2; art.line(0,-131,Math.cos(a)*7,-131+Math.sin(a)*7,DARK,2.4); art.line(0,-131,Math.cos(b)*11,-131+Math.sin(b)*11,DARK,1.4); art.oval(0,-131,1.6,1.6,'#e2563f') }
function glass(art,g,now,night) {
  // At night its floors light up and the roof lamp pulses slowly.
  if(night) for(let f=0;f<8;f++) for(let k=0;k<6;k++) if(noise(f+3,k)>.35 && !(f>1&&f<5&&k>1&&k<4)) { g.globalAlpha=.75; art.rect(-48+k*16.4,-178+f*18,14,13,'#fff3c0') } g.globalAlpha=1
  art.glow(0,-206,9+Math.sin(now*1.6)*3,'#a6ffe0aa'); const x=-54+mod(now*26,150); if(x<40) { g.globalAlpha=.28; g.fillStyle='#fff'; g.beginPath(); g.moveTo(x,-60); g.lineTo(Math.min(54,x+26),-190); g.lineTo(Math.min(54,x+34),-190); g.lineTo(Math.min(54,x+8),-60); g.fill(); g.globalAlpha=1 }
}
export function buildingGlow(kind,x,y) {
  if(kind==='sprout') return [{x,y:y-120,r:96,color:'#d8fff0'},{x,y:y-28,r:84,color:'#fff6d0'}]
  if(kind==='town_wheel') return [{x,y:y-92,r:92,color:'#ffe2a0'}]
  if(kind==='town_carousel') return [{x,y:y-40,r:84,color:'#ffe2a0'}]
  if(kind==='town_stage'||kind==='town_drums') return [{x,y:y-46,r:78,color:'#ffd890'}]
  if(kind==='town_clock') return [{x,y:y-131,r:34,color:'#fff6d0'},{x,y:y-36,r:34,color:'#ffd890'}]
  if(kind==='town_green') return [{x,y:y-36,r:70,color:'#d8ffe0'}]
  if(kind==='town_flats') return [{x,y:y-70,r:74,color:'#ffd890'}]
  return [{x:x-26,y:y-22,r:36,color:'#ffbd52'},{x:x+26,y:y-22,r:36,color:'#ffbd52'}]
}
