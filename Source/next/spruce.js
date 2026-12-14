const TAU=Math.PI*2, sin=Math.sin,cos=Math.cos, pow=Math.pow
function rand(seed){
 return (a=0,b=1)=>{seed=seed*16807%2147483647;return a+(b-a)*seed/2147483647}
}
const clamp=(t,l=0,h=1)=>Math.max(l,Math.min(h,t)), mix=(a,b,t)=>a+(b-a)*t
const add=(a,b)=>a.map((v,i)=>v+b[i]),mul=(a,n)=>a.map(v=>v*n),sub=(a,b)=>a.map((v,i)=>v-b[i])
const lerp=(a,b,t)=>a.map((v,i)=>mix(v,b[i],t)), unit=a=>mul(a,1/(Math.hypot(...a)||1))
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
const vec=(a,l=1,y=0)=>[cos(a)*l,y,sin(a)*l], up=[0,1,0]
function canvas(w,h=w){let c=document.createElement('canvas');c.width=w;c.height=h;return c}
function atlas(needle){
 const c=canvas(512),ctx=c.getContext('2d'),r=rand(needle?8747:352991)
 const gray=x=>'rgb('+[x,x,x].join(',')+')'
 function line(x,y,a,b,w,col){ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(a,b);ctx.strokeStyle=col;ctx.lineWidth=w;ctx.stroke()}
 if(needle){
  function shoot(x,y,ang,len,w,tone){
   let dx=sin(ang),dy=-cos(ang)
   line(x,y,x+dx*len,y+dy*len,w*1.6,gray(.58*tone))
   for(let j=0;j<len*.97;j+=2.32){
    for(let k of [-1,1]){
     let t=j/len,px=x+dx*j,py=y+dy*j
     let a=ang+k*r(.17,1.31)*(1-t*.65),l=w*r(2,5)*(1-t*.35)
     line(px,py,px+sin(a)*l,py-cos(a)*l,w*r(.45,.94),gray(tone*r(.68,1.2)*(.91+.21*t)))
    }
   }
  }
  ctx.lineCap='round'
  for(let i=0;i<21;i++){
   let t=i/21,y=485-413*t,x=255+sin(t*6)*4,k=i%2?1:-1
   let length=r(138,259)*(.51+.57*sin((.12+.87*t)*Math.PI))*(1-.59*t)
   if(i<3)length*=.64
   let a=k*r(.63,1.35)*(1-.32*t),dx=sin(a),dy=-cos(a),tone=r(153,219)*(1+.12*t)
   shoot(x,y,a,length,5,tone)
   for(let j=1;j<=5;j++){
    let p=j/7
    shoot(x+dx*length*p,y+dy*length*p,a+(j%2?1:-1)*r(.4,.96),length*(1-p*.65)*r(.28,.5),r(3.1,4.6),tone*r(.95,1.18))
   }
  }
  shoot(256,504,0,480,5.6,204)
  for(let i=0;i<16;i++)shoot(r(243,267),r(115,462),r(-.6,.6),r(35,90),4,r(180,235))
 }else{
  ctx.fillStyle='#aa9590';ctx.fillRect(0,0,512,512)
  for(let k=0;k<3300;k++){
   let x=r(-24,512),y=r(-55,512),w=r(3,16),h=r(6,53),v=r(97,219)
   ctx.fillStyle='rgba('+[v,v*r(.89,1),v*r(.84,1),r(.3,.83)].join(',')+')'
   ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x+w*.6,y-r(0,8));ctx.lineTo(x+w,y+h*.45);ctx.lineTo(x+w*.73,y+h);ctx.lineTo(x+w*.1,y+h*.71);ctx.fill()
   line(x+w*.1,y+h*.7,x+r(-2,3),y,1.4,'#35252563')
   if(r()<.37)line(x+w*.65,y+1,x+w*.84,y+h*.43,1,'#ffecb959')
  }
  for(let i=0;i<410;i++){
   let x=r(0,512),y=r(0,512)
   for(let j=0;j<r(2,9);j++){
    let nx=x+r(-4,4),ny=y+r(3,14);line(x,y,nx,ny,r(.5,2.4),'#20111289');x=nx;y=ny
   }
  }
  for(let i=0;i<28000;i++)ctx.fillRect(r(0,512),r(0,512),1,1)
 }
 return c
}
export const textures=[atlas(false),atlas(true)]
const specs=[
 {name:'Wiesenfichte',seed:314,H:13.6,R:4.22,F:2.78,n:14,m:6,base:.34,shade:[18,51,43],sun:[111,143,54],tip:[179,195,77]},
 {name:'Waldfichte',seed:8753,H:16.5,R:3.26,F:4.83,n:14,m:5,base:.31,shade:[18,51,50],sun:[81,144,82],tip:[155,195,82]},
 {name:'Bergfichte',seed:577,H:10.8,R:4.05,F:1.81,n:11,m:7,base:.39,shade:[22,52,58],sun:[81,144,111],tip:[165,199,122]}
]
function grow(id){
 const spec=specs[id],{H,R,F,n,m,base,shade,sun,tip}=spec
 const r=rand(spec.seed),batches=[0,1].map(()=>({p:[],i:[]}))
 const push=(b,p,u,v,c)=>b.p.push(...p,u,v,...c.map(x=>clamp(x,0,255)/255))
 const quad=(b,a,x,y,z)=>b.i.push(a,x,y,a,y,z)
 function stem(points,radii,N,tint,repeat=1){
  const b=batches[0],phase=r(0,TAU)
  let right,len=0
  for(let i=0;i<points.length;i++){
   let o=b.p.length/8
   const dir=unit(sub(points[Math.min(i+1,points.length-1)],points[Math.max(0,i-1)]))
   if(i)len+=Math.hypot(...sub(points[i],points[i-1]))
   right=unit(cross(dir,right?cross(right,dir):Math.abs(dir[1])>.8?[1,0,0]:up))
   const tangent=cross(dir,right)
   for(let j=0;j<=N;j++){
    let a=TAU*j/N+phase,normal=add(mul(right,cos(a)),mul(tangent,sin(a)))
    const p=add(points[i],mul(normal,radii[i]*(1+.076*cos(5*a+i*.25))))
    let sunlit=clamp(-normal[0]*.78+normal[2]*.49+normal[1]*.47)
    let color=mul(tint,.66+.54*sunlit)
    if(p[1]<.37)color=lerp(color,[80,91,36],clamp(.65-p[1]*1.8))
    push(b,p,j/N*repeat,len*.65,color)
    if(i&&j<N)quad(b,o+j-N-1,o+j-N,o+j+1,o+j)
   }
  }
 }
 const trunk=y=>{let t=y/H;return [.095*sin(7*t)*t+(id===2?-.075:.23)*t*t,y,.21*sin(t*5)*t]}
 const wood=[153,131,109],dark=[100,78,64]
 const heights=[-.15,.09,.38,.72,...Array.from({length:15},(_,j)=>1+(H-1.25)*j/14)]
 stem(heights.map(trunk),heights.map((y,i)=>base*([1.68,1.43,1.14,1.03][i]||pow(1-y/H,.79))),12,wood,2)
 for(let j=0;j<9;j++){
  const a=TAU*j/9+r(-.17,.17)
  stem([[.12,r(.37,.74)],[.42,.235],[.73,.09],[r(.9,1.45),-.072]].map(([l,y])=>vec(a+r(-.12,.12),l*base/.34,y)),[.182,.16,.098,.021],6,wood)
 }
 function card(p,d,w,tilt,c0,c1){
  let b=batches[1],o=b.p.length/8,axis=unit(d),a=unit(cross(axis,up))
  if(Math.abs(axis[1])>.999)a=[1,0,0]
  let across=mul(add(mul(a,cos(tilt)),mul(cross(a,axis),sin(tilt))),w*.5)
  let end=add(p,d)
  push(b,sub(p,across),0,1,c0);push(b,add(p,across),1,1,c0)
  push(b,add(end,across),1,0,c1);push(b,sub(end,across),0,0,c1)
  quad(b,o,o+1,o+2,o+3)
 }
 function cone(p){
  let a=r(0,TAU),l=r(.19,.28),end=add(p,vec(a,.045,-l))
  stem([p,lerp(p,end,.19),lerp(p,end,.54),lerp(p,end,.81),end],[.016,.056,.059,.046,.006],5,[187,136,68],2)
 }
 for(let j=0;j<(id===1?10:4);j++){
  let a=j*2.39,y=F-r(.25,(F-.89)),l=r(.38,id===1?1.52:.78)
  let p=trunk(y),q=add(p,vec(a,l*.7,r(-.23,.12)))
  stem([p,q,add(q,vec(a,l*.3,.12))],[.067,.03,.008],5,dark)
 }
 let rot=r(0,TAU)
 for(let layer=0;layer<n;layer++){
  rot+=r(1.7,2.6)
  let f=layer/n,y=mix(F,H-1.08,f),k=m+(layer%3===0?1:0)-(f>.75?1:0)
  let radius=(R-.16)*pow(1-f,id===0?.683:id===1?.59:.88)*(1-(id===0?.146:.09)*cos(layer*2.7))+.13
  for(let j=0;j<k;j++){
   let a=rot+(j+r(-.15,.15))*TAU/k
   let len=radius*r(.79,1.144)
   let h=y+r(-.24,.24),p=trunk(h),sag=(id===0?.175:id===1?.24:.115)*len*r(.5,1.3)
   let rise=len*r(.09,.22)+f*.46+.126+(id===0?.24:0),sweep=r(-.24,.24)
   if(id===1&&layer<3)rise*=.57
   const path=t=>add(p,vec(a+sweep*t,t*len,-sag*sin(t*2.39)+rise*t**2.65))
   const color=t=>{
    let exposure=clamp(.19+.58*t+.23*f+.15*sin(a*2.31+layer)+.12*sin(2.4*layer)+r(-.08,.08))
    return mul(lerp(shade,sun,exposure),.88+.12*t)
   }
   let rad=(.022+.013*len)*r(.84,1.15)
   stem([p,path(.41),path(.77),path(.889)],[rad,rad*.66,rad*.26,.006],4,mul(dark,1+f*.42))
   let steps=Math.ceil(len*(id===2?1-.19*cos(a):1)*1.35)+1
   for(let u=0;u<steps;u++){
    let t=.135+.735*u/steps, here=path(t),dir=a+sweep*t
    let l=(.445+.19*len)*(1.12-.41*t)*r(.86,1.11)
    let c=color(t)
    for(let side of [-1,1]){
     let angle=dir+side*r(.56,1.19),d=r(.83,1.21)*l
     let drop=(id===0?.79:id===1?.84:.54)*r(.56,1.45)*(1-.53*t)
     let delta=vec(angle,d*(1-.43*drop),d*(-drop+.6*t*t+.36*f))
     const surf=mul(lerp(c,tip,t*r(.04,.26)),r(.85,1.2))
     card(here,delta,l*r(.76,1.25),side*r(.35,1.26),mul(c,.62),surf)
     if(t<.68||id===0){
      const on=add(here,mul(delta,.32))
      const trail=vec(angle+r(-.42,.42),d*r(.1,.47),-d*r(.5,1.15)*(1.19-.38*f)*(id===2?.71:id===0?1.04:1))
      card(on,trail,l*r(.48,.84),r(-1,1),mul(c,.75),mul(surf,r(.57,.98)))
     }
    }
    const mid=sub(path(Math.min(1,t+.28)),here)
    let top=add(mid,vec(dir,.12,r(.06,.24)))
    card(here,top,l*r(1,1.42),r(-.38,.38),mul(c,.79),mul(c,1.35))
    if(u===steps-2&&f>.3&&r()<.32)cone(here)
   }
   let last=path(.73),end=sub(path(1.03),last),c=color(.86)
   for(let b of [-1,0,1])card(last,end,Math.max(.32,Math.hypot(...end)*.63),b*1.06,mul(c,.7),lerp(c,tip,r(.15,.43)))
  }
 }
 for(let t=0;t<3;t++){
  let p=trunk(H-1.48+t*.44)
  for(let j=0;j<7;j++){
   let a=TAU*j/7+t
   card(p,vec(a,r(.38,.72)*(1-t*.35),r(.28,.66)),r(.29,.52),r(-1.3,1.3),lerp(shade,sun,.48),lerp(sun,tip,r(.22,.72)))
  }
 }
 for(let j=0;j<4;j++)card(trunk(H-.81),vec(j*1.57,.091,.89),.37,j*.63,sun,tip)
 return batches
}
export const models=specs.map((_,i)=>grow(i))
