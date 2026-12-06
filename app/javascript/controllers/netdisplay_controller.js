import { Controller } from "@hotwired/stimulus"
import { cable } from "@hotwired/turbo-rails"

const KEEP = 90
const STALE_AFTER = 10_000
const TAU = Math.PI * 2
const rate = (b) => (b == null ? "–" : b >= 1e7 ? `${Math.round(b / 1e6)} MB/s` : b >= 1e6 ? `${(b / 1e6).toFixed(1)} MB/s` : `${Math.round(b / 1e3)} kB/s`)
const level = (b) => Math.min(1, Math.log10(1 + (b || 0) / 1e5) / 3.1)
const roughness = (ping) => (ping == null ? 0 : Math.min(1, Math.max(0, (ping - 15) / 150)))

export default class extends Controller {
  static targets = ["waves", "lines", "nav", "navCanvas", "navText", "pill", "dot", "pillText"]
  static values = { network: String, intensity: Number, numbers: String, background: String, follow: Boolean, url: String }

  connect() {
    this.sample = { stale: true, history: [] }
    this.now = { rough: 0, down: 0, up: 0 }
    this.t = 0
    this.motion = matchMedia("(prefers-reduced-motion: reduce)")
    this.refresh = () => this.sync()
    document.addEventListener("visibilitychange", this.refresh)
    window.addEventListener("resize", this.refresh)
    this.motion.addEventListener("change", this.refresh)
    this.started = true
    this.sync()
  }

  disconnect() {
    this.started = false
    this.unsubscribe()
    cancelAnimationFrame(this.frame)
    document.removeEventListener("visibilitychange", this.refresh)
    window.removeEventListener("resize", this.refresh)
    this.motion.removeEventListener("change", this.refresh)
  }

  networkValueChanged() { this.sync() }
  intensityValueChanged() { this.sync() }
  numbersValueChanged() { this.sync() }
  backgroundValueChanged() { this.sync() }
  followValueChanged() { this.sync() }

  get active() { return this.networkValue !== "off" }
  get still() { return this.followValue && this.motion.matches }
  get showWaves() { return this.networkValue === "waves" || this.backgroundValue === "calm" }

  sync() {
    if (!this.started) return
    const style = this.networkValue
    this.wavesTarget.hidden = !this.showWaves
    this.linesTarget.hidden = style !== "lines"
    if (this.hasNavTarget) this.navTarget.hidden = style !== "navbar"
    this.pillTarget.hidden = !this.active || style === "navbar" || (this.numbersValue === "never" && style !== "dot")
    this.pillTextTarget.classList.toggle("hidden", this.numbersValue !== "always")
    this.pillTextTarget.classList.toggle("group-hover:inline", this.numbersValue === "hover")
    this.pillTextTarget.classList.toggle("group-focus:inline", this.numbersValue === "hover")
    document.body.classList.toggle("net-lines", style === "lines")
    this.colors = this.palette()
    for (const canvas of [this.wavesTarget, this.linesTarget, ...this.navCanvasTargets]) this.fit(canvas)

    if (this.active) this.subscribe()
    else this.unsubscribe()
    cancelAnimationFrame(this.frame)
    if ((this.showWaves || style === "lines") && !document.hidden && !this.still) this.loop()
    this.draw()
    this.render()
  }

  // The history comes once over HTTP; then the worker pushes each new sample over the page's cable connection
  async subscribe() {
    if (this.subscription) return
    this.subscription = cable.subscribeTo({ channel: "TelemetryChannel" }, { received: (point) => this.receive(point) })
    this.staleTimer = setInterval(() => this.markStale(), 2000)
    try {
      const res = await fetch(this.urlValue, { headers: { Accept: "application/json" } })
      if (res.ok) this.receive(await res.json())
    } catch {}
  }

  unsubscribe() {
    this.subscription?.then((s) => s.unsubscribe())
    this.subscription = null
    clearInterval(this.staleTimer)
  }

  receive(point) {
    const history = point.history || [ ...(this.sample.history || []), [ point.at, point.ping, point.down, point.up ] ].slice(-KEEP)
    this.sample = { ...point, history, stale: point.stale ?? false }
    this.received = Date.now()
    this.render()
    if (this.still) this.draw()
  }

  markStale() {
    if (this.sample.stale || Date.now() - this.received < STALE_AFTER) return
    this.sample = { ...this.sample, stale: true }
    this.render()
  }

  loop() {
    let last = performance.now()
    const step = (time) => {
      this.t += Math.min(0.1, (time - last) / 1000)
      last = time
      this.draw()
      this.frame = requestAnimationFrame(step)
    }
    this.frame = requestAnimationFrame(step)
  }

  palette() {
    const css = getComputedStyle(document.documentElement)
    const pick = (name, fallback) => css.getPropertyValue(name).trim() || fallback
    return { down: pick("--color-primary", "#9fe88d"), up: pick("--color-info", "#28ebff"), accent: pick("--color-secondary", "#c792e9"), ink: pick("--color-base-content", "#a6adbb") }
  }

  fit(canvas) {
    if (canvas.hidden) return
    const dpr = window.devicePixelRatio || 1
    canvas.width = Math.max(1, canvas.clientWidth * dpr)
    canvas.height = Math.max(1, canvas.clientHeight * dpr)
    canvas.getContext("2d").setTransform(dpr, 0, 0, dpr, 0, 0)
  }

