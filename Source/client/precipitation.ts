import * as T from 'three'
import { hash } from '../shared/world.js'

// One camera-facing quad per drop. Clip in world space before uploading.
export class Precipitation {
  private geo = new T.InstancedBufferGeometry()
  private points = new T.InstancedBufferAttribute(new Float32Array(1250 * 4), 4).setUsage(T.DynamicDrawUsage)
  readonly material = new T.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    uniforms: { gold: { value: false }, snow: { value: false }, drift: { value: new T.Vector2() } },
    vertexShader: `
      attribute vec4 drop;
      uniform bool gold;uniform bool snow;
      uniform vec2 drift;
      varying vec2 coord;
      varying float strength;
      void main(){
        vec4 p=viewMatrix*vec4(drop.xyz,1.);
        vec3 axis=mat3(viewMatrix)*vec3(-drift.x,1.,-drift.y);
        vec2 up=normalize(axis.xy+vec2(.0001));
        vec2 right=vec2(up.y,-up.x);
        float size=.72+.56*drop.w;
        coord=position.xy;
        strength=smoothstep(.35,2.,-p.z)*(1.-smoothstep(8.,12.,-p.z));
        if(snow) p.xy+=coord*.043*size;
        else {
          p.xy+=up*coord.y*(.065+.12*length(axis.xy))*size;
          p.xy+=right*coord.x*max(.007,-p.z*.00175);
          strength*=.52+.42*drop.w;
        }
        gl_Position=projectionMatrix*p;
      }`,
    fragmentShader: `
      uniform bool gold;uniform bool snow;
      varying vec2 coord;
      varying float strength;
      void main(){
        float opacity=snow ? 1.-smoothstep(.35,1.,length(coord)):
          (1.-smoothstep(.0,1.,abs(coord.x)))*(1.-smoothstep(.25,1.,abs(coord.y)));
        gl_FragColor=vec4(gold?vec3(1.,.84,.43):vec3(.86,.92,1.),opacity*strength*.72);
      }`,
  })
  mesh = new T.Mesh(this.geo, this.material)
  constructor() {
    const quad = new T.PlaneGeometry(2, 2)
    this.geo.setAttribute('position', quad.getAttribute('position'))
    this.geo.setIndex(quad.index)
    this.geo.setAttribute('drop', this.points)
    this.mesh.frustumCulled = false
  }
  update(
    x: number,
    y: number,
    z: number,
    t: number,
    amount: number,
    snow: boolean,
    wind: T.Vector2,
    high: boolean,
    covered: (x: number, y: number, z: number) => boolean,
  ) {
    this.mesh.visible = amount > 0.055
    if (!this.mesh.visible) return
    const n = Math.floor((high ? 1250 : 450) * amount)
    const drift = this.material.uniforms.drift.value.copy(wind).multiplyScalar(snow ? 0.4 : 0.24)
    this.material.uniforms.snow.value = snow
    const wrap = (v: number, origin: number) => v - 24 * Math.floor((v - origin + 12) / 24)
    let count = 0
    for (let i = 0; i < n; i++) {
      const size = hash(i, 3, 7)
      const h = hash(i, 3, 3) * 16 + t * (snow ? 1.55 : 14) * (0.86 + 0.28 * size)
      const py = y + 12 - ((h + y + 16) % 16)
      const px = wrap(hash(i, 1, 1) * 24 + drift.x * (12 + y - py), x)
      const pz = wrap(hash(i, 2, 2) * 24 + drift.y * (12 + y - py), z)
      if (!covered(px, py - 0.2, pz)) this.points.setXYZW(count++, px, py, pz, size)
    }
    this.geo.instanceCount = count
    this.points.needsUpdate = true
  }
}
