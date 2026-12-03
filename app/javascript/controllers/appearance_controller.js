import { Controller } from "@hotwired/stimulus"

// Live preview: applies the form to the page itself; Save keeps it.
export default class extends Controller {
  preview() {
    const form = new FormData(this.element)
    const value = (name) => form.get(`appearance[${name}]`)
    const body = document.body
    const theme = value("theme")
    theme === "system" ? document.documentElement.removeAttribute("data-theme") : document.documentElement.setAttribute("data-theme", theme)
    body.classList.remove("bg-plain", "bg-soft", "bg-texture", "bg-calm")
    body.classList.add(`bg-${value("background")}`)
    Object.assign(body.dataset, {
      netdisplayNetworkValue: value("network"),
      netdisplayIntensityValue: value("intensity"),
      netdisplayNumbersValue: value("numbers"),
      netdisplayBackgroundValue: value("background"),
      netdisplayFollowValue: form.getAll("appearance[follow_reduced_motion]").includes("1"),
    })
    window.dispatchEvent(new CustomEvent("appearance:changed"))
  }
}
