// Pointer lock delivers trusted events to the canvas. Dispatch menu events in
// CSS pixels so scaling, zoom, scrolling and native hit testing stay in sync.
export function menuCursor(open: () => boolean, cancel: () => void) {
  const pointer = document.createElement('div')
  pointer.id = 'game-pointer'
  pointer.innerHTML =
    '<svg width="26" height="32" viewBox="0 0 26 32"><path d="M2 2L22 17 13 18 18 28 13 30 8 20 2 26Z" fill="#ffefb6" stroke="#382d46" stroke-width="2"/></svg><span></span>'
  document.body.append(pointer)
  const tip = pointer.querySelector('span')!
  let x = innerWidth / 2,
    y = innerHeight / 2,
    down: Element | null = null,
    over: Element | null = null
  const active = () => !!document.pointerLockElement && open()
  function reset() {
    down = null
    cancel()
    over?.classList.remove('pointed')
    over?.dispatchEvent(new MouseEvent('mouseleave'))
    over = null
    pointer.hidden = true
  }
  function move() {
    if (!active()) return reset()
    x = Math.max(0, Math.min(innerWidth - 1, x))
    y = Math.max(0, Math.min(innerHeight - 1, y))
    const parent = document.querySelector('dialog[open]') || document.body
    if (pointer.parentElement !== parent) parent.append(pointer)
    pointer.hidden = false
    pointer.style.transform = 'translate(' + x + 'px,' + y + 'px)'
    const el = document.elementFromPoint(x, y)
    const target = el?.closest('input,button,[title],label') || el
    if (target !== over) {
      over?.classList.remove('pointed')
      over?.dispatchEvent(new MouseEvent('mouseleave'))
      over = target
      over?.classList.add('pointed')
      over?.dispatchEvent(new MouseEvent('mouseenter'))
    }
    tip.textContent = over?.getAttribute('title') || ''
    tip.style.left = x > innerWidth - 225 ? '-195px' : '23px'
    tip.style.top = y > innerHeight - 60 ? '-38px' : '20px'
    return el
  }
  function slide(el: HTMLInputElement) {
    const box = el.getBoundingClientRect()
    const t = (x - box.left - 7) / Math.max(1, box.width - 14)
    el.value = String(+el.min + t * (+el.max - +el.min))
    el.dispatchEvent(new Event('input', { bubbles: true }))
  }
  function mouse(e: MouseEvent) {
    if (!e.isTrusted || !active()) return
    if (e.type === 'mousemove') {
      x += e.movementX
      y += e.movementY
    }
    e.preventDefault()
    e.stopImmediatePropagation()
    const el = move()
    if (!el) return
    const target = el.closest('button,input,canvas') || el
    const opts = {
      bubbles: true,
      cancelable: true,
      clientX: x,
      clientY: y,
      buttons: e.buttons,
      button: e.button,
      shiftKey: e.shiftKey,
      ctrlKey: e.ctrlKey,
    }
    if (e instanceof WheelEvent) {
      if (el.dispatchEvent(new WheelEvent('wheel', { ...opts, deltaY: e.deltaY }))) {
        for (let box: Element | null = el; box; box = box.parentElement)
          if (box.scrollHeight > box.clientHeight && /auto|scroll/.test(getComputedStyle(box).overflowY)) {
            box.scrollTop += e.deltaY * (e.deltaMode === 1 ? 20 : 1)
            break
          }
      }
      move()
      return
    }
    if (e.type === 'click' || e.type === 'contextmenu') return
    if (e.type === 'mousedown' && (e.button === 0 || !down)) down = target
    if (down instanceof HTMLInputElement && down.type === 'range') {
      slide(down)
      if (e.type === 'mouseup') {
        down.dispatchEvent(new Event('change', { bubbles: true }))
        down = null
      }
      return
    }
    // After acquiring pointer lock mid-drag the initial press was native.
    // Forward moves and releases even when the virtual cursor is outside a canvas.
    const recipient = down instanceof HTMLCanvasElement ? down : el
    recipient.dispatchEvent(
      new PointerEvent(e.type.replace('mouse', 'pointer'), {
        ...opts,
        pointerType: 'mouse',
        isPrimary: true,
        movementX: e.movementX,
        movementY: e.movementY,
      }),
    )
    el.dispatchEvent(new MouseEvent(e.type, opts))
    if (e.type === 'mouseup' && !(e.buttons & 1)) {
      if (down === target && [0, 2].includes(e.button))
        el.dispatchEvent(new MouseEvent(e.button === 0 ? 'click' : 'contextmenu', opts))
      down = null
      move()
    }
  }
  for (const type of ['mousedown', 'mousemove', 'mouseup', 'click', 'contextmenu', 'wheel'])
    window.addEventListener(type, mouse as EventListener, { capture: true, passive: false })
  window.addEventListener('blur', reset)
  document.addEventListener('pointerlockchange', () => {
    reset()
    move()
  })
  window.addEventListener('resize', () => move())
  return () => {
    reset()
    move()
  }
}
