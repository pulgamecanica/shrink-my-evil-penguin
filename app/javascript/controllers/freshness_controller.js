import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["fresh", "stale"]
  static values = { since: String, after: { type: Number, default: 30 } }

  connect() {
    this.render()
    this.timer = setInterval(() => this.render(), 1000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  render() {
    const stale = Date.now() - Date.parse(this.sinceValue) > this.afterValue * 1000
    this.freshTargets.forEach((el) => (el.hidden = stale))
    this.staleTargets.forEach((el) => (el.hidden = !stale))
  }
}
