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
    duration: 380,
    windup: 0.32,
    contact: 0.56,
    follow: 0.67,
    view: {
      scale: 0.61 * 1.25,
      rest: [0.54, -0.216, -1.05, -0.35, 0.59, -0.06],
      lift: [0.558, -0.157, -1.06, -0.032, 0.59, 0.085],
      contact: [0.289, -0.182, -1.24, -0.69, 0.32, -0.053],
      follow: [0.29, -0.201, -1.225, -0.75, 0.32, -0.03],
    },
  },
  [pick]: {
    grip: 0.15,
    turn: Math.PI / 2,
    duration: 420,
    windup: 0.35,
    contact: 0.61,
    follow: 0.7,
    view: {
      scale: 0.696,
      rest: [0.508, -0.228, -1.08, -0.39, 0.59, -0.072],
      lift: [0.47, -0.103, -1.105, -0.08, 0.482, 0.16],
      contact: [0.264, -0.142, -1.255, -0.634, 0.39, -0.052],
      follow: [0.276, -0.183, -1.24, -0.72, 0.398, -0.04],
    },
  },
  [shovel]: {
    grip: 0.925,
    turn: Math.PI / 2,
    crossbar: true,
    duration: 400,
    windup: 0.22,
    contact: 0.48,
    follow: 0.73,
    view: {
      scale: 0.84,
      rest: [0.565, -0.205, -1.046, 0.36, 0.45, -1.15],
      lift: [0.587, -0.146, -0.99, 0.27, 0.445, -1.05],
      contact: [0.395, -0.201, -1.21, 0.14, 0.315, -1.37],
      follow: [0.477, -0.156, -1.116, 0.395, 0.346, -1.47],
    },
  },
  [sword]: {
    grip: 0.14,
    turn: 0.045,
    duration: 330,
    windup: 0.21,
    contact: 0.47,
    follow: 0.66,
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
