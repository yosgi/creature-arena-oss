// The Sprout Biotech tower: floor signs and stairs on every floor, and the pictures of the upper
// three (showroom, archive, roof garden). town_rooms.js draws the lower four and the lift.
// paint() goes into the baked room; tall pieces are baked on their own and sorted with the people;
// live() draws what moves. Two-person things follow the server (stories/sprout.py).
import { tr } from '../i18n.js'
import { keepFree } from '../world/labels.js'
import { kit, shade, noise, mod, clamp, since, steam, PI, DARK, CREAM, GOLD, LEAF } from './kit.js'
const T=24, LINE='#4f7f86', TEAL='#57b79c', DEEP='#24485a', SHARP=4
// Where the four signs over the night book are, in pixels: what is said about them goes above.
export const SIGNS=[180,98,276,140]
// The partner of trainer i who takes a part of its own (server/stories/sprout.py), as world/eggs.js leads one.
export const pawOf=(scene,i,form)=>{ const q=scene.trip?.sprout?.paws?.find(p=>p[0]===i); return q ? {at:[q[1],q[2]],face:q[3],walk:!!q[4],form} : null }
export const TOWER=['room.sprout_lobby','room.sprout_checkup','room.sprout_lab','room.sprout_canteen','room.sprout_showroom','room.sprout_archive','room.sprout_roof']
export const TOP=TOWER.length-1
// Called with the language already chosen, so not at load time.
const names=()=>[tr('1F 大厅'),tr('2F 体检中心'),tr('3F 研发室'),tr('4F 食堂'),tr('5F 展示厅'),tr('6F 档案室'),tr('7F 屋顶花园')]
// Lift from the doors to the wall lamp: buttons of the panel, top floor first.
export const PANEL=['7','6','5','4','3','2','1','B1']

// ---- Signs, painted once at four times the size ----
const signs=new Map()
function sign(art,key,w,h,draw) { if(!signs.has(key)) signs.set(key,{w,h,image:art.bake(w*SHARP,h*SHARP,g=>{ g.scale(SHARP,SHARP); draw(g) })}); return signs.get(key) }
function put(g,s,x,y) { g.imageSmoothingEnabled=true; g.drawImage(s.image,x,y,s.w,s.h); g.imageSmoothingEnabled=false }
const words=(g,text,x,y,size,color,align='center',max)=>{ g.font='800 '+size+"px system-ui,'PingFang SC',sans-serif"; g.textAlign=align; g.textBaseline='middle'; g.fillStyle=color; g.fillText(text,x,y,max) }
const plate=(g,x,y,w,h,c,edge=DARK)=>{ g.fillStyle=edge; g.beginPath(); g.roundRect(x,y,w,h,3); g.fill(); g.fillStyle=c; g.beginPath(); g.roundRect(x+1,y+1,w-2,h-2,2); g.fill() }
function floorSign(art,floor) {
  const [n,...rest]=names()[floor].split(' '), name=rest.join(' ')
  return sign(art,'floor'+floor+name,40,46,g=>{ plate(g,1,1,38,44,'#f7fffc',LINE); g.fillStyle=TEAL; g.fillRect(2,29,36,15); words(g,n,20,16.5,17,'#2f8a72','center',34); words(g,name,20,37,7.6,'#ffffff','center',34) })
}
function stairSign(art,floor) {
  const text=names()[floor+1]
  return sign(art,'up'+floor+text,64,15,g=>{ plate(g,1,1,62,13,'#2f8a72'); g.fillStyle='#ffe9a8'; g.beginPath(); for(const [x,y] of [[4,8],[9,3],[14,8],[11,8],[11,12],[7,12],[7,8]]) g.lineTo(x,y); g.fill(); words(g,text,38,8,7.4,'#ffffff','center',45) })
}
function directory(art) {
  const all=names()
  return sign(art,'guide'+all[1],56,82,g=>{ plate(g,1,1,54,80,'#f7fffc',LINE); g.fillStyle=TEAL; g.fillRect(2,2,52,11); words(g,tr('楼层指引'),28,8,7,'#ffffff','center',48)
    for(let n=0;n<7;n++) { const y=18.5+(6-n)*7.8, [a,...b]=all[n].split(' '); if(n===0) { g.fillStyle='#ffe9a8'; g.fillRect(3,y-3.8,50,7.6) } words(g,a,5,y,6.4,'#2f8a72','left'); words(g,b.join(' '),18,y,6.2,DEEP,'left',35) }
    words(g,'B1',5,73.4,6.4,'#a9b8ba','left'); words(g,tr('员工专用'),18,73.4,6.2,'#a9b8ba','left',35) })
}

// ---- Shared by all floors ----
// The staircase in the back wall, column 7.
export function stairs(art) {
  const {rect:r,oval:o}=art, x=180
  r(x-29,16,58,57,LINE); r(x-28,17,56,55,'#dfe9ea'); r(x-24,21,48,51,DARK); r(x-23,22,46,50,'#35606a'); r(x-23,22,46,14,'#244652')
  for(let k=0;k<7;k++) { const w=46-k*3, y=66-k*6.4; r(x-w/2,y,w,6.4,shade('#9fb8bc',-.06*k)); r(x-w/2,y,w,1.6,shade('#e6f2f2',-.05*k)); r(x-w/2,y+5.4,w,1,'#5d7f88') }
  for(const s of [-1,1]) for(let k=0;k<5;k++) { const u=x+s*(20-k*1.7), v=66-k*9; r(u-.8,v-15,1.6,14,'#f3faf8'); if(k<4) art.line(u,v-14,x+s*(20-(k+1)*1.7),v-23,TEAL,2.4) }
  o(x,72,25,3,'#00000026')
}
export function drawSigns(art,g,objects,floor) {
  put(g,floorSign(art,floor),16,17)
  if(floor<TOP) { put(g,stairSign(art,floor),148,8); const t=performance.now()/1000, q=mod(t*.7,1); g.globalAlpha=Math.sin(q*PI)*.9; g.strokeStyle='#ffe9a8'; g.lineWidth=2.4; g.beginPath(); g.moveTo(174,66-q*16); g.lineTo(180,60-q*16); g.lineTo(186,66-q*16); g.stroke(); g.globalAlpha=1 }
  if(floor===0) { const s=directory(art); g.imageSmoothingEnabled=true; g.drawImage(s.image,317,9,44,64); g.imageSmoothingEnabled=false }  // on the wall: nobody can walk behind it
}
const bakedTall=new Map()
function tall(art,floor) {
  if(!bakedTall.has(floor)) bakedTall.set(floor,(UPPER[floor]?.tall||[]).map(([y,x,top,w,h,paint])=>({y,x,top,image:art.bake(w,h,g=>{ g.translate(-x,-top); paint(kit(art,g)) })})))
  return bakedTall.get(floor)
}

