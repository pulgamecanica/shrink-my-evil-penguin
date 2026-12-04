import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["box"]

  toggle(event) {
    this.boxTargets.forEach((box) => (box.checked = event.target.checked))
  }
}
