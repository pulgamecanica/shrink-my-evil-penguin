import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "token", "name", "size", "bar", "progress", "status", "error", "renameWarning"]
  static values = { url: String, ext: String, extensions: Array }

  async start() {
    const file = this.inputTarget.files[0]
    if (!file) return
    this.errorTarget.hidden = true
    const ext = file.name.split(".").pop().toLowerCase()
    if (!file.name.includes(".") || !this.extensionsValue.includes(ext)) return this.fail(`Pick a video file (${this.extensionsValue.map((e) => `.${e}`).join(", ")}).`)
    const renames = ext !== this.extValue.toLowerCase()
    this.renameWarningTarget.hidden = !renames
    this.renameWarningTarget.textContent = renames ? renameWarning(this.extValue, ext) : ""

    this.inputTarget.disabled = true
    try {
      let { token, chunk, size: offset } = await this.begin(file)
      const started = Date.now(), from = offset
      while (offset < file.size) {
        this.show(offset, file.size, from, started)
        try {
          const res = await this.request(this.chunkUrl(token, offset), { method: "PATCH", body: file.slice(offset, offset + chunk) })
          if (res.ok || res.status === 409) offset = (await res.json()).size
          else await this.pause(`HTTP ${res.status}`)
        } catch {
          await this.pause("network")
          try { offset = (await this.begin(file)).size } catch { /* still offline: the next chunk retries */ }
        }
      }
      this.show(offset, file.size, from, started)
      this.statusTarget.textContent += " · uploaded, starting the check…"
      this.tokenTarget.value = token
      this.nameTarget.value = file.name
      this.sizeTarget.value = file.size
      this.element.requestSubmit()
    } catch (error) {
      this.fail(error.message)
    }
  }

  async begin(file) {
    const params = new URLSearchParams({ name: file.name, size: file.size, modified: file.lastModified })
    const res = await this.request(`${this.urlValue}&${params}`, { method: "POST" })
    const body = await res.json()
    if (!res.ok) throw new Error(body.error || `HTTP ${res.status}`)
    return body
  }

  chunkUrl(token, offset) {
    const url = new URL(this.urlValue, location.href)
    url.pathname += `/${token}`
    url.searchParams.set("offset", offset)
    return url
  }

  request(url, options) {
    const headers = { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]").content, Accept: "application/json" }
    return fetch(url, { ...options, headers, credentials: "same-origin" })
  }

  pause(reason) {
    this.statusTarget.textContent = `connection problem (${reason}), retrying…`
    return new Promise((resolve) => setTimeout(resolve, 3000))
  }

  show(done, total, from, started) {
    this.barTarget.hidden = false
    this.progressTarget.value = Math.floor((done / total) * 100)
    const rate = (done - from) / Math.max((Date.now() - started) / 1000, 1)
    const left = rate > 0 ? Math.round((total - done) / rate) : null
    this.statusTarget.textContent = `${gb(done)} / ${gb(total)} GB` + (rate > 0 ? ` · ${(rate / 1e6).toFixed(1)} MB/s` : "") +
      (left && done < total ? ` · ~${Math.ceil(left / 60)} min left` : "")
  }

  fail(message) {
    this.inputTarget.disabled = false
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }
}

const gb = (bytes) => (bytes / 1e9).toFixed(2)
const renameWarning = (from, to) =>
  `This is a .${to}, the library file is a .${from}: the file will be renamed. Jellyfin will probably see it as a new item ` +
  "(watched state and its item id may not carry over). Everything else works the same."
