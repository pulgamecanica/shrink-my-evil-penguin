import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["fresh", "stale"]
  static values = { since: String, after: { type: Number, default: 30 } }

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
    const stale = Date.now() - Date.parse(this.sinceValue) > this.afterValue * 1000
    this.freshTargets.forEach((el) => (el.hidden = stale))
    this.staleTargets.forEach((el) => (el.hidden = !stale))
  }
}
