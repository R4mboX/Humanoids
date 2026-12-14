import { writeFile } from 'node:fs/promises'
import * as T from 'three'
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js'

globalThis.FileReader = class {
  async readAsArrayBuffer(blob) {
    this.result = await blob.arrayBuffer()
    this.onloadend()
  }
}
const tau=2*Math.PI,sin=Math.sin,cos=Math.cos,exp=Math.exp
function random(seed){let n=seed|0;return(a=0,b=1)=>{n=(Math.imul(n,1664525)+1013904223)>>>0;return a+(b-a)*n/4294967296}}
const sum=(a,b)=>a.map((v,i)=>v+b[i]),sub=(a,b)=>a.map((v,i)=>v-b[i]),mul=(a,m)=>a.map(v=>v*m)
const lerp=(a,b,t)=>sum(mul(a,1-t),mul(b,t)),norm=a=>mul(a,1/(Math.hypot(...a)||1))
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
const clamp=(v,l=0,h=1)=>Math.max(l,Math.min(v,h))
const dir=(a,r,y=0)=>[cos(a)*r,y,sin(a)*r]
function firewood(id){
 const r=random(938173+id*17861),parts=[],bark=[110,57,38],dark=[57,30,27],sap=[202,125,62]
 let group=0
 function tri(a,b,c,col,emit=0){
  const n=norm(cross(sub(b,a),sub(c,a)))
  parts.push({v:[a,b,c],col,n,emit,group})
 }
 function quad(a,b,c,d,col,emit=0){tri(a,b,c,col,emit);tri(a,c,d,col,emit)}
 function billet(start,end,R,N,offset,split=0){
  group++
  const axis=norm(sub(end,start)),right=norm(cross(axis,[0,1,0])),up=cross(right,axis)
  const warps=Array.from({length:N},()=>r(.936,1.067))
  const point=(j,k,t,lift=0)=>{
   const a=tau*j/N+offset
   let x=cos(a),y=sin(a)
   if(split)y=Math.min(.57,y)
   const f=((j%N)+N)%N
   const vector=sum(mul(right,x),mul(up,y))
   const range=k*R*warps[f]*(1-.055*t)
   return sum(sum(lerp(start,end,t),mul(vector,range)),mul(axis,lift))
  }
  for(let n=0;n<N;n++){
   const a=tau*(n+.5)/N+offset
   const flat=split&&sin(a)>.76
   const edge=(t,q,v=1)=>lerp(point(n,v,t),point(n+1,v,t),q)
   const strip=(u,v,a,b,col,height,glow=0)=>quad(edge(u,a,height),edge(v,a,height),edge(v,b,height),edge(u,b,height),col,glow)
   const shade=flat?sap:mul(bark,r(.74,1.26))
   strip(0,1,0,1,shade,1)
   const grains=flat?18:12
   for(let j=0;j<grains;j++){
    const u=r(.001,.94),v=Math.min(u+r(.06,flat?.48:.29),.999),a=r(.01,.87),b=Math.min(.99,a+r(.036,.16))
    strip(u,v,a,b,mul(shade,r(.55,1.47)),r(1.002,1.015))
   }
   for(let j=0;j<5;j++){
    const u=r(.01,.82),v=Math.min(.98,u+r(.08,.38))
    const q=r(.01,.89)
    strip(u,v,q,q+r(.015,.048),mul(flat?[136,65,32]:dark,r(.79,1.05)),1.016)
   }
   strip(0,1,.966,.999,mul(bark,.43),1.01)
   strip(.007,.67,.015,.037,mul(shade,1.2),1.01)
   for(let j=0;j<(id===1?10:7);j++){
    let u=r(...(id===1?[.43,.97]:id===0?[.21,.68]:[0,.4]))
    const v=Math.min(.99,u+r(.036,.215)),a=r(.01,.79),b=Math.min(.99,a+r(.12,.38))
    const dist=Math.hypot(...edge(u,a))
    const toCenter=id===1?u:id===0?1-Math.abs(u-.5)*2:1-u
    if(r()>.12+toCenter*.75)continue
    strip(u,v,a,b,mul([43,29,30],r(.58,1.19)),1.019+j*.0006)
    if(r()>.58)strip(u,v-.012,a,a+.045,[255,69,7],1.028,1)
   }
  }
  for(let z=0;z<=1;z++){
   const t=z,sign=z?1:-1
   const P=(j,s,m=0)=>point(j,s,t,sign*m)
   const rings=[1,.94,.827,.695,.63,.459,.418,.213,.143,0]
   const grades=[dark,bark,[243,170,89],[160,78,43],[225,143,72],[163,83,43],[214,131,64],[156,80,40],bark]
   let scorched=(id===1&&z===1)||(id===2&&z===0)
   for(let i=0;i<rings.length-1;i++){
    const a=rings[i],b=rings[i+1]
    for(let j=0;j<N;j++){
     let color=mul(grades[i],r(.934,1.047))
     if(scorched)color=lerp(color,[42,26,23],.78)
     quad(P(j,a),P(j+1,a),P(j+1,b),P(j,b),color)
    }
   }
   for(let q=0;q<3;q++){
    let a=Math.floor(r(0,N)),t=r(.18,.72)
    tri(P(a,.83,.001),lerp(P(a,.83,.001),P(a+1,.83,.001),.19),P(a,t,.001),[81,37,26])
   }
  }
 }
 if(id===0){
  for(let s of [-1,1])billet([-.462,.084,s*.178],[.462,.084,s*.178],.094,9,.12+s*.07)
  for(let s of [-1,1])billet([s*.214,.246,-.43],[s*.214,.246,.43],.089,9,.07+s*.09,1)
 }else if(id===1){
  for(let j=0;j<4;j++){
   let a=j*tau/4+.22
   billet(dir(a,.402+r(-.027,.023),.027),dir(a+.43,.081,.575+r(-.052,.067)),.081,8,.35,1)
  }
 }else{
  for(let j=0;j<4;j++){
   let a=j*tau/4
   billet(dir(a+.22,.094,.065),dir(a,.518+r(-.024,.012),.109),.114,9,.18,1)
  }
 }
 group=5
 for(let j=0;j<154;j++){
  const a=r(0,tau),radius=.385*Math.sqrt(r()),size=r(.009,.051)*(1-.9*radius)
  const h=r(.013,.054)*(1-radius*1.6)+.012
  const p=dir(a,radius,h),heat=r()>.19+radius*1.47
  let bright=heat?(r()<.32?[255,185,43]:[255,r(38,109),7]):mul([67,52,54],r(.41,1.68))
  let v=Array.from({length:5},(_,i)=>sum(p,dir(a+i*tau/5,size*r(.81,1.33),r(-.01,.006))))
  const top=sum(p,[0,size*.7,0]),low=[p[0],-.003,p[2]]
  for(let i=0;i<5;i++){
   tri(top,v[i],v[(i+1)%5],mul(bright,r(.78,1.08)),heat?1:0)
   tri(low,v[i],v[(i+1)%5],mul(bright,.45),heat?.78:0)
  }
 }
 return parts
}

const pos=[], colors=[]
for (const {v,col,emit} of firewood(0)) {
  const c = new T.Color().setRGB(...(emit ? [0.19,0.12,0.09] : col.map(x=>Math.min(x/222,1))),T.SRGBColorSpace)
  for(const p of v) {
    pos.push(...p)
    colors.push(c.r,c.g,c.b)
  }
}
const geo = new T.BufferGeometry()
geo.setAttribute('position',new T.Float32BufferAttribute(pos,3))
geo.setAttribute('color',new T.Float32BufferAttribute(colors,3))
geo.computeVertexNormals()
const mesh = new T.Mesh(geo,new T.MeshStandardMaterial({vertexColors:true,side:T.DoubleSide}))
mesh.name='Kreuzstapel'
const data = await new GLTFExporter().parseAsync(mesh,{binary:true})
await writeFile(new URL('../godot/world/models/99.glb',import.meta.url), new Uint8Array(data))
