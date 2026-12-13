export const hotkeys: Record<string, string> = {
  inv: 'KeyE',
  craft: 'KeyC',
  use: 'KeyF',
  drop: 'KeyQ',
  forward: 'KeyW',
  back: 'KeyS',
  left: 'KeyA',
  right: 'KeyD',
  jump: 'Space',
  run: 'ShiftLeft',
  sneak: 'ControlLeft',
  map: 'KeyM',
  skills: 'KeyK',
}
const reserved = ['Tab', 'Enter', 'NumpadEnter', 'Escape', 'F3']
export const allowedKey = (k: string) =>
  typeof k === 'string' &&
  /^[A-Za-z][A-Za-z0-9]{0,31}$/.test(k) &&
  !reserved.includes(k) &&
  !k.startsWith('Digit')
export function preferences(value: unknown) {
  const v = value && typeof value === 'object' ? (value as Record<string, unknown>) : {}
  function num(k: string, min: number, max: number, fallback: number) {
    const n = v[k]
    return typeof n === 'number' && Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : fallback
  }
  const settings = {
    resolution: num('resolution', 50, 100, 100),
    radius: Math.round(num('radius', 2, 6, 4)),
    fov: num('fov', 52, 100, 73),
    brightness: num('brightness', 0.75, 1.8, 1),
    sensitivity: num('sensitivity', 0.2, 3, 1),
    scale: num('scale', 0.7, 1.3, 1),
    volume: num('volume', 0, 1, 0),
    hints: v.hints !== false,
    motion: v.motion !== false,
    flashes: v.flashes !== false,
    grass: v.grass ? Math.round(num('grass', 5, 40, 0)) : 0,
    effects: num('effects', 0, 1, 1),
    ambient: num('ambient', 0, 1, 1),
    music: num('music', 0, 1, 0.65),
    keys: {} as Record<string, string>,
  }
  // Keep customized bindings when older settings have reused a new shortcut.
  const bindingsInUse = new Set<string>()
  const savedKeys = v.keys as Record<string, string> | undefined
  for (const action of Object.keys(hotkeys)) {
    const key = savedKeys?.[action]
    if (key && allowedKey(key) && !bindingsInUse.has(key)) {
      settings.keys[action] = key
      bindingsInUse.add(key)
    }
  }
  for (const [action, key] of Object.entries(hotkeys)) {
    if (settings.keys[action]) continue
    const replacement = bindingsInUse.has(key)
      ? Object.values(hotkeys).find((code) => !bindingsInUse.has(code))!
      : key
    settings.keys[action] = replacement
    bindingsInUse.add(replacement)
  }
  return settings
}
