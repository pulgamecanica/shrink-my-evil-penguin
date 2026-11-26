import { Controller } from "@hotwired/stimulus"

// Submits its form as soon as a field changes (the preset picker).
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
