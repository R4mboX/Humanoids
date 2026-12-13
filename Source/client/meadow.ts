import * as T from 'three'
import type { palette } from './shaders.js'

// One instanced tuft per root. Every level uses a prefix of the same
// blade order, so reducing the draw range never reshuffles the meadow.
const positions: number[] = []
for (let i = 0; i < 7; i++) positions.push(-1, 0, i, 1, 0, i, 0, 1, i)
const shape = new T.Float32BufferAttribute(positions, 3)

function meadowMaterial(uniforms: ReturnType<typeof palette>) {
  return new T.ShaderMaterial({
    uniforms,
    side: T.DoubleSide,
    vertexShader: `
   attribute vec4 root;
   attribute vec2 light;
   uniform float grassReach,gustTime,quality,day,dusk,brightness,snow,rain,pulse,fogRange,climate,prev,late;
   uniform vec3 fogTint,sun;
   uniform vec2 breeze;
   uniform vec4 damage;
   varying vec3 blade;
   float seasonal(float season){return season==2.?1.:season==3.?.65:0.;}
   void main(){
     float i=position.z, t=position.y;
     float dist=length(root.xyz-cameraPosition);
     float reach=grassReach;
     float detail=quality>0.?1.:.66;
     // Fade extra blades before changing batches, retaining the same roots.
     float count=4.+(quality>0.?3.:1.)*(1.-smoothstep(4.*detail,6.*detail,dist))
       -2.*smoothstep(10.*detail,13.*detail,dist);
     vec2 field=root.xz;
     float a=6.283*root.w+2.4*i;
     vec2 dir=vec2(-sin(a),cos(a));
     vec2 eye=normalize(cameraPosition.xz-field+vec2(.0001));
     vec2 side=vec2(-eye.y,eye.x)+vec2(dir.y,-dir.x)*.37;
     float r=fract(root.w*41.7+i*.618);
     float wave=sin(field.x*.82+field.y*.46)+sin(field.y*1.35-field.x*.57);
     float wild=.66*sin(field.x*.87-field.y*1.14)+.34*sin(field.x*.58+field.y*1.73);
     float shelf=(1.+.31*wild)*(.97+.10*wave);
     float height=(.38+.44*r+.08*root.w)*shelf*(1.-snow*.8);
     float width=(.020+.016*root.w)*(1.+1.7*smoothstep(3.,16.*detail,dist))*clamp(count-i,0.,1.);
     height*=1.-smoothstep(reach*.68,reach,dist);
     if(all(equal(floor(root.xyz-vec3(0.,.5,0.)),damage.xyz))) height*=.09;
     float gust=sin(dot(field,vec2(.55,.38))-gustTime*1.78)+
       .46*sin(dot(field,vec2(1.7,-1.23))-gustTime*3.1+root.w);
     float lean=.13+.47*r;
     vec3 base=root.xyz;
     base.xz=clamp(field+dir*(.033+.139*fract(17.2*root.w+i*.73)),floor(field)+.01,floor(field)+.99);
     vec3 p=base;
     p.xz+=height*t*(breeze*(.86+.44*gust)+dir*lean)+side*position.x*width;
     p.y+=height*t*(1.-.17*lean);
     vec3 color=mix(vec3(.18,.37,.11),vec3(.72,.86,.27),.51+.128*wave+.19*r);
     color=mix(color,vec3(.88,.58,.21),.55*mix(seasonal(prev),seasonal(climate),late));
     color=mix(color,vec3(.88,.94,1.),snow);
     float shade=mix(mod(light.y,32.),floor(light.y/32.),smoothstep(-.28,.28,sun.x))/31.;
     float angle=max(.02,sun.y);
     float occlusion=quality>0.&&shade>0.?1.-.37*day*smoothstep(angle-.06,angle+.15,shade):1.;
     float back=max(0.,dot(normalize(base-cameraPosition),sun));
     vec3 lit=mix(vec3(.37,.45,.67),vec3(.8,.81,.89)+max(0.,sun.y)*vec3(.4,.33,.15),day);
     lit+=vec3(.22,.06,-.05)*dusk+day*back*back*.19*t;
     color*=lit*light.x*occlusion*(.55+.67*t+.09*root.w)*(1.-.19*rain);
     color+=vec3(.09,.064,.008)*t*r*day*(1.-snow);
     blade=(mix(color,fogTint,smoothstep(.25,1.06,dist/fogRange))+pulse*.07)*brightness;
     gl_Position=projectionMatrix*viewMatrix*vec4(p,1.);
   }`,
    fragmentShader: `
     varying vec3 blade;
     void main(){gl_FragColor=vec4(blade,1.);}
   `,
  })
}

