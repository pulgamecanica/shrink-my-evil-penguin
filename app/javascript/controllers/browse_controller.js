import { Controller } from "@hotwired/stimulus"

const visit = (url) => window.Turbo.visit(url)

const KEY = "smep:selection"

export default class extends Controller {
  static targets = ["row", "tray", "count", "total", "ids", "replace"]
  static values = { parentUrl: String }

  connect() {
    this.cursor = 0
    this.onKey = this.key.bind(this)
    this.onMorph = () => this.render()
    document.addEventListener("keydown", this.onKey)
    document.addEventListener("turbo:morph", this.onMorph)
    this.render()
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
    document.removeEventListener("turbo:morph", this.onMorph)
  }

  key(event) {
    if (event.target.closest("input:not([type=checkbox]), textarea, select") || event.metaKey || event.ctrlKey || event.altKey) return
    const row = this.rowTargets[this.cursor]
    const actions = {
      ArrowDown: () => this.move(1), j: () => this.move(1),
      ArrowUp: () => this.move(-1), k: () => this.move(-1),
      " ": () => row && this.toggle(row),
      Enter: () => row?.dataset.href && visit(row.dataset.href),
      ArrowRight: () => row?.dataset.href && visit(row.dataset.href), l: () => row?.dataset.href && visit(row.dataset.href),
      Backspace: () => visit(this.parentUrlValue), ArrowLeft: () => visit(this.parentUrlValue), h: () => visit(this.parentUrlValue),
      Escape: () => this.clear(),
      r: () => row?.dataset.replaceHref && visit(row.dataset.replaceHref),
      p: () => Object.keys(this.selection).length && this.idsTarget.form.requestSubmit()
    }
    if (!actions[event.key]) return
    event.preventDefault()
    actions[event.key]()
  }

  move(step) {
    this.cursor = Math.min(Math.max(this.cursor + step, 0), this.rowTargets.length - 1)
    this.render()
    this.rowTargets[this.cursor]?.scrollIntoView({ block: "nearest" })
  }

  toggleRow(event) {
    const row = event.target.closest("tr")
    this.cursor = this.rowTargets.indexOf(row)
    this.toggle(row)
  }

  toggle(row) {
    const selection = this.selection
    const entries = JSON.parse(row.dataset.entries)
    const all = entries.every(([id]) => id in selection)
    entries.forEach(([id, size]) => (all ? delete selection[id] : (selection[id] = size)))
    this.selection = selection
  }

  fillSelection() {
    this.idsTarget.value = Object.keys(this.selection).join(",")
  }

  clear() {
    this.selection = {}
  }

  get selection() {
    return JSON.parse(localStorage.getItem(KEY) || "{}")
  }

  set selection(value) {
    localStorage.setItem(KEY, JSON.stringify(value))
    this.render()
  }

  render() {
    const selection = this.selection
    this.rowTargets.forEach((row, i) => {
      const ids = JSON.parse(row.dataset.entries).map(([id]) => id)
      const picked = ids.filter((id) => id in selection).length
      const box = row.querySelector("input[type=checkbox]")
      box.checked = picked > 0 && picked === ids.length
      box.indeterminate = picked > 0 && picked < ids.length
      row.classList.toggle("bg-base-300", i === this.cursor)
    })
    const sizes = Object.values(selection)
    this.trayTarget.hidden = sizes.length === 0
    this.countTarget.textContent = `${sizes.length} file${sizes.length === 1 ? "" : "s"}`
    this.totalTarget.textContent = humanSize(sizes.reduce((sum, size) => sum + size, 0))
    const ids = Object.keys(selection)
    const one = ids.length === 1
    this.replaceTarget.classList.toggle("btn-disabled", !one)
    this.replaceTarget.title = one ? "Replace it with a file you downloaded" : "Select exactly one file to replace"
    if (one) this.replaceTarget.href = `${this.replaceTarget.dataset.url}?media_file_id=${ids[0]}`
    else this.replaceTarget.removeAttribute("href")
  }
}

function humanSize(bytes) {
  const units = ["B", "KB", "MB", "GB", "TB"]
  let i = 0
  while (bytes >= 1000 && i < units.length - 1) { bytes /= 1000; i++ }
  return `${bytes.toFixed(i > 2 ? 1 : 0)} ${units[i]}`
}