// ---- An original little creature that grows: leaf ears, round belly, later antlers ----
function statue(k,x,y,s,stage) {
  const {o,r,l,poly}=k, c='#e9f4ee', d='#8fb0b0', e=shade('#8fb0b0',-.3)
  if(!stage) { o(x,y-11*s,8*s+1,11*s+1,e); o(x,y-11*s,8*s,11*s,c); o(x-3*s,y-15*s,2.6*s,4*s,'#ffffff'); for(const [a,b] of [[3,-6],[-3,-5],[4,-14]]) o(x+a*s,y+b*s,1.8*s,1.5*s,'#a8dcc8'); return }
  if(stage>1) for(const q of [-1,1]) { l(x+q*5*s,y-27*s,x+q*10*s,y-38*s,e,3*s); l(x+q*8*s,y-33*s,x+q*14*s,y-35*s,e,2.4*s); l(x+q*10*s,y-38*s,x+q*8*s,y-43*s,e,2.4*s) }
  for(const q of [-1,1]) { o(x+q*6*s,y-2*s,4*s,3*s,e); o(x+q*6*s,y-2.6*s,3.2*s,2.2*s,c) }
  o(x,y-11*s,11*s,11*s,e); o(x,y-11*s,10*s,10*s,c); o(x,y-9*s,6*s,6.4*s,'#ffffff'); o(x,y-24*s,9.4*s,8*s,e); o(x,y-24*s,8.4*s,7*s,c)
  for(const q of [-1,1]) { poly([[x+q*5*s,y-29*s],[x+q*14*s,y-36*s],[x+q*10*s,y-26*s]],e); poly([[x+q*6*s,y-29*s],[x+q*12.6*s,y-34.4*s],[x+q*9.6*s,y-27*s]],'#a8dcc8'); r(x+q*3.4*s-.8,y-25.4*s,1.8,2.6,e) }
  o(x-3*s,y-28*s,3*s,1.6*s,'#ffffff')
}
const tubes=(k,x,y)=>{ for(let j=0;j<5;j++) for(let n=0;n<5-j;n++) { const u=x-20+n*10+j*5, v=y-j*10; k.r(u-1,v-10,9,11,DARK); k.r(u,v-9,7,9,'#fff8ee'); k.r(u,v-5,7,3,j%2?'#f09a6a':TEAL); k.r(u+2,v-12,3,3,DARK); k.r(u+2.4,v-11.4,2,2,GOLD); k.r(u+1,v-9,1,8,'#ffffff') } }
const SIGN={ // the four signs of the dial
  0:(k,x,y,s)=>{ k.o(x,y,3*s,5*s,'#3f8a4e'); k.o(x-.6*s,y-.4*s,1.8*s,3.6*s,'#7fcf7a'); k.l(x,y+7*s,x,y-3*s,'#2f6b3c',1.2*s) },
  1:(k,x,y,s)=>{ k.poly([[x,y-6*s],[x+4*s,y+1.6*s],[x-4*s,y+1.6*s]],'#3f86c8'); k.o(x,y+2*s,4.2*s,4*s,'#3f86c8'); k.o(x-1.4*s,y+2*s,1.2*s,1.8*s,'#c0e6ff') },
  2:(k,x,y,s)=>{ const p=[]; for(let n=0;n<10;n++) { const a=-PI/2+n*PI/5, q=(n%2?2.6:6)*s; p.push([x+Math.cos(a)*q,y+Math.sin(a)*q]) } k.poly(p,'#e0962a'); k.o(x-.6*s,y-.8*s,1.8*s,1.6*s,'#ffe08a') },
  3:(k,x,y,s)=>{ k.o(x,y+2*s,3.8*s,3*s,'#b4583e'); for(const [a,b] of [[-4.4,-1.4],[-1.6,-3.8],[1.6,-3.8],[4.4,-1.4]]) k.o(x+a*s,y+b*s,1.5*s,1.8*s,'#b4583e') },
}

