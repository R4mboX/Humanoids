export class Chat {
  private root = document.createElement('section')
  private log: HTMLElement
  private field: HTMLInputElement
  constructor(parent: HTMLElement) {
    this.root.id = 'chat'
    this.root.setAttribute('aria-label', 'Weltchat')
    this.root.innerHTML =
      '<div role="log" aria-live="polite" class="messages"></div>' +
      '<div class="compose"><div class="spread"><b>Weltchat</b><span>Tab oder Esc · Schließen</span></div>' +
      '<div class="row"><input aria-label="Nachricht an alle" placeholder="Nachricht an alle …" maxlength="240" autocomplete="off" spellcheck="false"><kbd>Enter ↵</kbd></div></div>'
    parent.append(this.root)
    this.log = this.root.querySelector('.messages')!
    this.field = this.root.querySelector('input')!
  }
  open() {
    this.root.classList.add('writing')
    this.field.focus({ preventScroll: true })
    this.log.scrollTop = this.log.scrollHeight
  }
  close() {
    const text = this.field.value.trim()
    this.field.blur()
    this.field.value = ''
    this.root.classList.remove('writing')
    this.log.scrollTop = this.log.scrollHeight
    return text
  }
  append(name: string, text: string, server = false) {
    const row = document.createElement('div')
    const who = document.createElement('strong')
    who.textContent = name
    if (server) row.className = 'announcement'
    row.append(who, document.createTextNode(text))
    const atBottom = this.log.scrollTop + this.log.clientHeight >= this.log.scrollHeight - 4
    this.log.append(row)
    if (this.log.childElementCount > 60) this.log.firstElementChild?.remove()
    if (atBottom || !this.root.classList.contains('writing')) this.log.scrollTop = this.log.scrollHeight
    setTimeout(() => row.classList.add('past'), 8000)
  }
}
