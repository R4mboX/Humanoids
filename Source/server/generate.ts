import { parentPort, workerData } from 'node:worker_threads'
import { generate } from '../shared/world.js'
parentPort!.on('message', ([cx, cz]) => {
  const a = generate(workerData, cx, cz)
  parentPort!.postMessage(a, [a.buffer])
})
