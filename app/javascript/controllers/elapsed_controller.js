import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { since: String }

  // Live updates morph this back to the server's HTML (no time, stale hidden); redraw before the browser paints that
  connect() {
    this.render = this.render.bind(this)
    this.render()
    this.timer = setInterval(this.render, 1000)
    this.element.addEventListener("turbo:morph-element", this.render)
  }

  disconnect() {
    clearInterval(this.timer)
    this.element.removeEventListener("turbo:morph-element", this.render)
  }

  render() {
    const seconds = Math.max(0, Math.round((Date.now() - Date.parse(this.sinceValue)) / 1000))
    const h = Math.floor(seconds / 3600), m = Math.floor((seconds % 3600) / 60), s = seconds % 60
    this.element.textContent = h ? `${h}h ${m}m` : m ? `${m}m ${s}s` : `${s}s`
  }
}