const tiled=(k,c,d)=>(x,y,u,v)=>{ const col=(x+y)%2?c:d; k.r(u,v,T,T,shade(col,-.14)); k.r(u,v,23,23,col); k.r(u,v,23,1,shade(col,.5)); if(noise(x,y)>.8) k.r(u+4,v+5,9,1,'#ffffffaa') }
const UPPER={
  // ---- Fifth floor: tomorrow, freshly polished ----
  4:{
    shell:k=>({wall:'#fff6ea',low:'#ffe2cc',trim:'#f09a6a',floor:tiled(k,'#fff4e6','#fbe4d2'),skirting:'#e0b09a'}),
    paint(k) {
      const {r,o,l}=k
      for(const u of [216,276,336]) { r(u-6,8,12,5,DARK); r(u-4,12,8,5,'#ffe9a8') }
      // Mirror frame; what it shows is drawn live.
      o(276,95,66,6,'#1a122826'); k.block(212,20,128,72,'#f7fffc',2); r(218,26,116,58,DARK); r(219,27,114,56,'#1f3c4c'); r(212,84,128,8,TEAL); for(let n=0;n<9;n++) o(222+n*13.5,88,2,2,'#eafff8')
      // Cables run from the mirror to the footprints.
      for(const [u,s] of [[228,-1],[324,1]]) { l(276+s*30,94,276+s*30,118,'#e0b09a',5); l(276+s*30,118,u,147,'#e0b09a',5); l(276+s*30,94,276+s*30,118,TEAL,2); l(276+s*30,118,u,147,TEAL,2) }
      for(const u of [228,324]) { o(u,158,23,12,'#d8a088'); o(u,155,22,11.4,LINE); o(u,154,20.6,10.4,'#ffffff'); o(u,154,16,7.6,'#d6f2e8') }
      // Path between the exhibits.
      for(let n=0;n<7;n++) { const u=60+n*26; k.poly([[u,196],[u+9,201],[u,206],[u+3,201]],'#f0b896') }
      // Message wall: a cork board full of notes.
      k.frame(364,18,64,30,'#c98a5a',()=>{ r(364,18,64,30,'#d8a874'); for(let n=0;n<17;n++) { const u=366+n%6*10+noise(n,1)*3, v=20+Math.floor(n/6)*9+noise(1,n)*2; r(u,v,8,7,['#fff8d8','#ffd6dc','#d6f0e4','#d8e6fa'][n%4]); r(u+1.4,v+2,5,1,'#8a7a70'); if(n%3) r(u+1.4,v+4,3.6,1,'#8a7a70'); r(u+3.4,v,1.4,1.4,'#d8483c') } r(398,42,9,5,'#fff8d8') })
      // Bench, plant, rope posts in front of the tube tower.
      k.shadow(26,238,46); r(25,222,46,12,DARK); r(26,218,44,10,DARK); r(27,219,42,8,'#f0b896'); r(27,219,42,2,'#ffdcc4'); r(27,228,42,5,'#d8906a'); for(const u of [29,62]) r(u,234,5,5,LINE)
      k.r(380,176,1,1,'#0000')
    },
    tall:[
      [166,20,86,112,86,k=>{ const {r,o,l}=k; [[42,14,0],[70,24,1],[104,36,2]].forEach(([u,h,n])=>{ const w=n===2?30:24; o(u,168,w/2+3,3,'#1a122833'); r(u-w/2-1,167-h*.6,w+2,h*.6+1,DARK); r(u-w/2,168-h*.6,w,h*.6-1,'#ffffff'); r(u-w/2,168-h*.6,w,3,TEAL); r(u-w/2,164,w,3,'#d8e8e4'); statue(k,u,167-h*.6,[.62,.72,1.05][n],n) }); for(const [u,v] of [[54,160],[83,152]]) { k.poly([[u,v-3],[u+6,v],[u,v+3]],'#f09a6a') } }],
      [168,380,106,58,64,k=>{ k.o(408,167,28,4,'#1a122833'); k.r(383,158,50,9,DARK); k.r(384,159,48,7,'#f09a6a'); k.r(384,159,48,2,'#ffd0b0'); tubes(k,408,158) }],
      [118,130,72,28,48,k=>{ k.pot(144,116,'#ffffff',.9); k.fern(144,108,.95,'#5fae7c') }]],
    live({art,g,k,now,objects,ids,s,sprout,acts}) {
      const {r,o,l}=k, pads=sprout?.pads||[-1,-1], show=sprout?.show, age=show?now-show[0]:-1, wake=sprout?.wake||0
      // The mirror: soft clouds asleep, the two partners growing while awake.
      g.save(); g.beginPath(); g.rect(219,27,114,56); g.clip()
      if(age<0) { for(let n=0;n<6;n++) o(219+mod(n*31+now*5,150)-18,40+noise(n,2)*34,20,5,'#3f7f8a55'); r(219,27+mod(now*14,80),114,2,'#8ff0d222'); if(wake) { g.globalAlpha=wake; r(219,83-56*wake,114,56*wake,'#8ff0d255'); g.globalAlpha=1 }
        for(const [n,u] of [[0,250],[1,302]]) { o(u,58,9,5,pads[n]>=0?'#8ff0d2':'#35606a'); for(const q of [-4,0,4]) o(u+q,50,1.7,2,pads[n]>=0?'#8ff0d2':'#35606a') } }
      else { r(219,27,114,56,'#bff0e0'); r(219,66,114,17,'#8fd07a'); for(let n=0;n<8;n++) { const a=n*PI/4+now*.2; g.globalAlpha=.3; g.fillStyle='#fff8d0'; g.beginPath(); g.moveTo(276,54); g.lineTo(276+Math.cos(a)*90,54+Math.sin(a)*90); g.lineTo(276+Math.cos(a+.3)*90,54+Math.sin(a+.3)*90); g.fill() } g.globalAlpha=1
        const grow=clamp((age-.8)/2.4,0,1), jump=Math.floor(grow*4)/4
        show[1].forEach((form,n)=>{ const id=ids[form], b=art.imgs[id+'Idle']?.bounds; if(!b) return; const base=clamp(22/Math.max(b.width,b.height),.4,.9); art.sprite(id,n?305:247,80,0,'Idle',base*(1+jump*1.25),0,false,true) })
        if(age<4) { g.globalAlpha=Math.max(0,1-mod(grow*4,1)*1.4)*(grow<1?.7:0); r(219,27,114,56,'#ffffff'); g.globalAlpha=1 } }
      g.restore(); g.globalAlpha=.16; k.poly([[224,83],[254,27],[266,27],[236,83]],'#ffffff'); k.poly([[272,83],[302,27],[307,27],[277,83]],'#ffffff'); g.globalAlpha=1
      // The partners in the room never look at it: only the picture grows.
      ;[[228,0],[324,1]].forEach(([u,n])=>{ const on=pads[n]>=0, q=on?1:.45+.25*Math.sin(now*3+n*PI); g.globalAlpha=q; for(const a of [-4.4,4.4]) { o(u+a,154,2.8,4.6,on?'#2fa884':TEAL); o(u+a,148.4,2.4,1.6,on?'#2fa884':TEAL) } g.strokeStyle=on?'#2fd0a0':TEAL; g.lineWidth=on?2.6:1.4; g.beginPath(); g.ellipse(u,154,on?18+Math.sin(now*6):18,on?9+Math.sin(now*6)*.5:9,0,0,7); g.stroke(); g.globalAlpha=1; if(on) art.glow(u,150,30,'#8ff0d266') })
      for(const u of [216,276,336]) { g.globalAlpha=.1; k.poly([[u-4,16],[u+4,16],[u+20,92],[u-20,92]],'#fff2c0'); g.globalAlpha=1 }
      if(ids.togepi!=null) objects.push([213,()=>art.sprite(ids.togepi,176,214-Math.max(0,Math.sin(now*2.2))*2,7,'Idle',.7,now,false,true)])
      const taste=since(acts,'sprout_sample',now); objects.push([203,()=>{ o(396,206,9,3,'#1a122833'); r(393,190,6,15,LINE); r(394,190,2,15,'#dfe9ea'); o(396,190,12,4.6,DARK); o(396,189,11,3.8,'#ffffff'); for(const [a,c] of [[-6,'#f0c8a8'],[0,'#e4eee8'],[6,'#f0c8a8']]) { r(396+a-2,183-(taste<1&&!a?Math.sin(taste*PI)*9:0),4,5,DARK); r(396+a-1.2,184-(taste<1&&!a?Math.sin(taste*PI)*9:0),2.6,3.4,c) } }])
    }
  },
  // ---- Sixth floor: numbers, lamps and paper ----
  5:{
    shell:k=>({wall:'#dcd8c4',low:'#8a9a8c',trim:'#6f8276',floor:(x,y,u,v)=>{ for(let j=0;j<3;j++) { const c=noise(Math.floor((x+j)/2),y*3+j)>.5?'#a89a82':'#9e907a'; k.r(u,v+j*8,T,8,c); k.r(u,v+j*8,T,1,shade(c,.2)); k.r(u,v+j*8+7,T,1,shade(c,-.24)) } },skirting:'#5d6a60'}),
    paint(k) {
      const {r,o,l,g}=k
      // Number chart: rows of numbers, one pencilled name.
      k.frame(236,18,34,28,'#8a6a4a',()=>{ r(236,18,34,28,'#fbf6e4'); for(let j=0;j<7;j++) { r(238,20.5+j*3.6,8,1.4,'#5d6a70'); r(249,21.6+j*3.6,18,.6,'#c8c0a8') } g.strokeStyle='#4a6a9a'; g.lineWidth=.9; g.beginPath(); for(let u=0;u<12;u++) g.lineTo(251+u,34.6+Math.sin(u*1.4)*1.2); g.stroke() })
      // Wall of drawers.
      o(348,95,64,5,'#1a122833'); r(286,13,124,82,DARK); r(287,14,122,80,'#6f7f72'); for(let j=0;j<7;j++) for(let n=0;n<8;n++) { const u=289+n*15, v=16+j*11, c=noise(j,n)>.86?'#a8b49c':'#8fa090'; r(u,v,14,10,'#4a584e'); r(u+1,v+1,12,8,c); r(u+1,v+1,12,1.4,shade(c,.36)); r(u+3,v+3,8,2.6,'#fbf6e4'); r(u+4,v+4,5,1,'#5d6a70'); r(u+5.4,v+7,3.4,1,DARK) }
      r(304,27+11,13,12,DARK); r(303,40,15,9,'#a8b49c'); for(let n=0;n<5;n++) r(305+n*2.4,36-n%2,1.8,6,'#fff8e6'); r(306,43,9,2.6,'#fbf6e4')
      // Ladder on its rail.
      r(286,24,124,2,DARK); for(const u of [380,396]) { l(u,24,u+(u>388?3:-3),99,DARK,4); l(u,24,u+(u>388?3:-3),98,'#c8965a',2.2) } for(let n=0;n<7;n++) { r(379-n*.3,32+n*9.6,19+n*.6,3,DARK); r(379-n*.3,32.6+n*9.6,19+n*.6,1.6,'#e0b27a') }
      // Desk with the lamp.
      k.rug(180,136,96,58,'#5d6a7a','#a8b0b8',{fringe:false,plain:true}); k.chest(192,142,70,25,'#8a5f42',12); for(const u of [194,252]) { r(u,157,8,9,'#6a4530'); o(u+4,161,1,1,GOLD) }
      r(243,144,8,7,DARK); r(244,145,6,5,'#c8764a'); r(251,146,2,3,DARK); r(196,145,11,7,'#fff8e6'); r(197,147,8,1,'#8a90a8'); r(197,149,6,1,'#8a90a8')
      // Copier.
      k.chest(25,186,46,28,'#dfe5e2',9); r(29,184,30,5,DARK); r(30,184,28,3.4,'#8a9a9a'); r(30,199,22,3,DARK); r(31,202,20,2,'#fff8e6'); for(let n=0;n<3;n++) o(58+n*4,199,1.3,1.3,['#2fa884','#ffd36b','#d8483c'][n])
      // Old cardboard boxes.
      for(const [u,v,w,h] of [[362,216,22,21],[385,213,26,24],[412,219,19,18],[367,199,20,16],[391,195,19,17]]) { r(u-1,v-1,w+2,h+2,DARK); r(u,v,w,h,'#c49a66'); r(u,v,w,4,'#e2bd88'); r(u+w/2-2,v,4,h,'#efe0b8'); r(u+3,v+h-7,7,4,'#fbf6e4') }
      // Pipes and a clock without hurry.
      r(120,12,2,1,'#0000'); for(const v of [13,17]) { r(214,v,20,2.4,'#6f8276'); r(272,v,14,2.4,'#6f8276') }
      k.r(416,20,24,28,DARK); k.r(417,21,22,26,'#24323c'); for(let n=0;n<7;n++) k.r(417,22+n*3.6,22,2.2,'#b8c0b0')
    },
    tall:[
      [168,190,110,74,58,k=>{ const {r,o,l}=k; o(204,147,8,3,DARK); o(204,146,7,2.2,'#4f7f6a'); l(204,146,204,128,DARK,2.4); r(195,118,20,11,DARK); k.poly([[198,119],[212,119],[215,128],[195,128]],'#4f9a7a'); r(198,119,14,2,'#8fd0b0') }],
      [166,382,84,36,84,k=>{ const {r,o}=k; o(397,166,17,3.4,'#1a122833'); r(385,92,24,74,DARK); r(386,93,22,72,'#7c8a94'); r(386,93,22,3,'#b8c6cc'); r(386,93,2,72,'#a4b2ba'); r(388,99,18,42,'#5d6a74'); r(389,100,16,40,'#8a98a2'); o(397,118,7.4,7.4,DARK); o(397,118,6.2,6.2,'#dfe6ea'); r(388,146,18,14,'#5d6a74'); r(392,144,10,7,'#fff8d8'); r(393,146,7,1,'#8a7a70'); r(393,148,5,1,'#8a7a70') }],
      [238,164,196,104,46,k=>{ const {r,o}=k; k.shelf(168,206,94,31,2,'#8a6a4a',(i,j,u,v)=>{ if(i===2&&j===1) { r(u-6,v-7,12,7,'#e88a9a'); r(u-6,v-7,12,2,'#ffc4cc'); for(let n=0;n<3;n++) k.o(u+9+n*3,v-2,1.6,1.6,['#ffd36b','#8fd0b0','#ff9ab0'][n]) } else k.books(u-9,v,17,i+j*5,11) },4) }]],
    live({art,g,k,now,objects,ids,sprout,acts,s}) {
      const {r,o,l}=k, code=sprout?.code||[], open=sprout?.open
      // Night outside, the lamp on the desk, one tube that flickers.
      art.glow(204,140,44+Math.sin(now*3),'#ffe0a066'); const f=mod(now,7)>6.6&&Math.sin(now*60)>0?.4:1; for(const u of [330,150]) { r(u-22,3,44,4,DARK); g.globalAlpha=u===330?f:1; r(u-20,4,40,2,'#f6fff0'); g.globalAlpha=(u===330?f:1)*.5; art.glow(u,10,30,'#f0ffe066'); g.globalAlpha=1 }
      steam(art,g,247,143,now,{n:3,rise:14,size:.6})
      // The night book: shut, or held open with the four signs above it.
      objects.push([169,()=>{
        if(!code.length) { r(219,146,17,12,DARK); r(220,147,15,10,'#b5493f'); r(220,147,15,2,'#e07a6a'); r(224,150,7,3,'#fff2cf') }
        else { r(212,144,32,14,DARK); r(213,145,15,12,'#fffaf0'); r(228,145,15,12,'#f6eeda'); r(227.4,145,1.4,12,'#c8b898'); for(let n=0;n<4;n++) r(215+n%2*0,147+n*2.4,10,1,'#c8c0a8') }
      }])
      if(code.length) keepFree(SIGNS)
      if(code.length) objects.push([8000,()=>{ const w=92, x=228-w/2, y=100+Math.sin(now*2);  art.glow(228,y+14,62,'#ffe9a855'); g.fillStyle=DARK; g.beginPath(); g.roundRect(x-1.4,y-1.4,w+2.8,31,7); g.fill(); g.beginPath(); g.moveTo(222,y+28); g.lineTo(234,y+28); g.lineTo(228,y+37); g.fill(); g.fillStyle='#fffaf0'; g.beginPath(); g.roundRect(x,y,w,28,6); g.fill()
        code.forEach((c,n)=>{ const u=x+13+n*22, done=n<(sprout.dial||0); o(u,y+14,10,10,done?'#bfe8d2':'#f2e6c8'); SIGN[c](k,u,y+14,1.25); if(done) { l(u+3,y+21,u+6,y+24,'#2fa884',2); l(u+6,y+24,u+11,y+17,'#2fa884',2) } }) }])
      // Dial of the cabinet; its door stands ajar once opened.
      objects.push([167,()=>{ if(open) { r(388,99,18,42,'#2c2938'); for(let n=0;n<5;n++) { r(390+n%2,128-n*4,13,4,'#8a7a70'); r(390.6+n%2,128.6-n*4,12,3,['#fff8e6','#ffd6dc','#e4f0fa'][n%3]) } r(383,99,5,42,DARK); r(384,100,3,40,'#a4b2ba') } else { const a=(sprout?.dial||0)*PI/2+since(acts,'sprout_box',now)*0; l(397,118,397+Math.cos(a-PI/2)*4.6,118+Math.sin(a-PI/2)*4.6,'#d8483c',2); for(let n=0;n<4;n++) o(397+Math.cos(n*PI/2)*5,118+Math.sin(n*PI/2)*5,1,1,DARK); for(let n=0;n<4;n++) o(391+n*4,134,1.4,1.4,n<(sprout?.dial||0)?'#8ff0b0':'#3a4650') } }])
      // The copier hums; a sheet slides out.
      const c=since(acts,'sprout_copy',now); if(c<2.6) { if(c<1) { art.glow(44,186,22,'#d8fff0aa'); r(30+c*24,184,4,3,'#eafff8') } else { const q=clamp((c-1)*1.4,0,1), kind=((acts.sprout_copy?.[0]||1)-1)%3; objects.push([216,()=>{ r(33,203,16,2+q*17,DARK); r(34,203,14,1+q*17,'#fffaf0'); if(q>.8) { if(kind===0) { o(41,212,4.6,3.6,'#6a5a5a'); o(39.4,212,1,1,'#fffaf0'); o(42.6,212,1,1,'#fffaf0') } else if(kind===1) for(const s of [-1,1]) { o(41+s*3,214,2.4,3,'#8a7a70'); for(let n=0;n<3;n++) r(41+s*3-2+n*1.7,208,1,4,'#8a7a70') } else SIGN[3](k,41,212,.8) } }]) } }
      if(ids.sentret!=null) objects.push([233,()=>art.sprite(ids.sentret,140,230,6,'Idle',.8,now,false,true)])
    },
    forms:['sentret']
  },
  // ---- Seventh floor: a garden under the open sky ----
  6:{
    paint(k,map) {
      const {r,o,l,poly}=k, W=map.rows[0].length*T, H=map.rows.length*T, bottom=12*T, u=5*T
      r(0,0,W,H,'#122631'); r(7,3,W-14,bottom+4,DARK); r(12,8,W-24,60,'#8fd0ea')
      for(let y=3;y<12;y++) for(let x=0;x<19;x++) { const a=Math.max(12,x*T), b=Math.min(W-12,x*T+T), c=(x+y)%2?'#d8cdb4':'#cdc1a6'; if(b>a) { r(a,y*T,b-a,T,shade(c,-.2)); r(a,y*T,b-a-1,23,c); r(a,y*T,b-a-1,1,shade(c,.4)); if(x>0&&x<18&&noise(x,y)>.72) { o(x*T+6+noise(y,x)*10,y*T+22,4,1.6,'#8fae6a'); o(x*T+4,y*T+20,2,1.4,'#a8c47e') } if(x>0&&x<18&&noise(y,x)>.8) l(x*T+5,y*T+8,x*T+13,y*T+12,shade(c,-.16),1) } }
      // Grass around the little tree, stepping stones.
      o(240,176,58,38,'#7f9a5a'); o(240,174,57,37,'#9fc070'); for(let n=0;n<46;n++) { const a=noise(n,3)*PI*2, q=Math.sqrt(noise(3,n)); l(240+Math.cos(a)*54*q,174+Math.sin(a)*34*q,241+Math.cos(a)*54*q,170+Math.sin(a)*34*q,n%2?'#7fa858':'#bcd88a',1.2) } for(let n=0;n<11;n++) { const a=n*1.9, u=240+Math.cos(a)*(34+n%3*8), v=176+Math.sin(a)*(22+n%3*4); o(u,v,2,1.8,['#ffffff','#ffd36b','#ff9ab0'][n%3]); o(u,v,.8,.8,'#e0962a') }
      for(const [a,b] of [[196,188],[188,204],[184,222],[160,236]]) { o(a,b+1,9,4.6,'#a89a7c'); o(a,b,8.4,4,'#e6dcc4') }
      // Flower boxes and rain barrels.
      k.crate(25,151,70,17,'#a9744c'); r(27,148,66,8,DARK); r(28,149,64,6,'#5a3a2c'); for(let n=0;n<13;n++) k.flower(31+n*4.8,153,['#ffd36b','#fffaf0','#b89ae8','#ff9a6a'][n%4],7+noise(n,1)*8); for(let n=0;n<9;n++) l(30+n*7.4,154,27+n*7.4,143+noise(n,5)*4,LEAF,1.6)
      for(const x of [37,60]) { o(x,239,13,3.4,'#1a122833'); r(x-11,214,22,25,DARK); r(x-10,215,20,23,'#a8693e'); for(const v of [219,231]) r(x-10,v,20,2.6,'#5d6a74'); for(const v of [-5,0,5]) r(x+v,215,1,23,'#7a4a30'); o(x,215,11,4.6,DARK); o(x,214.6,9.6,3.6,'#7fc0dc'); o(x-2,214,3,1,'#e0f6ff') }
      // Bench with small notches on its back, and the way down.
      k.shadow(290,238,68); r(289,212,70,12,DARK); r(290,213,68,4,'#d89a5e'); r(290,218,68,4,'#c8874e'); r(289,224,70,8,DARK); r(290,225,68,6,'#e0a868'); r(290,225,68,1.6,'#f8d09a'); for(const x of [293,350]) r(x,231,4,7,DARK); for(let n=0;n<6;n++) r(300+n*3,213+(n%2),1,3+n*.6,'#7a4a30')
      r(7,bottom-3,W-14,10,DARK); r(8,bottom-2,W-16,6,'#9fb0ae'); r(8,bottom-2,W-16,2,'#dfe9ea'); r(u-8,bottom-8,T+16,20,LINE); r(u-6,bottom-6,T+12,16,'#35606a'); for(let n=0;n<4;n++) { r(u-4,bottom-5+n*4,T+8,4,shade('#9fb8bc',-.12*n)); r(u-4,bottom-5+n*4,T+8,1,'#e6f2f2') }
    },
    // The sky changes live, so everything standing in front of it is its own picture.
    tall:[
      [-1,8,38,440,36,k=>{ const {r}=k; r(8,58,440,15,DARK); r(9,59,438,13,'#b8c6c4'); r(9,59,438,3,'#e6f0ee'); for(let x=16;x<444;x+=26) { r(x,44,3,16,DARK); r(x+.8,44,1.4,16,'#f3faf8') } r(8,42,440,4,DARK); r(9,43,438,2,'#f3faf8') }],
      [.5,52,8,80,68,k=>{ const {r}=k; r(52,8,82,66,DARK); r(53,9,80,64,'#c8d6d4'); r(53,9,80,4,'#eef6f4'); r(56,16,56,58,LINE); r(58,18,52,55,'#dfe9ea'); r(61,32,46,41,DARK) }],
      [118,284,8,128,114,k=>{ const {r,o,l,poly}=k; o(348,119,64,5,'#1a122833'); poly([[284,40],[300,12],[396,12],[412,40]],DARK); poly([[287,38],[302,14],[394,14],[409,38]],'#5f8f7a'); for(let n=0;n<4;n++) l(289+n*3.6,36-n*6,407-n*3.6,36-n*6,'#4a7564',1); poly([[287,38],[302,14],[306,14],[292,38]],'#8fc0a4'); r(288,38,120,80,DARK); r(289,40,118,77,'#d8b484'); for(let v=48;v<117;v+=9) { r(289,v,118,1,'#b8906a'); r(289,v+1,118,1,'#ecd0a0') }
        r(294,54,46,36,DARK); r(296,56,42,32,'#ffdf8a'); r(296,56,42,10,'#fff2c0'); r(316,56,2,32,'#8a5f42'); r(296,71,42,2,'#8a5f42'); r(292,90,50,5,DARK); r(293,91,48,3,'#ecd0a0'); r(302,82,7,7,DARK); r(303,83,5,6,'#e8f4f0'); r(323,82,7,7,DARK); r(324,83,5,6,'#c8a8a0'); r(324,83,5,2,'#a89a90')
        r(356,56,34,62,DARK); r(358,58,30,60,'#4f8a7a'); r(361,62,24,20,'#7fb8a4'); r(361,86,24,24,'#437868'); o(384,90,1.8,1.8,GOLD); r(363,66,20,9,DARK); r(364,67,18,7,'#fff8e6'); r(366,69,14,1,'#8a7a70'); r(368,71,10,1,'#8a7a70'); k.lamp(400,66); k.pot(348,117,'#c8764a',.5); k.bush(348,112,.45,LEAF,'#ff9ab0') }]],
    live({art,g,k,now,objects,s,ids,view,acts}) {
      const {r,o,l,poly}=k, m=s.scene.minutes??720, h=m/60, dark=clamp((Math.abs(h-12)-5.5)/2,0,1), dusk=clamp(1-Math.abs(Math.abs(h-12)-6)/1.6,0,1)
      const mix=(a,b,q)=>'#'+[1,3,5].map(n=>Math.round(parseInt(a.slice(n,n+2),16)*(1-q)+parseInt(b.slice(n,n+2),16)*q).toString(16).padStart(2,'0')).join('')
      for(let n=0;n<6;n++) r(12,n*17-LOFT,432,17,mix(mix(['#6fb8e4','#82c4e8','#98d0ec','#aedcee','#c4e6ee','#dcf0ea'][n],['#5a5a9a','#7a64a0','#b0749a','#e08a80','#f6ae74','#ffd08a'][n],dusk),['#141c48','#18224f','#1e2a58','#263462','#2e3e6c','#384874'][n],dark))
      if(dark>.3) for(let n=0;n<40;n++) { g.globalAlpha=dark*(.4+.5*Math.abs(Math.sin(now*(.6+noise(n,1))+n))); r(16+noise(n,6)*420,6-LOFT+noise(6,n)*72,1,1,'#fff6d8') } g.globalAlpha=1
      g.save(); g.beginPath(); g.rect(12,-LOFT,432,HIGH); g.clip()
      for(let n=0;n<4;n++) { const x=mod(n*127+now*3,480)-30; g.globalAlpha=.75*(1-dark*.7); o(x,16-LOFT+n%2*16,22,5,'#ffffff'); o(x+10,12-LOFT+n%2*16,13,6,'#ffffff'); g.globalAlpha=1 }
      g.restore()
      skyline(art,g,dark,now)
      // The weather vane beside the lift.
      objects.push([.6,()=>{ r(250,14,4,50,DARK); r(251,14,2,48,'#dfe9ea'); r(243,58,18,6,DARK); r(244,59,16,4,'#c8a45a'); const a=Math.sin(now*.6)*.35+Math.sin(now*1.7)*.12, w=Math.cos(a)*17, y=18+Math.sin(a)*4; l(252-w,y+2,252+w,y-2,DARK,4); l(252-w,y+2,252+w,y-2,GOLD,2); poly([[252+w+6,y-2.6],[252+w-3,y-8],[252+w-3,y+3]],GOLD); poly([[252-w-6,y-3],[252-w+4,y+2],[252-w-6,y+7]],'#e2566a'); o(252,14,3,3,GOLD) }])
      // The little tree, in no hurry.
      const water=since(acts,'sprout_tree',now), sway=Math.sin(now*.9)*1.6
      objects.push([190,()=>{ o(240,190,22,6,'#1a122833'); for(let n=0;n<9;n++) { const a=n*PI/4.5; o(240+Math.cos(a)*20,185+Math.sin(a)*6,4.4,3.2,DARK); o(240+Math.cos(a)*20,184.4+Math.sin(a)*6,3.6,2.4,'#c8c0b0') } o(240,185,16,4.4,'#6a4632')
        l(240,186,238+sway*.3,166,'#3f2a24',7); l(240,186,238+sway*.3,166,'#8a5f42',4.4); l(238,170,226+sway,154,'#3f2a24',4.6); l(238,170,226+sway,154,'#8a5f42',2.6); l(239,168,254+sway,150,'#3f2a24',4.6); l(239,168,254+sway,150,'#8a5f42',2.6); l(238,166,240+sway,144,'#8a5f42',2.6)
        for(const [a,b,q] of [[224,150,9],[256,147,10],[240,138,11],[232,143,8],[248,155,7],[215,157,6]]) { const x=a+sway*(1+(186-b)/60), y=b; o(x,y+1,q+1,q*.8+1,'#2f5a3a'); o(x,y,q,q*.8,'#5fa05a'); o(x-q*.3,y-q*.3,q*.5,q*.34,'#a0d080') }
        if(water<3) for(let n=0;n<8;n++) { const q=water/3; g.globalAlpha=1-q; o(240+Math.cos(n*.8)*18,166-q*20-n%3*5,1.6,1.6,'#c8f0a0'); g.globalAlpha=1 } }])
      if(water<1.6) objects.push([192,()=>{ const q=clamp(water*4,0,1)*clamp((1.6-water)*4,0,1); g.save(); g.translate(214,172); g.scale(-1,1); g.rotate(-q*.5); r(-7,-6,13,11,DARK); r(-6,-5,11,9,'#6fa8b8'); l(-6,0,-14,-5,DARK,3.4); l(-6,0,-13.6,-4.8,'#6fa8b8',1.8); g.restore(); for(let n=0;n<6;n++) r(229+n%3*3,172+mod(water*2+n/6,1)*13,1.4,3,'#a8e0f4') }])
      else objects.push([210,()=>{ o(202,211,8,2.4,'#1a122833'); r(196,200,12,11,DARK); r(197,201,10,9,'#6fa8b8'); r(197,201,10,2,'#a8d8e0'); l(207,206,213,200,DARK,3); l(207,206,212.6,200.4,'#6fa8b8',1.6) }])
      // Telescope, looking out over the railing.
      objects.push([206,()=>{ o(396,206,10,3,'#1a122833'); for(const a of [-7,0,7]) { l(396,188,396+a,206,DARK,3.4); l(396,188,396+a,205,'#8a98a2',1.6) } g.save(); g.translate(396,184); g.rotate(-.35); r(-13,-5,26,10,DARK); r(-12,-4,24,8,TEAL); r(-12,-4,24,2,'#a8ecd6'); r(12,-6,5,12,DARK); r(-16,-3,4,6,DARK); g.restore() }])
      if(dark>.2) { art.glow(317,72,34,'#ffdf8a'+Math.round(dark*120).toString(16).padStart(2,'0')); art.glow(400,66,20,'#ffd36baa') }
      // Bulbs along the railing.
      for(let n=0;n<17;n++) { const x=20+n*26, y=47+Math.sin(n*PI)*0+(n%2?2:0); objects.push([.2,()=>{ o(x,y,2,2.4,DARK); o(x,y,1.4,1.8,Math.sin(now*2+n)>0?'#ffe9a8':'#ffc870') }]) }
      if(ids.hoppip!=null) { const x=118+Math.sin(now*.3)*46, y=182+Math.sin(now*.7)*8; objects.push([700,()=>{ o(x,y+34,7,2.4,'#1a122833'); art.sprite(ids.hoppip,x,y+14+Math.sin(now*2)*3,Math.cos(now*.3)>0?6:2,'Idle',.74,now,false,true) }]) }
    },
    forms:['hoppip']
  },
}
// Looking north from the roof: the last houses, then maple woods, and the railway from under the building through
// all of them to a line as thin as a hair before the snowy mountains.
let north=null
// The picture is much higher than the wall of a room: the sky goes on above the plan (LOFT), and the camera looks up there
// from the railing (world.js: head).
const LOFT=110, HIGH=66+LOFT, FAR=94, LAND=HIGH-FAR, K=LAND/45 // FAR: the horizon; the wall of the roof hides the lowest part
export const roomAbove=id=>id===TOWER[TOP] ? LOFT : 0
const RAIL=v=>{ const k=(HIGH-v)/LAND; return [184-44*k*k*k+26*k,32*(1-k)**1.5+.5] } // height -> middle and half its width
function skyline(art,g,dark,now) {
  north||=art.bake(864,HIGH*2,q=>{
    q.scale(2,2)
    const {r,o,poly}=kit(art,q)
    // Mountains: far ones pale, near ones with snow down to the shoulders.
    for(const [c,snow,base,step,high,s] of [['#a9c3da','#dfeaf4',FAR+1,54,27,3],['#86a5c4','#f7fbff',FAR+2,88,46,8]]) for(let n=-1;n<10;n++) {
      const x=n*step+noise(n,s)*34, h=high*(.55+noise(s,n)*.5), w=step*.8
      poly([[x-w,base],[x-w*.35,base-h*.6],[x,base-h],[x+w*.42,base-h*.52],[x+w,base]],c)
      poly([[x,base-h],[x+w*.42,base-h*.52],[x+w,base],[x+w*.3,base]],shade(c,-.09))
      poly([[x-w*.35,base-h*.6],[x,base-h],[x+w*.42,base-h*.52],[x+w*.2,base-h*.46],[x+w*.06,base-h*.62],[x-w*.1,base-h*.42],[x-w*.2,base-h*.56]],snow)
      poly([[x,base-h],[x+w*.42,base-h*.52],[x+w*.2,base-h*.46],[x+w*.06,base-h*.62]],shade(c,.25))
    }
    for(let v=FAR;v<HIGH;v++) r(0,v,432,1.2,v<FAR+4*K?'#a3b8a8':v<FAR+12*K?'#97ab7e':'#8a9c62')
    // Woods in rows, smaller and bluer towards the mountains. The line runs through a broad clearing.
    for(let row=0;row<16;row++) { const k=row/15, y=FAR+1+(k*k*36+k*5)*K, size=(1.5+k*5)*K
      for(let n=0;n<432/size;n++) { const x=n*size*1.2+noise(n,row)*size, [m,half]=RAIL(Math.min(HIGH-1,y+2))
        if(Math.abs(x-m)<half*1.7+size+1) continue
        const warm=['#d9763a','#c9542f','#e2a03e','#b8693a','#7f9a5a'][Math.floor(noise(row,n+3)*5)], c=k<.25?['#8fa6a0','#a09a8c','#8a9a90'][n%3]:warm
        o(x,y+size*.5,size*.95,size*.8,shade(c,-.28)); o(x-.3,y,size*.85,size*.72,c)
        if(k>.4) { o(x-size*.3,y-size*.3,size*.34,size*.26,shade(c,.3)); o(x+size*.34,y+size*.12,size*.26,size*.2,shade(c,-.13)); o(x-size*.05,y+size*.3,size*.24,size*.16,shade(c,.12)) } } }
    // The bed of stones, the sleepers and two bright rails.
    for(let v=HIGH;v>FAR;v-=.5) { const [x,half]=RAIL(v); r(x-half*1.35,v,half*2.7,.6,'#c9b796'); r(x-half*1.35,v,half*.2,.6,'#a8926f'); r(x+half*1.15,v,half*.2,.6,'#a8926f') }
    for(let z=1;z<40;z+=.42) { const v=FAR+LAND/z, [x,half]=RAIL(v); if(half>.8) r(x-half,v-1.3/z,half*2,Math.max(.35,4/z),'#6b4a35') }
    for(let v=HIGH;v>FAR;v-=.25) { const [x,half]=RAIL(v), w=Math.max(.4,half*.11); for(const s of [-1,1]) { r(x+s*half*.7-w/2,v,w,.35,'#54606f'); r(x+s*half*.7-w/2,v,w*.45,.35,'#eef4fa') } }
    // Roofs of the last houses below.
    q.translate(0,HIGH-60)
    for(const [x,w,c] of [[22,34,'#c8553a'],[62,28,'#5a7a92'],[98,30,'#a8483c'],[262,34,'#5a7a92'],[306,28,'#d8924a'],[346,36,'#a8483c'],[392,30,'#7a5a82']]) { const y=32; poly([[x-3,y+9],[x+4,y],[x+w-4,y],[x+w+3,y+9]],shade(c,-.35)); poly([[x-1.6,y+8.4],[x+4.6,y+1],[x+w-4.6,y+1],[x+w+1.6,y+8.4]],c); r(x-1,y+9,w+2,22,'#ecd8b4'); for(let n=0;n<w-6;n+=4) r(x+3+n,y+3+n%8/4,2.4,.8,shade(c,.22)); r(x+w*.68,y-4,4,6,'#8a5a48'); r(x+w*.68-.6,y-4.6,5.2,1.4,'#5b3d35') }
  })
  g.imageSmoothingEnabled=true; g.drawImage(north,12,-LOFT,432,HIGH); g.imageSmoothingEnabled=false
  // Now and then a wisp of cloud drifts before the mountains.
  for(let n=0;n<3;n++) { const x=12+mod(now*1.3+n*170,470)-30, y=FAR-LOFT-12-n%2*9; g.save(); g.beginPath(); g.rect(12,-LOFT,432,HIGH); g.clip(); g.globalAlpha=.4*(1-dark); art.oval(x,y,40,2.4,'#ffffff'); art.oval(x+18,y-2,22,2.2,'#ffffff'); g.restore() }
  if(dark>.1) {
    g.globalAlpha=dark*.6; art.rect(12,FAR-LOFT-50,432,LAND+50,'#141c48'); g.globalAlpha=dark
    // At night the line is a string of signal lamps.
    for(let n=1;n<11;n++) { const v=FAR+LAND/(1.1+n*n*.22), [x,half]=RAIL(v), y=v-LOFT, size=2.4/(1+n*.12), on=mod(now*.5-n*.16,3)>.4; art.oval(12+x+half*1.6,y,size,size,on?'#ffe08a':'#b8925a'); if(on) art.glow(12+x+half*1.6,y,11/(1+n*.12),'#ffd98a99') }
    for(const x of [46,84,122,286,328,370,414]) art.rect(x,51,4,4,'#ffd98a')
    g.globalAlpha=1
  }
}

