import { type ServerResponse, type IncomingMessage } from 'node:http'
import { readFile } from 'node:fs/promises'
import { extname } from 'node:path'
import { ClientError } from './auth.js'
export function json(res: ServerResponse, x: unknown, status = 200) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  })
  res.end(JSON.stringify(x))
}
export async function read(req: IncomingMessage) {
  if (
    req.method !== 'POST' ||
    req.headers['content-type'] !== 'application/json' ||
    req.headers['x-r4'] !== '1'
  )
    throw new ClientError('Ungültige Anfrage.', 403)
  let size = 0
  const bufs: Buffer[] = []
  for await (const buf of req) {
    size += buf.length
    if (size > 4096) throw new ClientError('Anfrage zu groß.', 413)
    bufs.push(buf)
  }
  try {
    const data = JSON.parse(Buffer.concat(bufs).toString())
    if (data && typeof data === 'object' && !Array.isArray(data)) return data
  } catch {}
  throw new ClientError('Ungültige Daten.')
}
const types: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
  '.wav': 'audio/wav',
}
export async function serve(req: IncomingMessage, res: ServerResponse, site: 'admin' | 'web') {
  const path = (req.url || '/').split('?')[0]
  const file = path === '/' ? '/index.html' : path,
    ext = extname(file)
  if (
    ['GET', 'HEAD'].includes(req.method || '') &&
    /^\/(parts\/)?[A-Za-z0-9._-]+$/.test(file) &&
    types[ext]
  ) {
    const body = await readFile(new URL('../' + site + file, import.meta.url)).catch(() => null)
    if (body) {
      res.writeHead(200, {
        'Content-Type': types[ext],
        'X-Content-Type-Options': 'nosniff',
        'Content-Security-Policy':
          "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' blob: data:; connect-src 'self' wss: ws:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'",
        'Cache-Control': 'no-cache',
      })
      res.end(body)
      return
    }
  }
  json(res, { error: 'Unbekannter Pfad.' }, 404)
}
