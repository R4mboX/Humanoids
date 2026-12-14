import { build } from 'esbuild'
import { mkdir, copyFile, readFile, readdir, rm, writeFile } from 'node:fs/promises'
const gameVersion = (await readFile('VERSION', 'utf8')).trim()
await rm('dist', { recursive: true, force: true })
await mkdir('dist/web', { recursive: true })
await copyFile('VERSION', 'dist/VERSION')
for (const src of ['shared', 'server', 'client', 'admin']) {
  const browser = src === 'client' || src === 'admin'
  const outdir = 'dist/' + (src === 'client' ? 'web' : src)
  const entryPoints = (await readdir(src))
    .filter((f) => f.endsWith('.ts') && (!browser || ['app.ts', 'mesh-worker.ts', 'scene.ts'].includes(f)))
    .map((f) => src + '/' + f)
  if (entryPoints.length)
    await build({
      entryPoints,
      outdir,
      platform: browser ? 'browser' : 'node',
      format: 'esm',
      bundle: browser,
      splitting: browser,
      chunkNames: 'parts/[name]-[hash]',
      target: 'es2023',
      minify: browser,
      legalComments: 'linked',
    })
  if (browser) {
    for (const f of await readdir(src)) {
      if (f.endsWith('.html')) {
        const html = await readFile(src + '/' + f, 'utf8')
        await writeFile(outdir + '/' + f, html.replaceAll('{{GAME_VERSION}}', gameVersion))
      } else if (/\.(css|svg|webp|wav)$/.test(f)) await copyFile(src + '/' + f, outdir + '/' + f)
    }
  }
}
for (const asset of await readdir('godot/ui/items')) {
  if (asset.endsWith('.webp')) await copyFile('godot/ui/items/' + asset, 'dist/web/' + asset)
}
for (const asset of ['light.webp', 'night.webp', 'title.svg']) {
  await copyFile('godot/ui/art/' + asset, 'dist/web/' + asset)
}
for (const name of ['manrope', 'space-grotesk']) {
  const dir = 'node_modules/@fontsource-variable/' + name
  const f = (await readdir(dir + '/files')).find((f) => f.includes('-latin-wght-normal.woff2'))
  for (const out of ['web', 'admin']) {
    await mkdir('dist/' + out, { recursive: true })
    await copyFile(dir + '/files/' + f, 'dist/' + out + '/' + name + '.woff2')
    await copyFile(dir + '/LICENSE', 'dist/' + out + '/' + name + '-license.txt')
  }
}
await copyFile('node_modules/three/LICENSE', 'dist/web/three-license.txt')
for (const asset of ['tss.wav', 'plopp.wav']) {
  await copyFile('godot/audio/' + asset, 'dist/web/' + asset)
}