export const shellOf=(art,g,floor)=>UPPER[floor]?.shell?.(kit(art,g))
export function paintUpper(art,g,floor,map) { UPPER[floor].paint(kit(art,g),map) }
export function drawUpper(art,g,objects,floor,s,now,ids,view) {
  const room=UPPER[floor], trip=s.scene.trip, acts=trip?.homes?.acts||{}
  if(!room) return lower(art,g,objects,floor,now,ids,acts)
  if(room.forms) art.loadWild(room.forms,['Walk','Idle'])
  for(const p of tall(art,floor)) objects.push([p.y,()=>g.drawImage(p.image,p.x,p.top)])
  room.live({art,g,k:kit(art,g),objects,now,ids,s,view,acts,sprout:trip?.sprout})
}
// What was added to the lower four floors.
function lower(art,g,objects,floor,now,ids,acts) {
  const k=kit(art,g), {r,o}=k
  if(floor===0) { const q=since(acts,'sprout_badge',now), bow=q<.8?Math.sin(q/.8*PI)*3:0
    objects.push([214,()=>{ o(36,215,14,3.4,'#14263433'); r(24,176+bow,24,38-bow,LINE); r(25,177+bow,22,36-bow,'#ffffff'); r(25,177+bow,22,4,TEAL); r(28,184+bow,16,12,DARK); r(29,185+bow,14,10,'#bfeee6'); o(33,189+bow,1.2,1.6,DEEP); o(39,189+bow,1.2,1.6,DEEP); r(34,192+bow,4,1,DEEP); r(29,201,14,3,DARK); if(q<.3) { g.globalAlpha=1-q/.3; art.glow(36,190,60,'#ffffffcc'); g.globalAlpha=1 } if(q>.7&&q<4) { const d=clamp((q-.7)*2,0,1)*13; r(30,203,12,d+1,DARK); r(31,203,10,d,'#fffaf0'); if(d>11) { r(32,205,8,6,'#bfe6e0'); o(35,208,2,2,'#ffdcc0'); o(38,209,1.6,1.6,GOLD); r(32,213,8,1,'#8a90a8') } } }]) }
  if(floor===3) { const q=since(acts,'sprout_pudding',now), w=q<1.4?Math.sin(q*18)*2*(1-q/1.4):0; o(372,66,6,2,DARK); o(372,63,5,4,DARK); o(372,63,4,3.2,GOLD); r(371,57.6,2,2.4,DARK); o(352,67,9,3,'#8aa0a8'); o(352,66,8,2.4,'#ffffff'); k.poly([[346.6,65],[357.4,65],[355+w,56],[349+w,56]],'#c8803a'); k.poly([[347.6,64.4],[356.4,64.4],[354.4+w,58],[349.6+w,58]],'#ffe08a'); k.poly([[349+w,56],[355+w,56],[354.6+w,59],[349.4+w,59]],'#a85a2a'); o(352+w,55,1.6,1.6,'#e2464a') }
}
