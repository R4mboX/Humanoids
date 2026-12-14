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
function torch(id){
 const list=[],triangles=[],r=random(47+id*1109)
 const wood=[159,91,43],light=[218,156,80],dark=[69,35,27],coal=[30,33,43],glut=[255,66,2]
 function tri(a,b,c,col,bright=0){
  let n=norm(cross(sub(b,a),sub(c,a)))
  let start=list.length/9
  for(let p of [a,b,c])list.push(...p,...n,...col.map(k=>k+bright*1000))
  triangles.push(start,start+1,start+2)
 }
 function quad(a,b,c,d,col,hot){tri(a,b,c,col,hot);tri(a,c,d,col,hot)}
 function ring(y,rad,n=8,offset=0,jag=0,wave=0,cx=0,cz=0){
  return Array.from({length:n},(_,i)=>sum(dir(i*tau/n+offset,rad*r(1-jag,1+jag),y+wave*r(-1,1)),[cx,0,cz]))
 }
 function shell(a,b,col,hot=0,grain=0){
  const n=a.length
  for(let j=0;j<n;j++){
   let k=(j+1)%n,A=a[j],B=b[j],C=b[k],D=a[k]
   const base=mul(col,r(.77,1.22))
   quad(A,B,C,D,base,hot)
   let p=(x,y)=>{let v=lerp(lerp(A,D,x),lerp(B,C,x),y);return [v[0]*1.009,v[1],v[2]*1.009]}
   for(let q=0;q<grain;q++){
    let x=r(.01,.94),y=r(0,.96),u=Math.min(x+r(.04,.18),.999),v=Math.min(y+r(.025,.43),.998)
    quad(p(x,y),p(x,v),p(u,v),p(u,y),mul(base,r(.44,1.6)),hot)
   }
  }
 }
 function cap(a,col,hot=0){
  for(let j=1;j<a.length-1;j++)tri(a[0],a[j+1],a[j],col,hot)
 }
 function band(y,h,rad,col,n=9,hot=0,angle=.11,tilt=0,upper=rad){
  const loop=(v,s)=>ring(v,s,n,angle).map(([x,Y,z])=>[x,Y+tilt*x,z])
  let a=loop(y,rad),b=loop(y+h,upper)
  shell(a,b,col,hot);cap(b,mul(col,1.12),hot);cap(a.reverse(),mul(col,.7),hot)
 }
 const N=id===0?8:id===1?7:6
 let levels=[[-.171,.028],[-.160,.035],[-.072,.031],[.116,.032],[.207,.035],[.239,.042]]
 let rings=levels.map(([y,w])=>ring(y,w,N,.18,.048))
 for(let i=0;i<rings.length-1;i++)shell(rings[i],rings[i+1],i===0?dark:(id===2?dark:wood),0,17)
 cap(rings[0].reverse(),wood)
 band(-.149,.004,.0355,wood)
 function tie(y,rad,n){
  band(y-.004,n*.0105+.009,rad-.002,dark)
  for(let i=0;i<n;i++)band(y+i*.0105,.0085,rad+i*.0006,i%2?[179,105,47]:light,10,0,.14,.065)
 }
 if(id===0){
  tie(.182,.043,4)
  shell(ring(.22,.04),ring(.262,.069),dark,0,10)
  const levels=[[.242,.047],[.26,.064],[.303,.071],[.349,.058],[.379,.038]]
  const l=levels.map(([y,w])=>ring(y,w,9,.09,.13,.012))
  for(let j=0;j<4;j++)shell(l[j],l[j+1],glut,1)
  cap(l[4],[255,170,10],1)
  for(let j=0;j<4;j++)for(let i=0;i<9;i++){
   const k=(i+1)%9
   let f=(x,y)=>{const a=lerp(lerp(l[j][i],l[j][k],x),lerp(l[j+1][i],l[j+1][k],x),y);return [a[0]*1.067,a[1],a[2]*1.067]}
   let a=f(.036,.044),b=f(.065,r(.72,.99)),c=f(.91,.935),d=f(.94,.05),o=f(.44,.49)
   o[0]*=1.095;o[2]*=1.095
   let col=mul(coal,r(.42,1.37))
   for(let [A,B] of [[a,b],[b,c],[c,d],[d,a]])tri(A,B,o,mul(col,r(.68,1.4)))
  }
 }else if(id===1){
  band(.234,.119,.047,[247,64,5],7,1,.079,0,.063)
  for(let i=0;i<7;i++){
   let a=i*tau/7,top=r(.348,.428)
   const part=(y,w,dist)=>ring(y,w,5,a,.095,.006,dist*cos(a),dist*sin(a))
   let p=part(.153,.015,.031),q=part(.269,.019,.048),b=part(top-.045,.021,.081),d=part(top,.012,.09)
   shell(p,q,wood);shell(q,b,[100,47,24]);shell(b,d,coal)
   cap(d,glut,1)
   let u=lerp(b[0],b[1],.28)
   tri(b[0],d[0],u,[255,102,7],1)
  }
  tie(.165,.055,3)
  tie(.212,.065,3)
 }else{
  band(.142,.013,.039,light,6)
  band(.173,.009,.041,light,6)
  band(.2,.06,.044,wood,8,0,.19,0,.105)
  band(.236,.027,.088,dark,8,0,.19,0,.107)
  band(.247,.009,.103,light,8,0,.19,0,.11)
  band(.264,.085,.081,[242,67,3],8,1,.19,0,.092)
  for(let i=0;i<36;i++){
   let a=tau*i/36
   const color=i%3===0?[255,185,22]:i%3===1?[255,116,8]:[248,86,3]
   quad(dir(a,.084,.265),dir(a,.093,r(.299,.346)),dir(a+.115,.093,r(.312,.333)),dir(a+.115,.084,.265),color,1)
  }
  for(let i=0;i<8;i++){
   const a=tau*i/8+.19
   const section=(y,d,w)=>ring(y,w,4,a+.75,0,0,d*cos(a),d*sin(a))
   shell(section(.247,.088,.015),section(.354,.113,.016),coal)
   const p=dir(a,.111,.315),v=ring(.315,.025,5,a,.22,.022,p[0]*.58,p[2]*.58)
   shell(v,ring(.374,.023,5,a,.32,.014,p[0]*.58,p[2]*.58),coal)
  }
  band(.333,.024,.121,dark,8,0,.19,0,.125)
  band(.351,.008,.127,light,8,0,.19)
  band(.36,.023,.08,glut,7,1)
 }
 return {vertices:new Float32Array(list),projected:new Float32Array(list.length),idx:new Uint16Array(triangles)}
}

const { vertices } = torch(1)
const pos=[], colors=[]
for (let i=0;i<vertices.length;i+=9) {
  pos.push(...vertices.slice(i,i+3))
  const c = new T.Color().setRGB(...vertices.slice(i+6,i+9).map(x=>Math.min((x%1000)/220,1)),T.SRGBColorSpace)
  colors.push(c.r,c.g,c.b)
}
const geo = new T.BufferGeometry()
geo.setAttribute('position',new T.Float32BufferAttribute(pos,3))
geo.setAttribute('color',new T.Float32BufferAttribute(colors,3))
geo.computeVertexNormals()
const mesh = new T.Mesh(geo,new T.MeshStandardMaterial({vertexColors:true,side:T.DoubleSide}))
mesh.name='Spaltholz'
const data = await new GLTFExporter().parseAsync(mesh,{binary:true})
await writeFile(new URL('../godot/world/models/101.glb',import.meta.url), new Uint8Array(data))