  // Live values glide towards the latest sample so the picture never jumps.
  ease() {
    const d = this.sample
    const live = !d.stale
    const k = this.still ? 1 : 0.04
    this.now.rough += ((live ? roughness(d.ping) : 0) - this.now.rough) * k
    this.now.down += ((live ? level(d.down) : 0) - this.now.down) * k
    this.now.up += ((live ? level(d.up) : 0) - this.now.up) * k
  }

  draw() {
    this.ease()
    if (!this.wavesTarget.hidden) this.drawWaves()
    if (!this.linesTarget.hidden) this.drawLines()
  }

  drawWaves() {
    const canvas = this.wavesTarget
    const ctx = canvas.getContext("2d")
    const w = canvas.clientWidth
    const h = canvas.clientHeight
    const k = this.intensityValue / 100
    ctx.clearRect(0, 0, w, h)
    const layer = (color, alpha, base, amp, length, speed, rough) => {
      ctx.beginPath()
      ctx.moveTo(0, h)
      for (let x = 0; x <= w + 8; x += 8) {
        const p = (x / length) * TAU
        const y = base + amp * Math.sin(p + this.t * speed) + rough * amp * 0.45 * Math.sin(p * 2.7 - this.t * speed * 1.9) + rough * amp * 0.2 * Math.sin(p * 6.3 + this.t * speed * 3.1)
        ctx.lineTo(x, h - y)
      }
      ctx.lineTo(w, h)
      ctx.closePath()
      ctx.globalAlpha = alpha
      ctx.fillStyle = color
      ctx.fill()
    }
    if (this.networkValue === "waves") {
      const { rough, down, up } = this.now
      const stale = this.sample.stale
      layer(this.colors.accent, 0.05 * k, h * 0.42, 10 + 14 * k, 900, 0.15, 0)
      layer(stale ? this.colors.ink : this.colors.up, (stale ? 0.05 : 0.1) * k + 0.02, h * (0.16 + 0.45 * up), 6 + 18 * k * (0.4 + up), 520, 0.3 + 1.4 * up, rough)
      layer(stale ? this.colors.ink : this.colors.down, (stale ? 0.06 : 0.14) * k + 0.03, h * (0.1 + 0.5 * down), 8 + 22 * k * (0.4 + down), 380, 0.4 + 2.2 * down, rough)
    } else {
      layer(this.colors.ink, 0.035 + 0.04 * k, h * 0.3, 10 + 10 * k, 1100, 0.12, 0)
      layer(this.colors.ink, 0.03 + 0.03 * k, h * 0.18, 8 + 8 * k, 700, 0.18, 0)
    }
    ctx.globalAlpha = 1
  }

  drawLines() {
    const canvas = this.linesTarget
    const ctx = canvas.getContext("2d")
    const w = canvas.clientWidth
    const h = canvas.clientHeight
    const k = this.intensityValue / 100
    const { rough, down, up } = this.now
    ctx.clearRect(0, 0, w, h)
    const line = (x0, color, width, amp, speed, wobble) => {
      ctx.beginPath()
      for (let y = 0; y <= h; y += 4) {
        const p = (y / 220) * TAU
        const x = x0 + amp * Math.sin(p + this.t * speed) + wobble * amp * 0.8 * Math.sin(p * 3.3 - this.t * speed * 2)
        y === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y)
      }
      ctx.strokeStyle = color
      ctx.lineWidth = width
      ctx.globalAlpha = 0.35 + 0.6 * k
      ctx.stroke()
    }
    const stale = this.sample.stale
    line(w * 0.38, stale ? this.colors.ink : this.colors.down, 1.5, 3 + 6 * k * (0.3 + rough), 0.6 + 3 * down, rough)
    line(w * 0.7, stale ? this.colors.ink : this.colors.up, 1, 2 + 5 * k * up, 0.5 + 2 * up, 0)
    ctx.globalAlpha = 1
  }

  render() {
    const d = this.sample
    const live = !d.stale
    const host = d.host || "media server"
    const text = live ? `${host} ${d.ping == null ? "not answering" : `${Math.round(d.ping)} ms`} · ↓ ${rate(d.down)} · ↑ ${rate(d.up)}` : "No network data: is the worker running?"
    this.pillTextTarget.textContent = text
    this.pillTarget.setAttribute("aria-label", text)
    this.dotTarget.className = `size-2.5 rounded-full shrink-0 ${!live ? "bg-base-content/30" : d.ping == null || d.ping > 120 ? "bg-error" : d.ping > 40 ? "bg-warning" : "bg-success"}`
    if (!this.hasNavTarget) return
    this.navTarget.title = text
    this.navTextTarget.textContent = !live ? "–" : this.numbersValue === "always" ? text.replace(`${host} `, "") : this.numbersValue === "never" ? "" : (d.ping == null ? "–" : `${Math.round(d.ping)} ms`)
    if (!this.navTarget.hidden) this.drawSpark()
  }

  drawSpark() {
    const canvas = this.navCanvasTarget
    const ctx = canvas.getContext("2d")
    const w = canvas.clientWidth
    const h = canvas.clientHeight
    ctx.clearRect(0, 0, w, h)
    const rows = (this.sample.history || []).slice(-40)
    if (rows.length < 2) return
    const plot = (index, color, width) => {
      const values = rows.map((r) => level(r[index]))
      ctx.beginPath()
      values.forEach((v, i) => {
        const x = (i / (values.length - 1)) * w
        const y = h - 2 - v * (h - 4)
        i ? ctx.lineTo(x, y) : ctx.moveTo(x, y)
      })
      ctx.strokeStyle = color
      ctx.lineWidth = width
      ctx.stroke()
    }
    plot(3, this.colors.up, 1)
    plot(2, this.colors.down, 1.5)
  }
}
