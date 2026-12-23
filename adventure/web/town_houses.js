// The painted houses of the town, given other colours. Runs in sprite_worker.js, or on the page
// where there is no worker.
const SHEETS={lab:[8,0,402,397],tackle_shop:[413,23,414,374],bakery:[831,0,419,386],photo_studio:[0,404,415,405],herbalist:[416,413,420,397],
  hall:[837,386,417,423],dojo:[0,817,424,432],temple:[425,810,410,441],clock:[836,809,418,443]}
const mod=(a,b)=>((a%b)+b)%b
// Draws house name twice its size on g. rule: [hue from, hue to, rotation, saturation factor].
export function recolour(g,sheet,name,w,h,rule) {
  g.imageSmoothingEnabled=true; g.imageSmoothingQuality='high'
  g.drawImage(sheet,...SHEETS[name],0,0,w*2,h*2)
  if(!rule) return
  const [from,to,turn,rich]=rule, img=g.getImageData(0,0,w*2,h*2), d=img.data
  for(let n=0;n<d.length;n+=4) {
    if(d[n+3]<8) continue
    const r=d[n]/255, q=d[n+1]/255, b=d[n+2]/255, hi=Math.max(r,q,b), lo=Math.min(r,q,b), c=hi-lo
    if(c<.09) continue
    let hue=hi===r?mod((q-b)/c,6):hi===q?(b-r)/c+2:(r-q)/c+4
    hue*=60
    if(!(hue>=from&&hue<=to || hue+360>=from&&hue+360<=to)) continue
    const l=(hi+lo)/2, s=Math.min(1,c/(1-Math.abs(2*l-1)+1e-6)*rich), H=mod(hue+turn,360)/60, C=(1-Math.abs(2*l-1))*s, X=C*(1-Math.abs(H%2-1)), m=l-C/2
    const [R,G,B]=H<1?[C,X,0]:H<2?[X,C,0]:H<3?[0,C,X]:H<4?[0,X,C]:H<5?[X,0,C]:[C,0,X]
    d[n]=(R+m)*255; d[n+1]=(G+m)*255; d[n+2]=(B+m)*255
  }
  g.putImageData(img,0,0)
}
