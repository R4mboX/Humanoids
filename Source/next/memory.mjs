import { readFile } from 'node:fs/promises'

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