// Only upload roots in front of the camera. The margins allow small head
// movements between updates. No per-blade animation runs on the CPU.
function batch(capacity: number, count: number, material: T.ShaderMaterial) {
  const g = new T.InstancedBufferGeometry()
  const roots = new T.InstancedInterleavedBuffer(new Float32Array(capacity * 6), 6)
  roots.setUsage(T.DynamicDrawUsage)
  g.setAttribute('position', shape)
  g.setAttribute('root', new T.InterleavedBufferAttribute(roots, 4, 0))
  g.setAttribute('light', new T.InterleavedBufferAttribute(roots, 2, 4))
  g.setDrawRange(0, count * 3)
  g.instanceCount = 0
  const mesh = new T.Mesh(g, material)
  mesh.frustumCulled = false
  mesh.renderOrder = 2
  return { mesh, roots, g }
}
export class Meadow {
  private last = new T.Vector3()
  private look = new T.Vector3()
  private dir = new T.Vector3()
  private projection = new T.Matrix4()
  private frustum = new T.Frustum()
  private batches
  dirty = true
  constructor(scene: T.Scene, uniforms: ReturnType<typeof palette>) {
    const mat = meadowMaterial(uniforms)
    this.batches = [batch(5000, 7, mat), batch(12500, 4, mat), batch(126000, 2, mat)]
    for (const b of this.batches) scene.add(b.mesh)
  }
  update(
    camera: T.PerspectiveCamera,
    chunks: Map<string, { grass?: Float32Array }>,
    high: boolean,
    reach = high ? 25 : 15,
  ) {
    const eye = camera.position
    camera.getWorldDirection(this.dir)
    if (!this.dirty && this.last.distanceToSquared(eye) < 0.16 && this.look.dot(this.dir) > 0.997) return
    this.last.copy(eye)
    this.look.copy(this.dir)
    this.dirty = false
    this.frustum.setFromProjectionMatrix(
      this.projection.multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse),
    )
    const detail = high ? 1 : 0.66
    for (const b of this.batches) b.g.instanceCount = 0
    this.batches[0].g.setDrawRange(0, high ? 21 : 15)
    for (const [k, c] of chunks) {
      const a = c.grass
      if (!a?.length) continue
      const [cx, cz] = k.split(',').map(Number)
      if ((cx * 16 + 8 - eye.x) ** 2 + (cz * 16 + 8 - eye.z) ** 2 > (reach + 12) ** 2) continue
      for (let i = 0; i < a.length; i += 6) {
        const x = a[i],
          y = a[i + 1],
          z = a[i + 2]
        const d2 = (x - eye.x) ** 2 + (y - eye.y) ** 2 + (z - eye.z) ** 2
        if (d2 > (reach + 0.5) ** 2) continue
        const d = Math.sqrt(d2)
        const pad = 1.15 + 0.09 * d
        let visible = true
        for (let j = 0; j < 6; j++) {
          const plane = this.frustum.planes[j],
            n = plane.normal
          if (n.x * x + n.y * y + n.z * z + plane.constant < -pad) {
            visible = false
            break
          }
        }
        if (!visible) continue
        const b = this.batches[d < 6 * detail ? 0 : d < 13 * detail ? 1 : 2]
        if (b.g.instanceCount >= b.roots.count) continue
        const at = b.g.instanceCount++ * 6
        for (let j = 0; j < 6; j++) b.roots.array[at + j] = a[i + j]
      }
    }
    for (const { mesh, roots, g } of this.batches) {
      mesh.visible = g.instanceCount > 0
      if (!mesh.visible) continue
      roots.clearUpdateRanges()
      roots.addUpdateRange(0, 6 * g.instanceCount)
      roots.needsUpdate = true
    }
  }
}
