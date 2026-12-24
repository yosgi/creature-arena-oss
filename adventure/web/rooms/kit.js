// Pieces the rooms of Maple Bridge and the fishing huts are built from: walls, floors, windows and
// furniture with one outline, one light (from the upper left) and one shadow. Everything here is
// painted into the room's baked picture. Coordinates are world pixels; a cell is 24. Furniture that
// stands on cell rows y..y+h-1 ends two pixels above the lower edge of its cells.
export const T=24, PI=Math.PI, DARK='#2c2233', CREAM='#fff2cf', GOLD='#ffd36b', RED='#c8483c', LEAF='#5fa05a'
export const mod=(a,b)=>((a%b)+b)%b, clamp=(v,a=0,b=1)=>Math.max(a,Math.min(b,v))
export const noise=(x,y)=>{ const v=Math.sin(x*127.1+y*311.7)*43758.5; return v-Math.floor(v) }
// Lighter (k > 0) or darker (k < 0) version of a colour.
const shades=new Map()
export function shade(hex,k) {
  const key=hex+k
  if(!shades.has(key)) {
    const to=k>0?[255,244,214]:[34,20,44], a=Math.abs(k)
    shades.set(key,'#'+[1,3,5].map((n,i)=>Math.round(parseInt(hex.slice(n,n+2),16)*(1-a)+to[i]*a).toString(16).padStart(2,'0')).join(''))
  }
  return shades.get(key)
}
// The tools bound to one canvas: r rectangle, o ellipse, l line, plus the furniture below.
export function kit(art,g) {
  const {oval:o,line:l}=art
  // Whole pixels only, so that small pieces stay crisp.
  const r=(x,y,w,h,c)=>{ const a=Math.round(x), b=Math.round(y); art.rect(a,b,Math.max(1,Math.round(x+w)-a),Math.max(1,Math.round(y+h)-b),c) }
  const poly=(pts,c)=>{ g.fillStyle=c; g.beginPath(); for(const [x,y] of pts) g.lineTo(x,y); g.closePath(); g.fill() }
  const shadow=(x,y,w,h=4)=>{ g.fillStyle='#1a122833'; g.beginPath(); g.ellipse(x+w/2,y,w/2+3,h,0,0,7); g.fill() }
  // A block with an outline, light edge above and dark edge below.
  const block=(x,y,w,h,c,edge=2)=>{ r(x-1,y-1,w+2,h+2,DARK); r(x,y,w,h,c); r(x,y,w,edge,shade(c,.32)); r(x,y+h-edge,w,edge,shade(c,-.24)); r(x+w-1,y+edge,1,h-edge*2,shade(c,-.14)) }
  // A table or cupboard seen from slightly above: the top is `deep` high, then the front.
  const chest=(x,y,w,h,c,deep=8)=>{ shadow(x,y+h+1,w); r(x-1,y-1,w+2,h+2,DARK); r(x,y,w,deep,shade(c,.26)); r(x,y,w,1,shade(c,.55)); r(x,y+deep,w,h-deep,c); r(x,y+deep,w,2,shade(c,-.3)); r(x,y+h-2,w,2,shade(c,-.3)) }
  const grain=(x,y,w,h,c)=>{ for(let k=0;k<w*h/90;k++) r(x+noise(x+k,y)*(w-7),y+noise(y+k,x)*(h-1),4+noise(k,x)*5,1,shade(c,-.16)) }
  // Cupboard doors or drawers on a front.
  const doors=(x,y,w,h,n,c,knob=GOLD)=>{ const k=w/n; for(let i=0;i<n;i++) { r(x+i*k+1,y,k-2,h,shade(c,-.26)); r(x+i*k+2,y+1,k-4,h-2,shade(c,.08)); r(x+i*k+2,y+1,k-4,1,shade(c,.34)); o(x+(i+.5)*k,y+h/2,1.3,1.3,knob) } }
  // Open shelves: put(col,row,x,y) draws one thing standing at x, y.
  const shelf=(x,y,w,h,rows,c,put,cols=4)=>{
    shadow(x,y+h+1,w); r(x-2,y-2,w+4,h+4,DARK); r(x-1,y-1,w+2,h+2,c); r(x-1,y-1,w+2,2,shade(c,.36)); const step=(h-2)/rows
    for(let j=0;j<rows;j++) { r(x+1,y+2+j*step,w-2,step-3,shade(c,-.5)); r(x+1,y+2+j*step,w-2,2,'#00000030') }
    for(let j=0;j<rows;j++) { const v=y+2+(j+1)*step-3; for(let i=0;i<cols;i++) put?.(i,j,x+(i+.5)*w/cols,v); r(x-1,v,w+2,3,shade(c,.12)); r(x-1,v,w+2,1,shade(c,.42)) }
  }
  const jar=(x,y,c,h=9)=>{ r(x-4,y-h-1,8,h+1,DARK); r(x-3,y-h,6,h,shade(c,.3)); r(x-3,y-h*.72,6,h*.72,c); r(x-3,y-h,1.5,h-1,'#ffffff88'); r(x-3.5,y-h-3,7,3,DARK); r(x-2.5,y-h-2,5,1.4,GOLD) }
  const books=(x,y,w,seed=1,h=11)=>{ let u=x; const tones=['#b5493f','#3f6f8f','#5a8a58','#d8a24a','#7a5a92','#e8dcc0']; for(let k=0;u<x+w-2;k++) { const n=2+Math.floor(noise(k,seed)*3), q=h-noise(seed,k)*4; r(u,y-q,n+1,q,DARK); r(u+.5,y-q+.5,n,q-.5,tones[Math.floor(noise(k+seed,4)*6)]); r(u+.5,y-q+2,n,1,'#ffffff55'); u+=n+1 } }
  const frame=(x,y,w,h,c,inside)=>{ r(x-3,y-3,w+6,h+6,DARK); r(x-2,y-2,w+4,h+4,c); r(x-2,y-2,w+4,1,shade(c,.45)); r(x,y,w,h,'#fff8e6'); g.save(); g.beginPath(); g.rect(x,y,w,h); g.clip(); inside?.(x,y,w,h); g.restore(); r(x-1,y+h+3,w+2,2,'#00000026') }
  // A window with a sill, daylight and, with `cloth`, curtains to both sides.
  const pane=(x,y,w,h,c,{sky='#a8dcef',cloth,view,arch}={})=>{
    if(arch) { o(x+w/2,y+2,w/2+3,9,DARK); o(x+w/2,y+2,w/2+2,8,c) }
    r(x-3,y-3,w+6,h+6,DARK); r(x-2,y-2,w+4,h+4,c); r(x-2,y-2,w+4,1,shade(c,.45)); r(x,y,w,h,sky); r(x,y+h*.55,w,h*.45,shade(sky,.35))
    g.save(); g.beginPath(); g.rect(x,y,w,h); g.clip(); if(view) view(x,y,w,h); else { o(x+w*.3,y+h*.34,w*.2,3,'#ffffffcc'); o(x+w*.46,y+h*.42,w*.18,2.6,'#ffffffcc'); o(x+w*.16,y+h+3,w*.3,8,'#d9763f'); o(x+w*.62,y+h+4,w*.34,9,'#c65a38'); o(x+w*.9,y+h+2,w*.24,8,'#e59a45') }
    poly([[x+2,y+h],[x+w*.45,y],[x+w*.62,y],[x+w*.2,y+h]],'#ffffff30'); g.restore()
    r(x+w/2-1,y,2,h,c); r(x,y+h*.48,w,1.6,c); r(x-5,y+h+2,w+10,4,DARK); r(x-4,y+h+2,w+8,3,shade(c,.2)); r(x-4,y+h+2,w+8,1,shade(c,.5))
    if(cloth) { r(x-7,y-7,w+14,3,DARK); r(x-6,y-6,w+12,1.4,GOLD); for(const s of [0,1]) { const u=s?x+w-3:x-6; r(u-1,y-5,11,h+7,DARK); r(u,y-5,9,h+6,cloth); for(const k of [1,4,7]) r(u+k,y-4,1.4,h+4,shade(cloth,k===4?.3:-.18)); r(u-1,y+h*.55,11,2,GOLD) } }
  }
  const rug=(x,y,w,h,a,b,{round,fringe=true,plain}={})=>{
    if(round) { o(x,y+1,w+2,h+2,'#1a122844'); o(x,y,w,h,shade(a,-.3)); o(x,y,w-2,h-1.6,a); o(x,y,w-6,h-4.4,b); o(x,y,w-8,h-6,a); for(let k=0;k<16;k++) { const n=k*PI/8; o(x+Math.cos(n)*(w-14),y+Math.sin(n)*(h-10),2.2,1.6,b) } o(x,y,w*.42,h*.42,b); o(x,y,w*.36,h*.36,shade(a,.12)); return }
    if(fringe) for(let k=0;k<h;k+=3) { r(x-3,y+k,3,1.4,shade(b,-.1)); r(x+w,y+k,3,1.4,shade(b,-.1)) }
    r(x-1,y-1,w+2,h+2,shade(a,-.4)); r(x,y,w,h,a); r(x+3,y+3,w-6,h-6,b); r(x+5,y+5,w-10,h-10,a); if(!plain) for(let k=x+11;k<x+w-8;k+=12) poly([[k,y+h/2-4],[k+4,y+h/2],[k,y+h/2+4],[k-4,y+h/2]],b)
  }
  const pot=(x,y,c='#b8693f',s=1)=>{ o(x,y+1,7*s,2.4*s,'#1a122844'); poly([[x-6.5*s,y-9*s],[x+6.5*s,y-9*s],[x+5*s,y+1],[x-5*s,y+1]],DARK); poly([[x-5.5*s,y-8*s],[x+5.5*s,y-8*s],[x+4*s,y],[x-4*s,y]],c); r(x-7*s,y-10*s,14*s,3.4*s,DARK); r(x-6*s,y-9.4*s,12*s,2.2*s,shade(c,.25)) }
  const bush=(x,y,s,c=LEAF,dots)=>{ for(const [a,b,n] of [[-5,0,5],[5,0,5],[0,-3,6],[-3,-7,4.4],[4,-7,4.6],[0,-10,4]]) o(x+a*s,y+b*s+1,n*s+1,n*s*.86+1,shade(c,-.45)); for(const [a,b,n] of [[-5,0,5],[5,0,5],[0,-3,6],[-3,-7,4.4],[4,-7,4.6],[0,-10,4]]) o(x+a*s,y+b*s,n*s,n*s*.86,c); for(const [a,b] of [[-6,-3],[1,-6],[-2,-12],[4,-10]]) o(x+a*s,y+b*s,2.2*s,1.5*s,shade(c,.3)); if(dots) for(let k=0;k<7;k++) { const u=x+(noise(k,x)-.5)*15*s, v=y-noise(x,k)*13*s; o(u,v,1.9,1.9,shade(dots,-.35)); o(u,v-.4,1.4,1.4,dots) } }
  const fern=(x,y,s=1,c=LEAF)=>{ for(let k=0;k<9;k++) { const a=-PI*.95+k*PI*.112, n=(12+noise(k,x)*5)*s; l(x,y,x+Math.cos(a)*n,y+Math.sin(a)*n*.95,shade(c,-.4),3.4*s); l(x,y,x+Math.cos(a)*n,y+Math.sin(a)*n*.95,k%2?c:shade(c,.22),1.8*s) } }
  const flower=(x,y,c,h=9)=>{ l(x,y,x+(noise(x,y)-.5)*3,y-h,'#3f7a4a',1.2); o(x,y-h,3,2.8,shade(c,-.35)); o(x,y-h-.3,2.4,2.2,c); o(x,y-h-.4,.9,.9,'#fff2a8') }
  const crate=(x,y,w,h,c='#c08a52')=>{ block(x,y,w,h,c,1.4); for(let k=1;k*6<h;k++) r(x,y+k*6,w,1,shade(c,-.3)); r(x+2,y,2,h,shade(c,-.18)); r(x+w-4,y,2,h,shade(c,-.18)) }
  const parcel=(x,y,w,h,c='#d1a066',tape='#e0584a')=>{ o(x+w/2,y+h,w/2+2,2,'#1a122838'); block(x,y,w,h,c,1); r(x+w/2-1.4,y,2.8,h,shade(tape,.1)); r(x,y+h*.42,w,2,shade(tape,.1)); o(x+w/2-2,y+h*.42,2.2,1.6,tape); o(x+w/2+2,y+h*.42,2.2,1.6,tape) }
  const cup=(x,y,c='#fffaf0',tea='#b8683a')=>{ r(x-4,y-6,8,7,DARK); r(x-3,y-5,6,5,c); r(x+4,y-4,2,3,DARK); o(x,y-5,3,1.4,tea) }
  const cushion=(x,y,c)=>{ o(x,y+1.4,11,5,DARK); o(x,y,10,4.4,shade(c,-.18)); o(x,y-.8,9.4,3.8,c); o(x-2,y-1.8,5,1.4,shade(c,.35)); o(x,y-.8,1,.7,GOLD) }
  const stool=(x,y,c='#a86a3c')=>{ o(x,y+1,8,2.6,'#1a122840'); for(const k of [-5,4]) r(x+k,y-7,2,8,DARK); o(x,y-8,8,3.8,DARK); o(x,y-8.6,7,3,shade(c,.2)) }
  const lamp=(x,y,c=GOLD)=>{ r(x-1,y-8,2,5,DARK); r(x-4,y-4,8,9,DARK); r(x-3,y-3,6,7,c); r(x-2,y-2,2,4,'#fffbe0'); r(x-5,y-5,10,2,DARK); r(x-3,y+5,6,2,DARK) }
  const basket=(x,y,w,h,c='#c9964f')=>{ o(x+w/2,y+h,w/2+2,2.6,'#1a122840'); poly([[x-1,y],[x+w+1,y],[x+w-2,y+h+1],[x+2,y+h+1]],DARK); poly([[x,y+1],[x+w,y+1],[x+w-3,y+h],[x+3,y+h]],c); for(let j=0;j<h-1;j+=3) for(let k=0;k<w-4;k+=4) r(x+2+k+(j%2)*2,y+2+j,2,1.4,shade(c,j%2?.3:-.25)); r(x-2,y-1,w+4,3,DARK); r(x-1,y-.4,w+2,1.8,shade(c,.3)) }
  return {r,o,l,poly,shadow,block,chest,grain,doors,shelf,jar,books,frame,pane,rug,pot,bush,fern,flower,crate,parcel,cup,cushion,stool,lamp,basket,g,art}
}

