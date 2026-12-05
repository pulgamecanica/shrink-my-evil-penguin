import { Controller } from "@hotwired/stimulus"

const STILL = 2000

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])

export default class extends Controller {
  static values = { docsUrl: String }
  static targets = ["data", "bubble", "template", "dialog", "content", "full"]

  connect() {
    this.tips = JSON.parse(this.dataTarget.textContent)
    this.move = this.move.bind(this)
    this.focus = this.focus.bind(this)
    this.out = this.out.bind(this)
    document.addEventListener("mousemove", this.move)
    document.addEventListener("mouseout", this.out)
    document.addEventListener("focusin", this.focus)
    document.addEventListener("focusout", this.out)
  }

  disconnect() {
    document.removeEventListener("mousemove", this.move)
    document.removeEventListener("mouseout", this.out)
    document.removeEventListener("focusin", this.focus)
    document.removeEventListener("focusout", this.out)
  }

  lookup(key) { return key.split(".").reduce((node, part) => node?.[part], this.tips) }

  // Only after the pointer has rested for STILL ms: every movement restarts the wait.
  move(event) {
    clearTimeout(this.showTimer)
    if (this.bubbleTarget.contains(event.target)) return clearTimeout(this.hideTimer)
    const el = event.target.closest?.("[data-tip]")
    if (!el || el === this.anchor) return
    this.showTimer = setTimeout(() => this.show(el), STILL)
  }

  focus(event) {
    const el = event.target.closest?.("[data-tip]")
    clearTimeout(this.showTimer)
    if (el && event.target.matches(":focus-visible")) this.showTimer = setTimeout(() => this.show(el), 300)
  }

  out(event) {
    const to = event.relatedTarget
    if (to && (this.bubbleTarget.contains(to) || (this.anchor && this.anchor.contains(to)))) return
    if (to?.closest?.("[data-tip]") && to.closest("[data-tip]") !== this.anchor) return
    clearTimeout(this.showTimer)
    this.hideTimer = setTimeout(() => this.hide(), 250)
  }

  show(el) {
    const tip = this.lookup(el.dataset.tip)
    if (!tip || document.querySelector("dialog[open]")) return
    this.anchor = el
    const bubble = this.bubbleTarget
    bubble.innerHTML = `<div class="flex items-center gap-2"><strong class="grow">${esc(tip.title)}</strong>${tip.key ? `<kbd class="kbd kbd-xs">${esc(tip.key)}</kbd>` : ""}</div>
      <p class="text-sm opacity-90">${esc(tip.body)}</p>
      ${tip.doc ? `<button type="button" class="link link-primary text-sm self-start" data-doc="${esc(tip.doc)}" data-action="tip#docs">More in the docs →</button>` : ""}`
    bubble.hidden = false
    const r = el.getBoundingClientRect()
    const left = Math.max(8, Math.min(r.left, window.innerWidth - bubble.offsetWidth - 8))
    const below = r.bottom + 8 + bubble.offsetHeight < window.innerHeight
    bubble.style.left = `${left}px`
    bubble.style.top = `${below ? r.bottom + 8 : Math.max(8, r.top - bubble.offsetHeight - 8)}px`
  }

  hide() {
    this.bubbleTarget.hidden = true
    this.anchor = null
  }

  keep() { clearTimeout(this.hideTimer) }

  async docs(event) {
    const [page, anchor] = event.currentTarget.dataset.doc.split("#")
    const url = this.docsUrlValue.replace("__PAGE__", page)
    this.hide()
    if (!this.hasDialogTarget) this.element.append(this.templateTarget.content.cloneNode(true))
    this.fullTarget.href = anchor ? `${url}#${anchor}` : url
    this.contentTarget.innerHTML = '<p class="opacity-70">Loading…</p>'
    this.dialogTarget.showModal()
    const res = await fetch(`${url}?embed=1`)
    this.contentTarget.innerHTML = res.ok ? await res.text() : '<p class="text-error">The docs couldn\'t be loaded.</p>'
    if (anchor) requestAnimationFrame(() => this.contentTarget.querySelector(`#${CSS.escape(anchor)}`)?.scrollIntoView({ block: "start" }))
  }

  close() { this.dialogTarget.close() }

  backdrop(event) { if (event.target === event.currentTarget) event.currentTarget.close() }

  escape(event) { if (event.key === "Escape") this.hide() }
}
