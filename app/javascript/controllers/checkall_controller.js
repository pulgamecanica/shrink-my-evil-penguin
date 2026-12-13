import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["box"]

  // Live updates morph the page to the server's HTML, where nothing is ticked: leave these checkboxes as they are
  connect() {
    this.keep = (event) => {
      if (event.target.type === "checkbox" && this.element.contains(event.target)) event.preventDefault()
    }
    document.addEventListener("turbo:before-morph-element", this.keep)
  }

  disconnect() {
    document.removeEventListener("turbo:before-morph-element", this.keep)
  }

  toggle(event) {
    this.boxTargets.forEach((box) => (box.checked = event.target.checked))
  }
}