// ---- Floors: (kit, x, y of the floor, width, height, colour) ----
export const FLOORS={
  boards({r},x0,y0,w,h,c) {
    for(let j=0;j*8<h;j++) { let u=x0-noise(j,3)*30; for(let k=0;u<x0+w;k++) { const n=34+noise(j,k)*30, a=Math.max(x0,u), b=Math.min(x0+w,u+n), tone=shade(c,(noise(k,j*3)-.5)*.22); if(b>a) { r(a,y0+j*8,b-a,8,tone); r(a,y0+j*8,b-a,1,shade(tone,.16)); r(a,y0+j*8+7,b-a,1,shade(tone,-.26)); if(u>x0) r(a,y0+j*8,1,8,shade(tone,-.36)); r(a+3,y0+j*8+3,1,1,shade(tone,-.4)); if(b-a>22) r(a+9+noise(k,j)*8,y0+j*8+4,7,1,shade(tone,-.12)) } u+=n } }
  },
  tatami({r},x0,y0,w,h,c) {
    r(x0,y0,w,h,c); const edge='#3f5a4a'
    for(let j=0;j*36<h;j++) for(let k=-1;k*72<w;k++) { const u=x0+k*72+(j%2)*36, v=y0+j*36, a=Math.max(x0,u), b=Math.min(x0+w,u+72), q=Math.min(36,h-j*36); if(b<=a) continue
      r(a,v,b-a,q,shade(c,(noise(j,k)-.5)*.14)); for(let n=2;n<q;n+=2) r(a,v+n,b-a,.6,shade(c,-.1)); for(let n=0;n<(b-a)/6;n++) r(a+n*6,v,1,q,shade(c,.1)+'66'); r(a,v,b-a,3,edge); r(a,v+q-3,b-a,3,edge); for(let n=a+3;n<b-3;n+=6) { r(n,v+1,2,1,'#c9b26a'); r(n,v+q-2,2,1,'#c9b26a') } if(u>x0) r(a,v,1,q,shade(c,-.3)) }
  },
  tiles({r,poly},x0,y0,w,h,c,d,mark) {
    for(let j=0;j*T<h;j++) for(let k=0;k*T<w;k++) { const u=x0+k*T, v=y0+j*T, n=Math.min(T,x0+w-u), q=Math.min(T,y0+h-v), col=(j+k)%2?c:d; r(u,v,n,q,shade(col,-.22)); r(u,v,n-1,q-1,col); r(u,v,n-1,1,shade(col,.4)); r(u,v,1,q-1,shade(col,.26)); if(mark&&(j+k)%2&&n===T&&q===T) poly([[u+11.5,v+7],[u+16,v+11.5],[u+11.5,v+16],[u+7,v+11.5]],mark); if(noise(j,k)>.78) r(u+5,v+6,6,1,'#ffffff55') }
  },
  stone({r},x0,y0,w,h,c) {
    r(x0,y0,w,h,shade(c,-.4)); for(let j=0;j*16<h;j++) { let u=x0-noise(j,8)*16; for(let k=0;u<x0+w;k++) { const n=18+noise(k,j+5)*16, a=Math.max(x0,u), b=Math.min(x0+w,u+n), tone=shade(c,(noise(j+2,k)-.5)*.26), q=Math.min(16,h-j*16); if(b-a>2) { r(a+1,y0+j*16+1,b-a-1,q-1,tone); r(a+1,y0+j*16+1,b-a-1,1,shade(tone,.3)); r(a+1,y0+j*16+q-2,b-a-1,1,shade(tone,-.2)); if(noise(k,j)>.6) r(a+6,y0+j*16+7,5,1,shade(tone,-.2)) } u+=n } }
  },
}
const PAPERS={
  stripe({r},x,y,w,h,c) { for(let k=0;k<w;k+=12) { r(x+k,y,Math.min(6,w-k),h,shade(c,.18)); r(x+k+2.6,y,.8,h,shade(c,-.08)) } },
  plank({r},x,y,w,h,c) { for(let j=0;j<h;j+=9) { r(x,y+j,w,1,shade(c,-.28)); r(x,y+j+1,w,1,shade(c,.18)); for(let k=noise(j,1)*40;k<w;k+=46+noise(j,k)*20) r(x+k,y+j,1,9,shade(c,-.3)) } },
  brick({r},x,y,w,h,c) { for(let j=0;j<h;j+=7) for(let k=-(j/7%2)*8;k<w;k+=16) { const a=Math.max(0,k), b=Math.min(w,k+15); if(b>a) { const q=Math.min(6,h-j), tone=shade(c,(noise(j,k)-.5)*.3); r(x+a,y+j,b-a,q,tone); r(x+a,y+j,b-a,1,shade(tone,.24)) } } },
  plaster({r,o},x,y,w,h,c) { for(let k=0;k<w/9;k++) o(x+noise(k,5)*w,y+noise(5,k)*h,6+noise(k,k)*8,2,shade(c,noise(k,2)>.5?.14:-.05)+'88'); for(let k=0;k<5;k++) r(x+noise(k,9)*(w-10),y+noise(9,k)*h,5,1,shade(c,-.14)) },
  dots({o},x,y,w,h,c) { for(let j=0;j*10<h;j++) for(let k=0;k*14<w;k++) o(x+7+k*14+(j%2)*7,y+5+j*10,1.8,1.8,shade(c,.45)) },
}
// The empty room. o: wall colour and paper, low (panelling), trim, beam, floor [kind, colours...].
export function shell(k,map,{wall,paper='plaster',low,trim,beam,floor,posts=[],mat='#a8483c'}) {
  const {r,o,l,g,poly}=k, exit=map.gates.find(q=>q.kind==='exit')||map.gates[0], W=map.rows[0].length*T, H=map.rows.length*T, bottom=exit.y*T, u=exit.x*T
  r(0,0,W,H,'#122631'); r(7,3,W-14,bottom+7,DARK)
  g.save(); g.beginPath(); g.rect(14,10,W-28,62); g.clip(); r(14,10,W-28,62,wall); PAPERS[paper](k,14,10,W-28,42,wall); g.restore()
  if(low) { r(14,50,W-28,22,low); for(let x=18;x<W-34;x+=22) { r(x,54,18,14,shade(low,-.22)); r(x+1,55,16,12,shade(low,.06)); r(x+1,55,16,1,shade(low,.3)) } }
  r(14,47,W-28,4,shade(trim,-.45)); r(14,47,W-28,2.6,trim); r(14,47,W-28,1,shade(trim,.45))
  FLOORS[floor[0]](k,14,72,W-28,bottom-72,...floor.slice(1))
  r(14,68,W-28,4,shade(beam,-.1)); r(14,68,W-28,1,shade(beam,.3)); for(const [q,a] of [[4,'2e'],[8,'1c'],[13,'12']]) r(14,72,W-28,q,'#1a1228'+a)
  // Beams: ceiling, corners and the posts asked for.
  r(7,3,W-14,9,DARK); r(8,4,W-16,7,beam); r(8,4,W-16,2,shade(beam,.34)); for(let x=30;x<W-20;x+=58) r(x,7,12,1,shade(beam,-.24))
  for(const x of [7,W-14]) { r(x,3,7,bottom+5,DARK); r(x+1,4,5,bottom+3,beam); r(x+1,4,1.6,bottom+3,shade(beam,.34)); for(let v=26;v<bottom;v+=44) r(x+3,v,1,9,shade(beam,-.26)) }
  for(const x of posts) { r(x-4,10,8,62,DARK); r(x-3,10,6,62,beam); r(x-3,10,1.6,62,shade(beam,.34)) }
  r(14,72,5,bottom-72,'#1a12281c'); r(W-19,72,5,bottom-72,'#1a122814')
  // Lower wall and the open door: daylight falls onto the mat.
  r(7,bottom-3,W-14,10,DARK); r(8,bottom-2,W-16,6,beam); r(8,bottom-2,W-16,2,shade(beam,.34))
  r(u-8,bottom-4,T+16,14,DARK); r(u-6,bottom-4,T+12,12,'#f2dca4'); poly([[u-6,bottom-4],[u+T+6,bottom-4],[u+T+14,bottom-26],[u-14,bottom-26]],'#ffe9a81c')
  k.block(u-5,bottom-19,T+10,13,mat,1); r(u-2,bottom-16,T+4,7,shade(mat,.24)); r(u,bottom-14,T,3,mat)
  return {W,H,bottom,u}
}

