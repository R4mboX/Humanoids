import { execFileSync, spawn } from 'node:child_process'
import { randomBytes } from 'node:crypto'
import { once } from 'node:events'
import { mkdir, mkdtemp, writeFile } from 'node:fs/promises'
import { createServer } from 'node:net'
import { join } from 'node:path'
import { createInterface } from 'node:readline'

export const source = join(import.meta.dirname, '..')
export const sandbox = join(source, '../Temp/v04')

export async function freshWorld() {
  await mkdir(sandbox, { recursive: true })
  const dir = await mkdtemp(join(sandbox, 'local-'))
  const env = {
    PATH: process.env.PATH,
    TMPDIR: dir,
    DATA_DIR: dir,
    PASS_FILE: join(dir, 'access.argon2'),
  }
  const password = randomBytes(18).toString('base64url')
  const cli = (args, input) =>
    execFileSync(process.execPath, ['dist/server/cli.js', ...args], { cwd: source, env, input })
  cli(['access'], password)
  cli(['init', '13'])
  return { dir, env, password }
}

export async function launch({ env }) {
  const probe = createServer().listen(0, '127.0.0.1')
  await once(probe, 'listening')
  const port = probe.address().port
  const origin = 'http://127.0.0.1:' + port
  await new Promise((resolve) => probe.close(resolve))
  const child = spawn(process.execPath, ['dist/server/main.js'], {
    cwd: source,
    env: { ...env, PORT: String(port), GAME_ORIGIN: origin },
    stdio: ['ignore', 'pipe', 'inherit'],
  })
  const lines = createInterface({ input: child.stdout })
  const finished = once(child, 'exit')
  const stop = () => child.kill('SIGTERM')
  process.once('exit', stop)
  for await (const line of lines) {
    if (line.includes('Humanoids bereit ' + origin)) {
      return {
        origin,
        finished,
        stop: async () => {
          stop()
          await finished
        },
      }
    }
  }
  throw Error('Lokaler Spielserver konnte nicht starten.')
}

if (import.meta.main) {
  const fresh = await freshWorld()
  await writeFile(join(fresh.dir, 'access.txt'), fresh.password + '\n', { mode: 0o600 })
  const server = await launch(fresh)
  console.log(server.origin, '· lokaler Zugang unter', join(fresh.dir, 'access.txt'))
  process.once('SIGINT', server.stop)
  process.once('SIGTERM', server.stop)
  const [code] = await server.finished
  process.exitCode = code ?? 1
}
