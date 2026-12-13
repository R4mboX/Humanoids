import { cloudMap } from './clouds.js'
import * as T from 'three'
import { fractureMap } from './cracks.js'
export function palette() {
  return {
    grassReach: { value: 25 },
    tm: { value: 0 },
    day: { value: 1 },
    dusk: { value: 0 },
    fogTint: { value: new T.Color() },
    sun: { value: new T.Vector3() },
    climate: { value: 0 },
    late: { value: 0 },
    prev: { value: 0 },
    quality: { value: 1 },
    flow: { value: 1 },
    rain: { value: 0 },
    showers: { value: 0 },
    breeze: { value: new T.Vector2() },
    gustTime: { value: 0 },
    snow: { value: 0 },
    fogRange: { value: 55 },
    brightness: { value: 1 },
    wind: { value: 1 },
    lightning: { value: null as T.Texture | null },
    styleId: { value: 0 },
    phase: { value: 0 },
    lightA: { value: 0 },
    lightB: { value: 0 },
    pulse: { value: 0 },
    ion: { value: new T.Vector3() },
    strike: { value: new T.Vector2() },
    fronts: { value: new T.Vector4() },
    overcast: { value: 0 },
    damp: { value: 0 },
    drift: { value: new T.Vector2() },
    mistLevel: { value: 0 },
    fracture: { value: fractureMap() },
    damage: { value: new T.Vector4(0, 0, 0, 0) },
    clouds: { value: cloudMap() },
    cloudShear: { value: new T.Vector2() },
  }
}
const common = /* glsl */ `
uniform vec3 fogTint,sun;
uniform float tm,day,dusk,climate,late,prev,quality,flow,rain,snow,fogRange,brightness,wind,overcast,damp,mistLevel;
uniform vec2 strike,drift;
uniform vec4 fronts;

uniform sampler2D lightning;
uniform float styleId,phase,lightA,lightB,pulse;
uniform vec3 ion;
vec2 boltUV(vec2 p){return (p+vec2(1.25,.25))/vec2(2.5,1.25);}
float gauss(vec2 p){return exp(-dot(p,p));}
float spread(vec2 p,float a,float b){return gauss(p/vec2(a,b));}
float skyEnergy(vec2 p){
 if(styleId<.5)return lightA*(spread(p-vec2(-.106,.655),.29,.21)+.53*spread(p-vec2(.079,.05),.155,.109));
 if(styleId<1.5)return lightA*(.93*spread(p-vec2(-.026,.52),.47,.224)+.66*spread(p-vec2(-.61,.39),.304,.14)+.51*spread(p-vec2(.58,.42),.34,.19));
 return lightA*(.9*spread(p-vec2(-.37,.68),.236,.25)+.43*spread(p-vec2(-.128,.071),.128,.11))+lightB*(.98*spread(p-vec2(.36,.6),.21,.2)+.55*spread(p-vec2(.18,.059),.152,.129));
}
float front(vec2 p){
 if(styleId<.5)return smoothstep(-.07,.01,phase*9.2-(.77-p.y))*lightA;
 if(styleId<1.5)return smoothstep(-.14,.02,phase*4.8-length((p-vec2(-.04,.59))*vec2(.94,1.21)))*lightA;
 float b=step(0.,p.x);
 return smoothstep(-.07,.01,(phase-.116*b)*9.3-(.8-p.y))*mix(lightA,lightB,b);
}

vec3 discharge(vec3 d){
 if(pulse<.001)return vec3(0.);
 float face=dot(d.xz,strike);
 if(face<.04)return vec3(0.);
 vec2 q=vec2(dot(d.xz,vec2(-strike.y,strike.x)),d.y)/face;
 vec2 uv=boltUV(q);
 if(min(uv.x,uv.y)<0.||max(uv.x,uv.y)>1.)return vec3(0.);
 vec3 ch=texture2D(lightning,uv).rgb;
 float spark=front(q)*(1.-smoothstep(.59,.79,q.y));
 return ion*(skyEnergy(q)*.72+spark*(ch.b*.3+ch.g*.77))+vec3(1.,.992,1.)*spark*ch.r*1.72;
}

uniform sampler2D clouds;
uniform vec2 cloudShear,breeze;
uniform float showers,gustTime;
vec2 cloudUV(vec3 d){
 vec2 p=d.xz/max(.09,d.y+.13);
 p+=cloudShear*p.yx;
 // Three supplies the rendered eye position to both sky and reflected rays.
 // Keep time-dependent shear local so distant coordinates do not amplify it.
 p+=(cameraPosition.xz*.0015+drift*wind)/.128;
 return mat2(.137,.049,-.038,.106)*p+vec2(.421,.424);
}
float cover(vec4 layer){
 return layer.r*.87+layer.g*.13-.56+.19*overcast+.10*rain;
}
varying vec3 v;
float rand(vec2 p){
 vec3 p3=fract(vec3(p.xyx)*.1031);
 p3+=dot(p3,p3.yzx+33.33);
 return fract((p3.x+p3.y)*p3.z);
}
`
export function skyShader(uniforms: ReturnType<typeof palette>) {
  return new T.ShaderMaterial({
    depthWrite: false,
    side: T.BackSide,
    uniforms,
    vertexShader:
      'varying vec3 v;void main(){v=position;gl_Position=projectionMatrix*modelViewMatrix*vec4(v,1.);}',
    fragmentShader:
      common +
      /* glsl */ `
 void main(){
  vec3 d=normalize(v);
  float h=smoothstep(-.05,.57,d.y);
  vec3 dir=vec3(sun.x*mix(-.63,1.,day),abs(sun.y)*.71,sun.z);dir=normalize(dir);
  float s=length(d-dir);
  vec3 zenith=mix(vec3(.046,.065,.185),vec3(.17,.53,.91),day);
  vec3 c=mix(fogTint,mix(zenith,vec3(.46,.29,.62),dusk*.68),h);
  vec2 p=d.xz/max(.015,d.y+.13);
  if(day<.999){
  vec2 star=p*150.;
  float st=rand(floor(star));
  c+=smoothstep(.988,1.,st)*(1.-day)*h*step(length(fract(star)-.5),.17)*(.74+.26*sin(tm*1.6+st*815.));
  }
  c+=mix(vec3(.23,.36,.53),vec3(.54,.42,.18),day)*exp(-s*5.);
  float r=mix(.15,.077,day);
  c=mix(c,mix(vec3(.94,.97,1.),vec3(1.,.98,.8),day),1.-smoothstep(r,r+.006,s));
  if(d.y>.005){
  vec2 uv=cloudUV(d);
  vec4 layer=texture2D(clouds,uv);
  float density=cover(layer);
  vec2 grad=layer.ba-.5;
  if(quality>0.&&d.y>.14){
    vec4 billows=texture2D(clouds,uv*3.13+vec2(-.0014,.0005)*tm*wind);
    density+=(billows.r-.5)*.24*smoothstep(.14,.26,d.y);
    grad+=(billows.ba-.5)*.42*smoothstep(.14,.26,d.y);
  }
  float mist=smoothstep(-.07,.108,density);
  float cloudiness=(.28*mist+.72*smoothstep(-.014,.055,density))*smoothstep(.005,.21,d.y);
  float light=dot(grad,normalize(dir.xz+vec2(.001)));
  float shade=clamp(.93-2.8*density+.69*light+.14*d.y,0.,1.);
  vec3 top=mix(vec3(.38,.41,.62),vec3(1.,.992,.954),day);
  vec3 base=mix(vec3(.115,.145,.274),vec3(.67,.75,.88),day);
  vec3 cloudColor=mix(base,top,shade);
  cloudColor=mix(cloudColor,vec3(.99,.52,.33)*(.65+.45*shade),dusk*(.33+.46*shade));
  cloudColor+=vec3(.32,.23,.145)*exp(-s*3.)*shade;
  cloudColor*=1.-rain*.36;
  c=mix(c,cloudColor,cloudiness);
  }
  c=mix(c,vec3(.25,.33,.46)*(.4+day),rain*.53);
  c+=vec3(.32,.23,.145)*exp(-s*6.)*day;
  vec4 side=max(vec4(d.x,d.z,-d.x,-d.z),vec4(0.));
 float wall=dot(side*side,fronts);
 float curtain=exp(-abs(d.y-.13)*5.)*wall;
 if(curtain>.03&&quality>0.){
 float streak=texture2D(clouds,vec2(atan(d.x,d.z)*2.8+d.y*.12,tm*.016)+drift*wind).g;
 curtain*=.69+.66*streak;
 }
 c=mix(c,vec3(.31,.38,.51)*(.43+.49*day),min(.81,curtain*.78));
 c+=ion*pulse*.35*max(0.,wall-1.)*exp(-abs(d.y-.085)*11.);
 if(day>.1&&d.y>.0){
 float band=abs(dot(d,dir)+.74);
 float arch=day*damp*(1.-smoothstep(.03,.16,rain))*(1.-smoothstep(.01,.04,band))*(1.-smoothstep(.28,.65,dir.y));
 c+=arch*.26*(.5+.5*cos(vec3(0.,2.,4.)+110.*(dot(d,dir)+.74)));
 if(quality>0.&&overcast>.27&&overcast<.87){
 float beam=texture2D(clouds,vec2(atan(d.x-dir.x,d.z-dir.z)*.95,.36)+drift*wind).r;
 c+=vec3(.24,.18,.09)*day*smoothstep(.57,.84,beam)*exp(-s*2.7);
 }
 }
 c=mix(fogTint,c,smoothstep(-.05,.23,d.y));
 gl_FragColor=vec4((c+discharge(d))*brightness,1.);
 }`,
  })
}
export function terrainShader(uniforms: ReturnType<typeof palette>, liquid = false, cracks = false) {
  return new T.ShaderMaterial({
    uniforms,
    defines: { LIQUID: liquid, FRACTURE: cracks },
    transparent: liquid,
    depthWrite: true,
    forceSinglePass: liquid,
    side: liquid ? T.DoubleSide : T.FrontSide,
    vertexShader:
      common +
      /* glsl */ `
 attribute vec3 tint;
 attribute vec4 info;
 #ifdef LIQUID
 attribute vec4 currents;
 varying vec4 edgeFlow;
 #endif
 varying vec3 col,lit;
 varying vec4 attrs;
 void main(){
  v=position;vec3 p=position;

  vec3 n=vec3(0.);
  if(info.y<2.) n.x=info.y==0.?1.:-1.;
  else if(info.y<4.)n.y=info.y==2.?1.:-1.;
  else n.z=info.y==4.?1.:-1.;
  float shift=sin(position.x*.69+position.z+tm*2.7)*wind;
  #ifdef LIQUID
   edgeFlow=currents;
   p.y+=.018*shift;
  #endif
  vec3 l=vec3(.41,.44,.67)*(1.-day)+vec3(.75,.77,.85)*day;
  float sky=info.z;
  float sunlit=dot(n,sun);
  l+=max(0.,sunlit)*vec3(.38,.31,.16)*day*(1.-rain*.76)+max(0.,-sunlit)*vec3(.13,.21,.3)*(1.-day);
  if(info.w<0.&&quality>0.){
   float edge=mix(mod(-info.w,32.),floor(-info.w/32.),smoothstep(-.28,.28,sun.x))/31.;
   float angle=max(.02,sun.y);
   l*=1.-.37*day*smoothstep(angle-.06,angle+.15,edge);
  }
  l*=mix(.19,1.,sky);
  l+=dusk*vec3(.23,.05,-.055)*sky;
  lit=l;attrs=info;col=tint;
  gl_Position=projectionMatrix*viewMatrix*vec4(p,1.);
 }`,
    fragmentShader:
      common +
      /* glsl */ `
 varying vec3 col,lit;
 varying vec4 attrs;
 #ifdef LIQUID
 varying vec4 edgeFlow;
 // Each impact stays within one cell of its integer anchor including
 // jitter and maximum radius. Four surrounding anchors cover every pixel.
 float impacts(vec2 uv,float wet){
   vec2 base=floor(uv);
   float value=0.;
   for(int i=0;i<4;i++){
     vec2 cell=base+vec2(float(i%2),float(i/2));
     float phase=rand(cell+3.1)+tm*(1.55+.98*rand(cell.yx+7.4));
     vec2 seed=cell+floor(phase)*vec2(1.37,2.1);
     float strength=rand(seed+9.2);
     if(strength>wet*.78)continue;
     vec2 center=cell+.62*(vec2(rand(seed+13.),rand(seed+27.))-.5);
     float age=fract(phase);
     float radius=(.10+.084*rand(seed+41.))*sqrt(age);
     float delta=abs(length(uv-center)-radius);
     float stroke=.023+.012*strength;
     value+=smoothstep(0.,.07,age)*(1.-age)*(1.-smoothstep(.0,stroke,delta))*(.5+.5*rand(seed+19.));
   }
   return value;
 }
 #endif
 uniform vec4 damage;
 uniform sampler2D fracture;
 void main(){
  vec3 c=col;
  float b=floor(attrs.x+.5),f=floor(attrs.y+.5);
  vec2 uv=f<1.5?v.zy:f<3.5?v.xz:v.xy;
  vec2 px=floor(uv*12.);
  float grain=rand(px);
  float depth=distance(v,cameraPosition);
  if(depth>fogRange*1.06){
   gl_FragColor=vec4((fogTint)*brightness,1.);
   return;
  }
  float dark=1.-day;
  float opacity=1.;
  if(b==3.&&f!=2.&&fract(v.y)<.77+rand(vec2(px.x,3.))*.10)c=vec3(.56,.36,.26);
  vec4 weights=mix(vec4(equal(vec4(prev),vec4(0.,1.,2.,3.))),vec4(equal(vec4(climate),vec4(0.,1.,2.,3.))),late);
  if(b==3.&&c.g>c.r){
   c=mix(c,vec3(.95,.44+.14*grain,.12),weights.z*.52);
   c=mix(c,vec3(.58,.55,.43),weights.w*.72);
  }
  if(f==2.&&attrs.z>.85&&b!=5.&&attrs.w<=0.)c=mix(c,vec3(.93,.97,1.),snow*.94);
  c*=mix(1.,.925+grain*.16,1.-smoothstep(6.,33.,depth));
  c*=lit;
  if(b==1.)c+=vec3(.045,.044,.038)*lit*grain;
  if(b==3.&&f==2.){
    c+=vec3(.006,.035,.01)*day;
    float wave=sin(dot(v.xz,vec2(.55,.38))-gustTime*1.78);
    float field=sin(v.x*.82+v.z*.46)+sin(v.z*1.35-v.x*.57);
    c*=.98+.041*field+.032*wave*length(breeze)*(1.-snow);
  }
  #ifdef LIQUID
  if(b==5.){
   float farWater=smoothstep(.35,.8,depth/fogRange);
   float wave=sin(v.z*3.-v.x-flow*tm*.65);
   if(farWater<1.)wave+=(1.-farWater)*sin(v.z*11.+sin(v.x*1.6)*2.-flow*tm*2.35);
   vec3 d=normalize(v-cameraPosition);d.y=-d.y;
   if(pulse>.001)c+=.55*discharge(normalize(d+vec3(wave*.015,0.,0.)));
   float sh=pow(max(0.,dot(d,normalize(vec3(sun.x*mix(-.63,1.,day),abs(sun.y)*.71,sun.z)))),34.);
   if(quality>0.&&farWater<1.){
    float reflection=smoothstep(-.035,.068,cover(texture2D(clouds,cloudUV(d)+wave*.002)));
    c+=reflection*vec3(.125,.12,.105)*day*(1.-farWater);
   }
   float track=dark>0.?pow(max(0.,dot(normalize(d.xz),normalize(vec2(-sun.x*.63,sun.z)))),125.):0.;
   c+=vec3(.50,.57,.72)*track*dark*max(0.,.51+wave*.32)*smoothstep(.0,.24,abs(sun.y));

   c=mix(c,fogTint,.23+.1*wave)+vec3(.93,.89,.73)*(.055*step(1.75,wave)+sh*(.3+.21*wave));
   float reach=quality>0.?24.:15.;
   if(f==2.&&attrs.z>.95&&showers>.04&&depth<reach){
     vec2 uv=mat2(.93,.38,-.38,.93)*v.xz;
     float splash=impacts(uv*1.38,showers);
     if(quality>0.&&depth<12.) splash+=impacts(uv.yx*1.94+2.7,showers*.58)*(1.-smoothstep(7.,12.,depth));
     c+=vec3(.53,.59,.65)*splash*smoothstep(.04,.44,showers)*(1.-smoothstep(.36*reach,reach,depth));
   }
   opacity=f==2.?1.:.87;
   // Follow each lip and its downstream pool in local coordinates.
   if(farWater<1.&&any(notEqual(edgeFlow,vec4(0.)))){
    bool sheet=f!=2.;
    vec2 cell=fract(v.xz);
    vec4 gap=vec4(1.-cell.x,cell.x,1.-cell.y,cell.y);
    vec4 strength=(1.-gap)*abs(edgeFlow);
    float best=max(max(strength.x,strength.y),max(strength.z,strength.w));
    int edge=best==strength.x?0:best==strength.y?1:best==strength.z?2:3;
    bool pool=!sheet&&edgeFlow[edge]<0.;
    float across=sheet?(f<2.?v.z:v.x):(edge<2?v.z:v.x);
    float along=sheet?-v.y:(pool?gap[edge]:-gap[edge])-.87;
    float speed=tm*(sheet?2.12:.94);
    float a=along-speed;
    vec4 spray=texture2D(clouds,vec2(across*.22,a*.042));
    float ripple=sin(across*17.+3.*spray.g+a*1.6)+.52*sin(across*37.-a*2.7);
    float stripe=smoothstep(.48,.75,spray.r+.085*ripple);
    float foamNoise=quality>0.?texture2D(clouds,vec2(across*.72,a*.48)).r:spray.g;
    float froth=pool?1.-smoothstep(.20,.62,gap[edge]+.065*ripple+(foamNoise-.5)*.8):
      sheet?1.-smoothstep(.04,.31,edgeFlow.y+.08*ripple):0.;
    float shimmer=pool?.18*max(0.,sin(21.*a+ripple)):0.;
    vec3 pearl=mix(vec3(.52,.67,.91),vec3(.94,1.,1.),day);
    vec3 stream=mix(c,pearl,.08+.42*stripe+shimmer+.07*sin(8.*a+ripple));
    stream=mix(stream,pearl,clamp(froth*(.40+foamNoise*.93),0.,1.));
    float amount=sheet?edgeFlow.x:smoothstep(.0,.92,best);
    c=mix(c,stream,amount*(1.-farWater));
    opacity+=.22*amount;
   }
  }
  #endif

  if(b!=5.&&f==2.&&attrs.z>.85&&damp>0.)c=mix(c,c*.77+vec3(.065,.08,.105)*pow(1.-abs(normalize(v-cameraPosition).y),2.),damp*(1.-snow));
  if(quality>0.&&b!=5.&&attrs.z>.85){
   float shadow=sin(v.x*.18+v.z*.059+tm*.13*wind)+sin(v.z*.15+tm*.11*wind);
   c*=1.-smoothstep(.15,1.5,shadow)*.09*day;
  }
  #ifdef FRACTURE
  if(damage.w>0.){
   vec3 inside=v;
   float bias=mod(f,2.)<.5?-.012:.012;
   if(f<1.5)inside.x+=bias;else if(f<3.5)inside.y+=bias;else inside.z+=bias;
   if(all(equal(floor(inside),damage.xyz))){
    vec2 mark=texture2D(fracture,fract(uv)).rg;
    if(mark.g>.1&&mark.r<damage.w){
     c=mark.g>.7?c*.13+vec3(.025,.013,.028):c*1.17+vec3(.14,.11,.08);
     opacity=1.;
    }
   }
  }
  #endif
  float fog=smoothstep(.25,1.06,depth/fogRange);
  fog+=max(0.,.41-(v.y-cameraPosition.y+5.)*.066)*dark*smoothstep(5.,30.,depth)*(.8+.20*sin(v.x*.37+tm*.38*wind));
  c=mix(c,fogTint,clamp(fog,0.,1.));
  c+=ion*pulse*attrs.z*(.04+.27*smoothstep(-.4,.95,dot(normalize(v.xz-cameraPosition.xz+vec2(.001)),strike)));
 c=mix(c,fogTint,mistLevel*.4*smoothstep(3.,30.,depth));
 gl_FragColor=vec4(c*brightness,opacity);
 }`,
  })
}
