import { readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'

const version = process.argv[2]
if (!/^\d+\.\d+\.\d+$/.test(version)) throw Error('Aufruf: node next/set-version.mjs 0.4.1')
const source = join(import.meta.dirname, '..')
// Keep the legacy web distribution installable until the public switch.
for (const name of ['package.json', 'package-lock.json']) {
  const path = join(source, name)
  const pkg = JSON.parse(await readFile(path, 'utf8'))
  pkg.version = version
  if (name === 'package-lock.json') pkg.packages[''].version = version
  await writeFile(path, JSON.stringify(pkg, null, 2) + '\n')
}
await writeFile(join(source, 'VERSION'), version + '\n')
for (const name of ['Cargo.toml', 'Cargo.lock']) {
  const path = join(source, 'rust', name)
  const contents = await readFile(path, 'utf8')
  const field = /(^name = "humanoids"\nversion = ")\d+\.\d+\.\d+"/m
  if (!field.test(contents)) throw Error('Versionsfeld fehlt in ' + name)
  await writeFile(path, contents.replace(field, (_, start) => start + version + '"'))
}
