import type { Mesh } from 'three'
import { axe, pick } from '../shared/forest.js'
import { shovel, sword } from '../shared/items.js'

// Grip centre (x,y,z) and pitch, yaw, roll in the first-person camera.
// Poses are local to the view, independent of the avatar's proportions.
type Pose = [number, number, number, number, number, number]
export type Hold = { scale: number; rest: Pose; lift: Pose; contact: Pose; follow: Pose }

// Model-space handle centre and orientation in the closed hand. The shovel's
// crossbar runs along X, the three straight grips along Y.
type Tool = {
  grip: number
  turn: number
  crossbar?: boolean
  duration: number
  windup: number
  contact: number
  follow: number
  view: Hold
}
export const tools: Partial<Record<number, Tool>> = {
  [axe]: {
    grip: 0.15,
    turn: Math.PI / 2,
    duration: 480,
    windup: 0.42,
    contact: 0.64,
    follow: 0.76,
    view: {
      scale: 0.61 * 1.25,
      rest: [0.54, -0.216, -1.05, -0.35, 0.59, -0.06],
      lift: [0.67, -0.086, -1.16, 0.325, 0.69, 0.19],
      contact: [0.285, -0.177, -1.24, -0.74, 0.34, -0.03],
      follow: [0.2, -0.26, -1.18, -1.05, 0.34, -0.14],
    },
  },
  [pick]: {
    grip: 0.15,
    turn: Math.PI / 2,
    duration: 520,
    windup: 0.435,
    contact: 0.65,
    follow: 0.76,
    view: {
      scale: 0.696,
      rest: [0.508, -0.228, -1.08, -0.39, 0.59, -0.072],
      lift: [0.63, -0.072, -1.33, 0.23, 0.785, 0.21],
      contact: [0.264, -0.142, -1.255, -0.7, 0.39, -0.052],
      follow: [0.215, -0.255, -1.16, -1.01, 0.36, -0.128],
    },
  },
  [shovel]: {
    grip: 0.925,
    turn: Math.PI / 2,
    crossbar: true,
    duration: 655,
    windup: 0.265,
    contact: 0.506,
    follow: 0.79,
    view: {
      scale: 0.84,
      rest: [0.438, -0.112, -0.952, -0.3, 1.283, -1.075],
      lift: [0.536, -0.052, -0.95, -0.167, 1.245, -1.1],
      contact: [0.407, -0.063, -1.18, -0.62, 1.295, -1.13],
      follow: [0.24, -0.09, -0.945, -0.16, 1.505, -0.69],
    },
  },
  [sword]: {
    grip: 0.14,
    turn: 1.6157963267948965,
    duration: 510,
    windup: 0.405,
    contact: 0.635,
    follow: 0.76,
    view: {
      scale: 0.725,
      rest: [0.518, -0.221, -1.07, -0.37, 0.5, 0.12],
      lift: [0.565, -0.144, -1.078, -0.21, 0.55, -0.178],
      contact: [0.334, -0.14, -1.209, -0.68, 0.37, 0.46],
      follow: [0.313, -0.114, -1.17, -0.729, 0.4, 0.674],
    },
  },
}

export function mountTool(mesh: Mesh, tool: Tool, scale: number) {
  mesh.scale.setScalar(scale)
  mesh.rotation.set(0, tool.turn, tool.crossbar ? Math.PI / 2 : 0, 'YXZ')
  mesh.position.set(0, -tool.grip * scale, 0).applyQuaternion(mesh.quaternion)
  return mesh
}

// Smooth weights between the four key poses, including the return to rest.
export function stroke(tool: Tool, t: number, force = 1) {
  const ease = (a: number, b: number) => {
    const x = Math.max(0, Math.min(1, (t - a) / (b - a)))
    return force * x * x * (3 - 2 * x)
  }
  const down = ease(tool.windup, tool.contact)
  const through = ease(tool.contact, tool.follow)
  return { lift: ease(0, tool.windup) - down, swing: down - through, follow: through - ease(tool.follow, 1) }
}
