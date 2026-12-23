// 水里游的鱼群：路线和物种由服务端下发（swimmers.py），这里只按本地时钟画。
// 每条鱼半身在水下，过一阵沉下去只剩影子，再浮上来。
const wanted=new Set()

export function heading(dx,dy) {return (Math.round(Math.atan2(-dx,dy)*4/Math.PI)+8)%8}

export function place(school,k,t) {
  const a=t*school.speed+k*(k%3 ? .74 : .82)+school.x
  // 同一群里的鱼稍微错开，不排成一条线。
  const wide=1-.16*(k%2)
  return {x:(school.x+.5+Math.cos(a)*school.rx*wide)*24, y:(school.y+.5+Math.sin(a)*school.ry*wide)*24,
    face:heading(-Math.sin(a)*school.rx*school.speed,Math.cos(a)*school.ry*school.speed)}
}

export function draw(art,c,schools,shown,view,t,ids) {
  if(!schools || !shown?.length) return
  const {sprite,oval}=art,{x,y,w,h}=view
  for(const n of shown) {
    const s=schools[n]
    if(!s || (s.x-s.rx)*24>x+w+40 || (s.x+s.rx)*24<x-40 || (s.y-s.ry)*24>y+h+60 || (s.y+s.ry)*24<y-40) continue
    if(!wanted.has(s.form)) {
      wanted.add(s.form)
      art.loadWild([s.form],['Walk']).catch(()=>wanted.delete(s.form))
    }
    for(let k=0;k<s.n;k++) {
      const p=place(s,k,t),u=Math.round(p.x),v=Math.round(p.y)
      if(u<x-30 || u>x+w+30 || v<y-10 || v>y+h+40) continue
      const up=Math.max(0,Math.min(1,.8+1.5*Math.sin(t*.45+k*1.9+n)))
      oval(u,v,9,3.4,'#0d2f5a55')
      if(up<=0) continue
      c.save()
      c.globalAlpha*=.25+.75*up
      c.beginPath();c.rect(u-32,v-52,64,52);c.clip()
      sprite(ids[s.form],u,v+4+(1-up)*8,p.face,'Walk',.72,t*.6+k*.3)
      c.restore()
      // 水线：身子两边各一道白纹。
      const ring=7+(t*1.3+k*.4)%1*7
      c.beginPath();c.ellipse(u,v,ring,ring*.34,0,0,7)
      c.lineWidth=1;c.strokeStyle=`rgba(226,248,255,${(.55*up*(1-(ring-7)/7)).toFixed(3)})`;c.stroke()
    }
  }
}
