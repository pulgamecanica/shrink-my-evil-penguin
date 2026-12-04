import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["link"]

  connect() {
    const root = this.element.closest("[data-doc-scroll]")
    this.observer = new IntersectionObserver((entries) => {
      const seen = entries.filter((e) => e.isIntersecting).map((e) => e.target.id)
      if (seen.length) this.mark(seen[0])
    }, { root, rootMargin: "0px 0px -70% 0px" })
    this.element.querySelectorAll("article h2[id]").forEach((h) => this.observer.observe(h))
  }

  disconnect() { this.observer?.disconnect() }

  go(event) {
    event.preventDefault()
    const id = event.currentTarget.dataset.section
    this.element.querySelector(`#${CSS.escape(id)}`)?.scrollIntoView({ behavior: "smooth", block: "start" })
    this.mark(id)
    if (!this.element.closest("[data-doc-scroll]")) history.replaceState(null, "", `#${id}`)
  }

  mark(id) {
    this.linkTargets.forEach((a) => a.toggleAttribute("aria-current", a.dataset.section === id))
  }
}