// ---- Things that move, drawn every frame ----
export function steam(art,g,x,y,t,{n=4,rise=24,size=1,color='#fffdf4',alpha=.5}={}) {
  for(let k=0;k<n;k++) { const q=mod(t*.34+k/n+noise(x,k),1); g.globalAlpha=alpha*Math.sin(q*PI); art.oval(x+Math.sin(t*1.2+k*2.1+x)*3.4*q*size,y-q*rise,(1.8+q*4)*size,(1.6+q*3.2)*size,color) }
  g.globalAlpha=1
}
export function gear(g,x,y,r,a,c,teeth=10,hole=.3) {
  const wheel=(R,col)=>{ g.fillStyle=col; g.beginPath(); for(let k=0;k<teeth*4;k++) { const n=a+k*PI/teeth/2, q=k%4<2?R:R*.82; g.lineTo(x+Math.cos(n)*q,y+Math.sin(n)*q) } g.closePath(); g.fill() }
  wheel(r+1.3,DARK); wheel(r,c)
  g.strokeStyle=shade(c,.34); g.lineWidth=1.4; g.beginPath(); g.arc(x,y,r*.66,PI*.9,PI*1.7); g.stroke()
  for(let k=0;k<4;k++) { const n=a+k*PI/2; g.fillStyle=shade(c,-.5); g.beginPath(); g.ellipse(x+Math.cos(n)*r*.46,y+Math.sin(n)*r*.46,r*.15,r*.15,0,0,7); g.fill() }
  g.fillStyle=DARK; g.beginPath(); g.arc(x,y,r*hole*.7,0,7); g.fill(); g.fillStyle=GOLD; g.beginPath(); g.arc(x,y,r*hole*.42,0,7); g.fill()
}
// How far through its effect the last use of a thing is: seconds since then, or a large number.
export const since=(acts,key,now)=>acts[key]?Math.max(0,now-acts[key][1]):999
