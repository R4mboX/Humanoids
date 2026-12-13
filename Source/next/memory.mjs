import { readFile, readdir } from 'node:fs/promises'

// The renderer's RSS high-water mark includes WASM and the JS heap, excludes the GPU process.
export async function rendererPeakKiB(cdp) {
  let peak = 0
  const { processInfo } = await cdp.send('SystemInfo.getProcessInfo')
  for (const { type, id } of processInfo) {
    if (type !== 'renderer') continue
    const status = await readFile('/proc/' + id + '/status', 'utf8').catch(() => '')
    peak = Math.max(peak, Number(status.match(/VmHWM:\s+(\d+)/)?.[1] || 0))
  }
  return peak
}

// Firefox doesn't expose CDP process IDs. Only consider content processes
// descended from this measurement, never other browser sessions on the host.
export async function firefoxPeakKiB(pid = process.pid) {
  const read = (file) => readFile('/proc/' + pid + '/' + file, 'utf8').catch(() => '')
  const threads = await readdir('/proc/' + pid + '/task').catch(() => [])
  const lists = await Promise.all(threads.map((tid) => read('task/' + tid + '/children')))
  const children = lists.join(' ').trim().split(/\s+/).filter(Boolean)
  const status = await read('status')
  const high = /^Name:\s+(Web Content|Isolated Web)/.test(status)
    ? Number(status.match(/VmHWM:\s+(\d+)/)?.[1] || 0)
    : 0
  return Math.max(high, ...(await Promise.all(children.map(firefoxPeakKiB))))
}
