import { Controller } from "@hotwired/stimulus"
import { parse, serialize, check, cueAt, formatTime, parseTime, plain } from "studio/subtitles"

const ZOOMS = [2, 5, 10, 20, 60, 300, 900]
const TICKS = { 2: 0.25, 5: 0.5, 10: 1, 20: 2, 60: 5, 300: 30, 900: 60 }
const SPEEDS = [0.25, 0.5, 1, 1.5, 2]
const WINDOW = 40
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])
// crypto.randomUUID is missing over plain http on a LAN hostname
const randomId = () => Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => b.toString(16).padStart(2, "0")).join("")
const rendered = new WeakMap()
const setHtml = (el, html) => { if (rendered.get(el) !== html) { rendered.set(el, html); el.innerHTML = html } }
const clock = (t, fine) => {
  const full = formatTime(t, ".")
  return fine ? full.slice(3, 10) : full.slice(3, 8)
}

export default class extends Controller {
  static targets = [
    "summary", "problems", "unsaved", "save", "video", "overlay", "loading", "loadingText", "loadingBar", "play", "loop", "speed",
    "timecode", "cueTitle", "cueDuration", "start", "end", "text", "cps", "chars", "gap", "tabsToggle", "chevron", "trackCount",
    "tabs", "columns", "rails", "zoom", "steps", "ruler", "wave", "rows", "track", "line", "handle",
    "addDialog", "addList", "newLang", "newForced", "versionsDialog", "versionsName", "versionsList",
    "shiftDialog", "shiftBy", "shiftScope", "syncA", "syncATime", "syncB", "syncBTime", "copyDialog", "copyFrom", "copyScope",
  ]

  static values = {
    fileId: Number, statusUrl: String, trackUrl: String, peaksUrl: String, hlsUrl: String, stopUrl: String,
    versionsUrl: String, jellyfinId: String, videoUrl: String, audioIndex: String, fps: Number, duration: Number,
  }

  connect() {
    this.tracks = []
    this.editing = null
    this.time = 0
    this.viewStart = 0
    this.span = 20
    this.step = "frame"
    this.undoStack = []
    this.redoStack = []
    this.layout = JSON.parse(localStorage.getItem(this.storageKey) || "{}")
    this.span = ZOOMS.includes(this.layout.span) ? this.layout.span : 20
    this.step = this.layout.step || "frame"
    this.tabsOpen = this.layout.tabsOpen ?? true
    this.zoomTarget.value = String(this.span)
    this.renderStepButtons()
    this.renderTabsToggle()
    this.setupVideo()
    this.resizer = new ResizeObserver(() => this.renderTimeline())
    this.resizer.observe(this.waveTarget)
    this.poll()
  }

  disconnect() {
    clearTimeout(this.pollTimer)
    cancelAnimationFrame(this.frame)
    this.resizer?.disconnect()
    this.hls?.destroy()
    if (this.playSession) {
      const form = new FormData()
      form.append("device_id", this.deviceId)
      form.append("play_session_id", this.playSession)
      form.append("authenticity_token", this.csrf)
      navigator.sendBeacon(this.stopUrlValue, form)
    }
  }

  get storageKey() { return `studio:${this.fileIdValue}` }
  get csrf() { return document.querySelector("meta[name=csrf-token]")?.content }
  get frameLength() { return 1 / (this.fpsValue || 23.976) }
  get duration() { return this.durationValue || Math.max(60, ...this.tracks.flatMap((t) => (t.cues || []).slice(-1).map((c) => c.end))) }
  get current() { return this.tracks.find((t) => t.key === this.editing) }
  get cues() { return this.current?.cues || [] }
  get editable() { return !!(this.current?.text && this.current.cues) }
  get index() { return cueAt(this.cues, this.time) }
  get cue() { return this.cues[this.index] }
  get visible() { return this.tracks.filter((t) => t.visible) }

  saveLayout() {
    this.layout = {
      span: this.span, step: this.step, tabsOpen: this.tabsOpen, editing: this.editing,
      tracks: Object.fromEntries(this.tracks.filter((t) => !/^[ni]/.test(t.key)).map((t) => [t.key, { visible: t.visible, width: t.width }])),
    }
    localStorage.setItem(this.storageKey, JSON.stringify(this.layout))
  }

  // Loading

  async poll() {
    let status
    try {
      status = await (await fetch(this.statusUrlValue, { headers: { Accept: "application/json" } })).json()
    } catch {
      this.pollTimer = setTimeout(() => this.poll(), 3000)
      return
    }
    this.ready = status.state === "ready"
    this.status = status
    this.mergeTracks(status.tracks)
    if (this.ready) {
      this.loadingTarget.hidden = true
      if (status.peaks && !this.peaks) this.loadPeaks(status.peaks_rate)
      if (status.waveform === "pending" || status.refreshing) this.pollTimer = setTimeout(() => this.poll(), 3000)
    } else if (status.state === "failed") {
      this.loadingTextTarget.textContent = `Couldn't read the file: ${status.error}`
      this.loadingBarTarget.hidden = true
    } else {
      const step = status.state === "queued" ? "queued" : status.step
      this.loadingTextTarget.textContent = {
        queued: "Waiting for the worker to pick this title up…",
        sidecars: "Looking for subtitle files next to the video…",
        subtitles: "Jellyfin is pulling the subtitle tracks out of the file…",
        reading: "Reading the whole file from the media disk (Jellyfin isn't available)…",
      }[step] || "Preparing…"
      this.loadingBarTarget.value = status.progress || 0
      this.pollTimer = setTimeout(() => this.poll(), 1500)
    }
    this.renderAll()
  }

  mergeTracks(list) {
    const saved = this.layout.tracks || {}
    for (const info of list) {
      const known = this.tracks.find((t) => t.key === info.key || (info.path && t.savePath === info.path))
      if (known) {
        Object.assign(known, { ...info, key: known.key })
        if (known.text && !known.cues && known.visible && info.text) this.loadTrack(known)
        continue
      }
      const firstVisits = this.tracks.filter((t) => t.visible).length < 3 && info.text
      const track = { ...info, cues: null, status: "idle", changes: 0, visible: saved[info.key]?.visible ?? firstVisits, width: saved[info.key]?.width || 1 }
      this.tracks.push(track)
      if (track.visible && track.text) this.loadTrack(track)
    }
    if (!this.current) {
      const pick = this.tracks.find((t) => t.key === this.layout.editing && t.text) || this.tracks.find((t) => t.kind === "sidecar" && t.text) || this.tracks.find((t) => t.text)
      if (pick) this.setEditing(pick.key, false)
    }
  }

  async loadTrack(track) {
    if (!track.text || track.status === "loading" || track.cues) return
    if (!this.ready || !["embedded", "sidecar", "jellyfin"].includes(track.kind)) return
    track.status = "loading"
    try {
      const res = await fetch(this.trackUrlValue.replace("__KEY__", track.key))
      if (!res.ok) throw new Error(res.status === 404 ? "Not extracted yet" : `HTTP ${res.status}`)
      track.cues = parse(await res.text())
      track.status = "ready"
    } catch (e) {
      track.status = "error"
      track.error = e.message
    }
    this.renderAll()
  }

  async loadPeaks(rate) {
    const res = await fetch(this.peaksUrlValue)
    if (!res.ok) return
    this.peaks = new Uint8Array(await res.arrayBuffer())
    this.peaksRate = rate
    this.renderWave()
  }

  // Video

  setupVideo() {
    const video = this.videoTarget
    if (this.videoUrlValue) return (video.src = this.videoUrlValue)
    if (!this.jellyfinIdValue) {
      this.playTarget.disabled = true
      return
    }
    this.deviceId = localStorage.getItem("smep-device") || randomId()
    localStorage.setItem("smep-device", this.deviceId)
    this.playSession = randomId()
    const params = new URLSearchParams({
      MediaSourceId: this.jellyfinIdValue, DeviceId: this.deviceId, PlaySessionId: this.playSession,
      VideoCodec: "h264", AudioCodec: "aac", TranscodingMaxAudioChannels: "2", MaxAudioChannels: "2", SegmentContainer: "ts",
      VideoBitrate: "4000000", AudioBitrate: "192000", MaxWidth: "1280", BreakOnNonKeyFrames: "True",
    })
    if (this.audioIndexValue) params.set("AudioStreamIndex", this.audioIndexValue)
    const url = `${this.hlsUrlValue}master.m3u8?${params}`
    if (video.canPlayType("application/vnd.apple.mpegurl")) {
      video.src = url
    } else {
      import("hls.js").then(({ default: Hls }) => {
        if (!Hls.isSupported()) return this.notice("This browser can't play the video stream.", "error")
        this.hls = new Hls({ maxBufferLength: 20 })
        this.hls.loadSource(url)
        this.hls.attachMedia(video)
        this.hls.on(Hls.Events.ERROR, (_, data) => { if (data.fatal) this.notice(`Video stopped: ${data.details}`, "error") })
      })
    }
  }

  togglePlay() {
    const video = this.videoTarget
    video.paused ? video.play() : video.pause()
  }

  playState() {
    const playing = !this.videoTarget.paused
    this.playTarget.setAttribute("aria-label", playing ? "Pause" : "Play")
    this.playTarget.innerHTML = playing
      ? '<svg class="size-4" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>'
      : '<svg class="size-4" viewBox="0 0 24 24" fill="currentColor"><polygon points="6 3 20 12 6 21 6 3"/></svg>'
    cancelAnimationFrame(this.frame)
    if (playing) {
      const loop = () => { this.tick(); this.frame = requestAnimationFrame(loop) }
      loop()
    }
  }

  tick() {
    const t = this.videoTarget.currentTime
    if (this.looping && this.loopCue && t >= this.loopCue.end) {
      this.videoTarget.currentTime = this.loopCue.start
      return
    }
    this.setTime(t, false)
  }

  seek(t) {
    t = Math.max(0, Math.min(this.duration, t))
    if (this.videoTarget.src || this.hls) this.videoTarget.currentTime = t
    this.setTime(t, true)
  }

  setTime(t, follow) {
    this.time = t
    if (t < this.viewStart || t > this.viewStart + this.span) {
      this.viewStart = Math.max(0, follow ? t - this.span / 2 : t - this.span * 0.1)
      this.renderTimeline()
    } else {
      this.renderPlayhead()
    }
    this.renderMoment()
  }

  toggleLoop() {
    this.looping = !this.looping
    this.loopCue = this.looping ? this.cue : null
    this.loopTarget.setAttribute("aria-pressed", this.looping)
    this.loopTarget.classList.toggle("btn-secondary", this.looping)
  }

  cycleSpeed() {
    const next = SPEEDS[(SPEEDS.indexOf(this.videoTarget.playbackRate) + 1) % SPEEDS.length] || 1
    this.videoTarget.playbackRate = next
    this.speedTarget.textContent = `${next}×`
  }

  jumpTo() {
    const t = parseTime(this.timecodeTarget.value)
    if (t !== null) this.seek(t)
    this.timecodeTarget.blur()
  }

  moveBy(direction, big = false) {
    if (this.step === "cue") {
      const i = this.index
      const target = direction > 0 ? this.cues[i + 1] : (this.cue && this.time > this.cue.start + 0.05 ? this.cue : this.cues[i - 1])
      if (target) this.seek(target.start + 0.001)
      return
    }
    const size = this.step === "frame" ? this.frameLength : Number(this.step)
    this.seek(this.time + direction * size * (big ? 10 : 1))
  }

  stepBack() { this.moveBy(-1) }
  stepForward() { this.moveBy(1) }

  // Tracks

  setEditing(key, save = true) {
    const track = this.tracks.find((t) => t.key === key)
    if (!track?.text) return this.notice("Picture subtitles (PGS, VobSub) can't be edited as text.", "warning")
    this.editing = key
    track.visible = true
    this.loadTrack(track)
    if (save) this.saveLayout()
    this.renderAll()
  }

  pickTrack(event) { this.setEditing(event.currentTarget.dataset.key) }

  toggleTrack(event) {
    const track = this.tracks.find((t) => t.key === event.currentTarget.dataset.key)
    track.visible = !track.visible
    if (track.visible) this.loadTrack(track)
    this.saveLayout()
    this.renderAll()
  }

  toggleTabs() {
    this.tabsOpen = !this.tabsOpen
    this.saveLayout()
    this.renderTabsToggle()
    this.renderTabs()
  }

  openAdd() {
    const hidden = this.tracks.filter((t) => !t.visible)
    this.addListTarget.innerHTML = hidden.length
      ? hidden.map((t) => `<button type="button" class="btn btn-block justify-between font-normal" data-key="${t.key}" data-action="studio#addTrack">
          ${esc(this.label(t))}<span class="opacity-60 text-xs">${esc(this.sourceLong(t))}</span></button>`).join("")
      : '<p class="text-sm opacity-70">Every track in the file is already shown.</p>'
    this.addDialogTarget.showModal()
  }

  addTrack(event) {
    const track = this.tracks.find((t) => t.key === event.currentTarget.dataset.key)
    track.visible = true
    this.loadTrack(track)
    this.addDialogTarget.close()
    this.saveLayout()
    this.renderAll()
  }

  newTrack() {
    const lang = this.newLangTarget.value
    this.createTrack({ kind: "new", lang, language: this.newLangTarget.selectedOptions[0].text, forced: this.newForcedTarget.checked }, [])
  }

  async importFile(event) {
    const file = event.target.files[0]
    if (!file) return
    const cues = parse(await file.text())
    event.target.value = ""
    if (!cues.length) return this.notice(`No subtitles found in ${file.name}.`, "error")
    this.createTrack({ kind: "import", lang: this.newLangTarget.value, language: this.newLangTarget.selectedOptions[0].text, title: file.name, forced: this.newForcedTarget.checked }, cues)
  }

  createTrack(info, cues) {
    const track = { key: `${info.kind[0]}${Date.now()}`, text: true, ...info, cues, status: "ready", changes: 1, visible: true, width: 1 }
    this.tracks.push(track)
    this.addDialogTarget.close()
    this.setEditing(track.key)
  }

  label(t) { return [t.language || t.lang, t.forced ? "forced" : null, t.title].filter(Boolean).join(" · ") }

  source(t) {
    const codec = { subrip: "SRT", ass: "ASS", ssa: "SSA", webvtt: "VTT", mov_text: "MP4", hdmv_pgs_subtitle: "PGS", dvd_subtitle: "VobSub", dvb_subtitle: "DVB" }[t.codec] || t.codec
    return { embedded: `#${t.index} · ${codec}`, sidecar: "file", jellyfin: "Jellyfin", new: "new", import: "imported" }[t.kind] || ""
  }

  sourceLong(t) {
    return { embedded: `Inside the video file (stream #${t.index}, ${t.codec})`, sidecar: `Subtitle file next to the video: ${t.name}`, jellyfin: `Kept by Jellyfin, not next to the video: ${t.name}. Saving creates a copy next to the video`, new: "New track, not saved yet", import: "Imported from your computer, not saved yet" }[t.kind] || ""
  }

  // Columns

  startResize(event) {
    const key = event.currentTarget.dataset.key
    const cols = this.visible
    const i = cols.findIndex((t) => t.key === key)
    const a = cols[i]
    const b = cols[i + 1]
    if (!b) return
    const els = this.columnsTarget.children
    const pxA = els[i].offsetWidth
    const pxB = els[i + 1].offsetWidth
    const total = a.width + b.width
    const x0 = event.clientX
    const move = (e) => {
      const share = Math.min(0.9, Math.max(0.1, (pxA + e.clientX - x0) / (pxA + pxB)))
      a.width = total * share
      b.width = total - a.width
      this.columnsTarget.style.gridTemplateColumns = this.visible.map((t) => `minmax(180px, ${t.width}fr)`).join(" ")
    }
    const up = () => {
      window.removeEventListener("pointermove", move)
      window.removeEventListener("pointerup", up)
      this.saveLayout()
    }
    window.addEventListener("pointermove", move)
    window.addEventListener("pointerup", up)
  }

  pickCue(event) {
    const { key, index } = event.currentTarget.dataset
    const track = this.tracks.find((t) => t.key === key)
    this.seek(track.cues[Number(index)].start + 0.001)
  }

  // Editing

  snapshot() {
    this.undoStack.push({ key: this.editing, cues: structuredClone(this.cues) })
    if (this.undoStack.length > 300) this.undoStack.shift()
    this.redoStack = []
    this.current.changes++
  }

  restore(from, to) {
    const state = from.pop()
    if (!state) return
    const track = this.tracks.find((t) => t.key === state.key)
    to.push({ key: state.key, cues: structuredClone(track.cues) })
    track.cues = state.cues
    track.changes++
    this.renderAll()
  }

  undo() { this.restore(this.undoStack, this.redoStack) }
  redo() { this.restore(this.redoStack, this.undoStack) }

  editTime(event) {
    const cue = this.cue
    const t = parseTime(event.target.value)
    if (!cue || t === null) return this.renderInspector()
    this.snapshot()
    cue[event.target.dataset.field] = t
    if (cue.end <= cue.start) cue.end = cue.start + 0.5
    this.cues.sort((a, b) => a.start - b.start)
    this.seek(cue.start + 0.001)
    this.renderAll()
  }

  textFocus() { this.textSnapshotTaken = false }

  editText() {
    const cue = this.cue
    if (!cue) return
    if (!this.textSnapshotTaken) { this.snapshot(); this.textSnapshotTaken = true }
    cue.text = this.textTarget.value
    this.renderColumns(true)
    this.renderMoment(true)
    this.renderRows()
    this.renderHeader()
  }

  setEdge(field) {
    const cue = this.cue
    if (!cue) return
    this.snapshot()
    cue[field] = this.time
    if (cue.end <= cue.start) field === "start" ? cue.end = cue.start + 0.5 : cue.start = Math.max(0, cue.end - 0.5)
    this.renderAll()
  }

  split() {
    const cue = this.cue
    if (!cue || this.time <= cue.start + 0.05 || this.time >= cue.end - 0.05) return this.notice("Move the playhead inside the cue you want to split.", "warning")
    const typing = document.activeElement === this.textTarget
    let at = typing ? this.textTarget.selectionStart : cue.text.indexOf("\n")
    if (at <= 0) at = cue.text.lastIndexOf(" ", Math.floor(cue.text.length / 2))
    if (at <= 0) at = cue.text.length
    this.snapshot()
    const second = { start: this.time, end: cue.end, text: cue.text.slice(at).trim() }
    cue.end = this.time
    cue.text = cue.text.slice(0, at).trim()
    this.cues.splice(this.index + 1, 0, second)
    this.renderAll()
  }

  merge() {
    const i = this.index
    const cue = this.cues[i]
    const next = this.cues[i + 1]
    if (!cue || !next) return
    this.snapshot()
    cue.end = Math.max(cue.end, next.end)
    cue.text = `${cue.text}\n${next.text}`.trim()
    this.cues.splice(i + 1, 1)
    this.renderAll()
  }

  addCue() {
    if (!this.editable) return
    const next = this.cues.find((c) => c.start > this.time)
    const end = Math.min(this.time + 2, next ? next.start - this.frameLength * 2 : this.time + 2)
    if (end - this.time < 0.2) return this.notice("No room here: move the playhead to a gap between cues.", "warning")
    this.snapshot()
    this.cues.push({ start: this.time, end, text: "" })
    this.cues.sort((a, b) => a.start - b.start)
    this.seek(this.time + 0.001)
    this.renderAll()
    this.textTarget.focus()
  }

  deleteCue() {
    if (!this.cue) return
    this.snapshot()
    this.cues.splice(this.index, 1)
    this.renderAll()
  }

  openShift() {
    if (!this.editable) return
    this.syncATarget.value = this.index + 1 || 1
    this.syncBTarget.value = this.cues.length
    this.shiftDialogTarget.showModal()
  }

  shift() {
    const by = Number(this.shiftByTarget.value)
    if (!by) return
    const i = Math.max(0, this.index)
    const scope = this.shiftScopeTarget.value
    const chosen = scope === "one" ? this.cues.slice(i, i + 1) : scope === "after" ? this.cues.slice(i) : this.cues
    this.snapshot()
    for (const c of chosen) { c.start = Math.max(0, c.start + by); c.end = Math.max(c.start + 0.1, c.end + by) }
    this.cues.sort((a, b) => a.start - b.start)
    this.shiftDialogTarget.close()
    this.notice(`Moved ${chosen.length} cue${chosen.length === 1 ? "" : "s"} by ${by} s.`)
    this.renderAll()
  }

  sync() {
    const a = this.cues[Number(this.syncATarget.value) - 1]
    const b = this.cues[Number(this.syncBTarget.value) - 1]
    const ta = parseTime(this.syncATimeTarget.value)
    const tb = parseTime(this.syncBTimeTarget.value)
    if (!a || !b || a === b || ta === null || tb === null) return this.notice("Pick two different cues and type both times (hh:mm:ss.mmm).", "warning")
    const scale = (tb - ta) / (b.start - a.start)
    const map = (t) => Math.max(0, ta + (t - a.start) * scale)
    this.snapshot()
    for (const c of this.cues) { c.start = map(c.start); c.end = map(c.end) }
    this.shiftDialogTarget.close()
    this.notice("Synced: every cue was stretched between the two points.")
    this.renderAll()
  }

  openCopy() {
    const others = this.tracks.filter((t) => t.key !== this.editing && t.cues?.length)
    if (!others.length) return this.notice("Show another text track first: timings are copied from a loaded track.", "warning")
    this.copyFromTarget.innerHTML = others.map((t) => `<option value="${t.key}">${esc(this.label(t))}</option>`).join("")
    this.copyDialogTarget.showModal()
  }

  copyTiming() {
    const from = this.tracks.find((t) => t.key === this.copyFromTarget.value)?.cues || []
    this.snapshot()
    if (this.copyScopeTarget.value === "all") {
      this.cues.forEach((c, i) => { if (from[i]) { c.start = from[i].start; c.end = from[i].end } })
    } else if (this.cue) {
      const overlap = (o) => Math.min(o.end, this.cue.end) - Math.max(o.start, this.cue.start)
      const best = from.reduce((x, o) => (!x || overlap(o) > overlap(x) ? o : x), null)
      if (best) { this.cue.start = best.start; this.cue.end = best.end }
    }
    this.cues.sort((a, b) => a.start - b.start)
    this.copyDialogTarget.close()
    this.renderAll()
  }

  nextProblem() {
    const cues = this.cues
    const from = this.index
    for (let n = 1; n <= cues.length; n++) {
      const i = (from + n) % cues.length
      if (check(cues, i, this.frameLength).level !== "ok") return this.seek(cues[i].start + 0.001)
    }
  }

  // Saving

  async save() {
    const track = this.current
    if (!this.editable) return
    const form = new FormData()
    form.append("body", serialize(track.cues))
    form.append("path", track.savePath || track.path || "")
    form.append("lang", track.lang || "und")
    form.append("forced", track.forced ? "1" : "0")
    this.saveTarget.disabled = true
    try {
      const res = await fetch(this.versionsUrlValue, { method: "POST", body: form, headers: { "X-CSRF-Token": this.csrf, Accept: "application/json" } })
      const data = await res.json()
      if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
      track.savePath = data.path
      track.changes = 0
      this.notice(`Saving ${data.name}…`)
      this.watchVersion(data.id, track)
    } catch (e) {
      this.notice(`Not saved: ${e.message}`, "error")
    }
    this.renderHeader()
  }

  async watchVersion(id, track) {
    for (let n = 0; n < 120; n++) {
      await new Promise((r) => setTimeout(r, 1000))
      const v = await (await fetch(`${this.versionsUrlValue}/${id}`, { headers: { Accept: "application/json" } })).json()
      if (v.status === "written") {
        this.notice(`Saved ${v.name} next to the video. Jellyfin was asked to refresh it.`, "success")
        setTimeout(() => this.poll(), 3000)
        return
      }
      if (v.status === "failed") {
        track.changes++
        this.renderHeader()
        return this.notice(`Saving ${v.name} failed: ${v.error}`, "error")
      }
    }
    this.notice("Still saving… is the worker running?", "warning")
  }

  async openVersions() {
    const track = this.current
    const path = track?.savePath || track?.path
    this.versionsNameTarget.textContent = track ? this.label(track) : ""
    this.versionsListTarget.innerHTML = '<p class="text-sm opacity-70">Loading…</p>'
    this.versionsDialogTarget.showModal()
    if (!path) {
      this.versionsListTarget.innerHTML = '<p class="text-sm opacity-70">This track has never been saved as a file, so it has no versions yet.</p>'
      return
    }
    const list = await (await fetch(`${this.versionsUrlValue}?${new URLSearchParams({ path })}`, { headers: { Accept: "application/json" } })).json()
    this.versionsListTarget.innerHTML = list.length
      ? list.map((v) => `<div class="flex items-center gap-3 bg-base-200 rounded-box p-2 text-sm">
          <div class="grow"><div>${new Date(v.at).toLocaleString()} ${v.by ? `· ${esc(v.by)}` : ""}</div>
          <div class="text-xs opacity-70">${esc(v.note || v.name)} ${v.status !== "written" ? `· <span class="text-warning">${esc(v.status)}${v.error ? `: ${esc(v.error)}` : ""}</span>` : ""}</div></div>
          <button type="button" class="btn btn-sm" data-id="${v.id}" data-action="studio#loadVersion">Load</button></div>`).join("")
      : '<p class="text-sm opacity-70">No versions saved from the Studio yet.</p>'
  }

  async loadVersion(event) {
    const v = await (await fetch(`${this.versionsUrlValue}/${event.currentTarget.dataset.id}`, { headers: { Accept: "application/json" } })).json()
    this.snapshot()
    this.current.cues = parse(v.body)
    this.versionsDialogTarget.close()
    this.notice("Version loaded into the editor. Save to write it back.")
    this.renderAll()
  }

  // Timeline

  get rulerRect() { return this.rulerTarget.getBoundingClientRect() }
  timeAt(x) { const r = this.rulerRect; return this.viewStart + ((x - r.left) / r.width) * this.span }
  pct(t) { return ((t - this.viewStart) / this.span) * 100 }

  scrub(event) {
    event.preventDefault()
    this.seek(this.timeAt(event.clientX))
    const move = (e) => this.seek(this.timeAt(e.clientX))
    const up = () => { window.removeEventListener("pointermove", move); window.removeEventListener("pointerup", up) }
    window.addEventListener("pointermove", move)
    window.addEventListener("pointerup", up)
  }

  nudge(event) {
    const d = { ArrowLeft: -1, ArrowRight: 1 }[event.key]
    if (!d) return
    event.preventDefault()
    event.stopPropagation()
    this.moveBy(d, event.shiftKey)
  }

  dragBlock(event) {
    const { key, index } = event.currentTarget.dataset
    const track = this.tracks.find((t) => t.key === key)
    const cue = track.cues[Number(index)]
    event.preventDefault()
    event.stopPropagation()
    if (key !== this.editing) return this.seek(cue.start + 0.001)
    const rect = event.currentTarget.getBoundingClientRect()
    const offset = event.clientX - rect.left
    const mode = offset < 6 ? "start" : offset > rect.width - 6 ? "end" : "move"
    const x0 = event.clientX
    const orig = { ...cue }
    let moved = false
    const move = (e) => {
      const dt = ((e.clientX - x0) / this.rulerRect.width) * this.span
      if (!moved && Math.abs(e.clientX - x0) < 3) return
      if (!moved) { this.snapshot(); moved = true }
      if (mode !== "end") cue.start = Math.max(0, Math.min(orig.start + dt, mode === "start" ? cue.end - 0.1 : Infinity))
      if (mode !== "start") cue.end = Math.max(cue.start + 0.1, orig.end + (mode === "move" ? cue.start - orig.start : dt))
      this.renderRows()
    }
    const up = () => {
      window.removeEventListener("pointermove", move)
      window.removeEventListener("pointerup", up)
      track.cues.sort((a, b) => a.start - b.start)
      moved ? this.renderAll() : this.seek(cue.start + 0.001)
    }
    window.addEventListener("pointermove", move)
    window.addEventListener("pointerup", up)
  }

  zoomTo(span) {
    const f = Math.min(1, Math.max(0, (this.time - this.viewStart) / this.span))
    this.span = span
    this.viewStart = Math.max(0, this.time - f * span)
    this.zoomTarget.value = String(span)
    this.saveLayout()
    this.renderTimeline()
  }

  zoomBy(d) { this.zoomTo(ZOOMS[Math.min(ZOOMS.length - 1, Math.max(0, ZOOMS.indexOf(this.span) + d))]) }
  zoomIn() { this.zoomBy(-1) }
  zoomOut() { this.zoomBy(1) }
  pickZoom() { this.zoomTo(Number(this.zoomTarget.value)) }

  pickStep(event) {
    this.step = event.currentTarget.dataset.value
    this.saveLayout()
    this.renderStepButtons()
  }

  wheel(event) {
    if (event.ctrlKey) {
      event.preventDefault()
      return this.zoomBy(event.deltaY > 0 ? 1 : -1)
    }
    const dx = event.shiftKey ? event.deltaY : event.deltaX
    if (!dx) return
    event.preventDefault()
    this.viewStart = Math.max(0, this.viewStart + (dx / 800) * this.span)
    this.renderTimeline()
  }

  // Keyboard

  key(event) {
    const typing = event.target.closest("input, textarea, select, [contenteditable]")
    const mod = event.ctrlKey || event.metaKey
    if (document.querySelector("dialog[open]")) return
    if (mod && event.key.toLowerCase() === "s") { event.preventDefault(); return this.save() }
    if (event.key === "Escape" && typing) return event.target.blur()
    if (typing) return
    if (mod && event.key.toLowerCase() === "z") { event.preventDefault(); return event.shiftKey ? this.redo() : this.undo() }
    if (mod && event.key.toLowerCase() === "y") { event.preventDefault(); return this.redo() }
    if (mod || event.altKey) return
    const actions = {
      " ": () => this.togglePlay(), k: () => this.videoTarget.pause(), j: () => this.seek(this.time - 5),
      l: () => this.videoTarget.paused ? this.videoTarget.play() : this.cycleSpeed(),
      ",": () => this.moveBy(-1), ".": () => this.moveBy(1),
      ArrowLeft: () => { const c = this.cues[this.index - 1]; if (c) this.seek(c.start + 0.001) },
      ArrowRight: () => { const c = this.cues[this.index + 1]; if (c) this.seek(c.start + 0.001) },
      "[": () => this.setEdge("start"), "]": () => this.setEdge("end"), Enter: () => this.split(), m: () => this.merge(),
      n: () => this.addCue(), Delete: () => this.deleteCue(), t: () => this.textTarget.focus(),
      "?": () => this.element.querySelector("[data-doc]")?.click(),
    }
    const run = actions[event.key]
    if (run) { event.preventDefault(); run() }
  }

  backdrop(event) { if (event.target === event.currentTarget) event.currentTarget.close() }

  get unsaved() { return this.tracks.reduce((n, t) => n + (t.changes || 0), 0) }

  beforeUnload(event) {
    if (!this.unsaved) return
    event.preventDefault()
    event.returnValue = ""
  }

  beforeVisit(event) {
    if (this.unsaved && !window.confirm("You have unsaved subtitle changes. Leave without saving?")) event.preventDefault()
  }

  notice(message, kind = "info") {
    let box = document.getElementById("studio-toasts")
    if (!box) {
      box = Object.assign(document.createElement("div"), { id: "studio-toasts", className: "toast toast-end z-50" })
      document.body.append(box)
    }
    const el = Object.assign(document.createElement("div"), { className: `alert alert-${kind} text-sm`, role: "status", textContent: message })
    box.append(el)
    setTimeout(() => el.remove(), kind === "error" ? 9000 : 5000)
  }

  // Rendering

  renderAll() {
    this.renderHeader()
    this.renderTabs()
    this.renderColumns(true)
    this.renderRails()
    this.renderTimeline()
    this.renderMoment(true)
  }

  renderMoment(force = false) {
    const i = this.index
    this.timecodeTarget.matches(":focus") || (this.timecodeTarget.value = formatTime(this.time, "."))
    if (force || i !== this.lastIndex) {
      this.lastIndex = i
      this.renderInspector()
    }
    this.renderColumns()
    const cue = this.cue
    this.overlayTarget.textContent = cue && this.time <= cue.end ? plain(cue.text) : ""
  }

  renderHeader() {
    const track = this.current
    const shown = this.visible.length
    this.summaryTarget.textContent = track ? `Editing ${this.label(track)} · ${shown} of ${this.tracks.length} tracks shown` : `${this.tracks.length} tracks · pick one to edit`
    this.saveTarget.disabled = !this.editable
    this.saveTarget.textContent = track ? `Save ${track.language || track.lang}` : "Save"
    const unsaved = this.unsaved
    this.unsavedTarget.textContent = unsaved ? `${unsaved} unsaved change${unsaved === 1 ? "" : "s"}` : "All changes saved"
    const problems = this.cues.filter((_, i) => check(this.cues, i, this.frameLength).level !== "ok").length
    this.problemsTarget.hidden = !problems
    this.problemsTarget.textContent = `${problems} problem${problems === 1 ? "" : "s"}`
    this.trackCountTarget.textContent = this.tracks.length
  }

  renderTabsToggle() {
    this.tabsToggleTarget.setAttribute("aria-expanded", this.tabsOpen)
    this.chevronTarget.style.transform = this.tabsOpen ? "" : "rotate(-90deg)"
  }

  renderTabs() {
    this.tabsTarget.hidden = !this.tabsOpen
    setHtml(this.tabsTarget, this.tracks.map((t) => {
      const editing = t.key === this.editing
      return `<div class="flex items-center h-9 rounded-full border shrink-0 overflow-hidden ${editing ? "border-primary bg-primary/10" : "border-base-300 bg-base-100"} ${t.visible ? "" : "opacity-60"}">
        <button type="button" class="h-full flex items-center gap-1.5 pl-3 pr-2 text-sm" data-key="${t.key}" data-action="studio#pickTrack" aria-pressed="${editing}" data-tip="studio.tab">
          ${editing ? '<svg role="img" aria-label="Editing" class="size-3.5 text-primary" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z"/></svg>' : ""}
          <span>${esc(this.label(t))}</span><span class="text-[11px] opacity-60" title="${esc(this.sourceLong(t))}">${esc(this.source(t))}</span>
        </button>
        <button type="button" class="h-full w-9 border-l border-base-300 grid place-items-center" data-key="${t.key}" data-action="studio#toggleTrack" aria-label="${t.visible ? "Hide" : "Show"} ${esc(this.label(t))}" data-tip="studio.eye">
          <svg class="size-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">${t.visible ? '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>' : '<path d="M3 3l18 18"/><path d="M10.6 5.1A10 10 0 0 1 12 5c6.5 0 10 7 10 7a17 17 0 0 1-3.2 4.2M6.6 6.6C3.7 8.4 2 12 2 12s3.5 7 10 7a9.7 9.7 0 0 0 5.4-1.6"/>'}</svg>
        </button></div>`
    }).join(""))
  }

  renderRails() {
    setHtml(this.railsTarget, this.tracks.filter((t) => !t.visible).map((t) =>
      `<button type="button" class="w-8 rounded-box border border-dashed border-base-300 bg-base-100/50 text-xs opacity-70 [writing-mode:vertical-rl] py-3" data-key="${t.key}" data-action="studio#toggleTrack" aria-label="Show ${esc(this.label(t))}" data-tip="studio.rail">${esc(t.language || t.lang)}</button>`).join(""))
  }

  renderColumns(force = false) {
    const cols = this.visible
    const indices = cols.map((t) => (t.cues ? cueAt(t.cues, this.time) : "x")).join(",")
    if (!force && indices === this.lastColumns) return
    this.lastColumns = indices
    this.columnsTarget.style.gridTemplateColumns = cols.length ? cols.map((t) => `minmax(180px, ${t.width}fr)`).join(" ") : "1fr"
    this.columnsTarget.innerHTML = cols.length ? cols.map((t, n) => this.columnHtml(t, n === cols.length - 1)).join("")
      : '<div class="grid place-items-center text-sm opacity-60 bg-base-100 rounded-box">Every track is hidden. Click a track tab or + Track.</div>'
    for (const list of this.columnsTarget.querySelectorAll("[data-list]")) {
      const cur = list.querySelector("[data-current]")
      if (cur) list.scrollTop = cur.offsetTop - list.clientHeight / 2 + cur.offsetHeight / 2
    }
  }

  columnHtml(t, last) {
    const editing = t.key === this.editing
    let body
    if (!t.text) body = `<p class="text-sm opacity-60 p-2">Picture subtitles (${esc(t.codec)}) can't be shown as text.</p>`
    else if (t.status === "error" || (t.error && !t.cues)) body = `<p class="text-sm text-error p-2">${esc(t.error)}</p>`
    else if (!t.cues) body = '<p class="text-sm opacity-60 p-2">Loading…</p>'
    else if (!t.cues.length) body = '<p class="text-sm opacity-60 p-2">No cues yet. Put the playhead where a line starts and press New cue (N).</p>'
    else {
      const cur = cueAt(t.cues, this.time)
      const from = Math.max(0, cur - WINDOW)
      body = t.cues.slice(from, cur + WINDOW + 1).map((c, n) => {
        const i = from + n
        const rel = i - cur
        const level = editing ? check(t.cues, i, this.frameLength).level : "ok"
        return `<button type="button" class="text-left rounded-md p-2 ${rel === 0 ? "bg-base-300 text-base-content" : "opacity-80"} ${level === "error" ? "border-l-2 border-error" : level === "warn" ? "border-l-2 border-warning" : ""}"
          data-key="${t.key}" data-index="${i}" data-action="studio#pickCue" ${rel === 0 ? "data-current" : ""}>
          <span class="block font-mono text-[11px] opacity-60">${i + 1} · ${clock(c.start, true)} → ${clock(c.end, true)}</span>
          <span class="block whitespace-pre-line ${rel === 0 ? "text-[15px]" : "text-[13px]"}">${esc(plain(c.text)) || '<em class="opacity-50">empty</em>'}</span></button>`
      }).join("")
    }
    return `<div class="flex min-w-0 min-h-0">
      <div class="flex flex-col grow min-w-0 bg-base-100 rounded-box border ${editing ? "border-primary/60" : "border-transparent"}">
        <div class="flex items-center gap-1.5 p-2 pb-1 font-semibold">
          <button type="button" class="grow min-w-0 text-left truncate" data-key="${t.key}" data-action="studio#pickTrack" data-tip="studio.tab">${esc(this.label(t))}</button>
          <span class="text-[11px] font-normal ${editing ? "text-primary" : "opacity-60"}">${editing ? "editing" : "read only"}</span>
          <button type="button" class="btn btn-ghost btn-xs btn-square" data-key="${t.key}" data-action="studio#toggleTrack" aria-label="Hide ${esc(this.label(t))}" data-tip="studio.eye">×</button>
        </div>
        <div class="flex flex-col gap-0.5 overflow-y-auto grow min-h-0 px-1.5 pb-1.5 relative" data-list>${body}</div>
      </div>
      ${last ? "" : `<button type="button" class="w-3 mx-0.5 cursor-col-resize grid place-items-center touch-none" data-key="${t.key}" data-action="pointerdown->studio#startResize" aria-label="Resize ${esc(this.label(t))} column" data-tip="studio.grip"><span class="w-1 h-10 rounded bg-base-content/20"></span></button>`}
    </div>`
  }

  renderInspector() {
    const cue = this.editable ? this.cue : null
    const fields = [this.startTarget, this.endTarget, this.textTarget]
    fields.forEach((f) => { f.disabled = !cue })
    if (!cue) {
      this.cueTitleTarget.textContent = this.editable ? "No cue at the playhead" : "Pick a text track to edit"
      fields.forEach((f) => { f.value = "" })
      ;[this.cueDurationTarget, this.cpsTarget, this.charsTarget, this.gapTarget].forEach((el) => { el.textContent = "" })
      return
    }
    const i = this.index
    const k = check(this.cues, i, this.frameLength)
    this.cueTitleTarget.textContent = `${this.label(this.current)} · cue ${i + 1} of ${this.cues.length}${k.issues.length ? ` · ${k.issues.map((x) => x[1]).join(", ")}` : ""}`
    this.cueDurationTarget.textContent = `${(cue.end - cue.start).toFixed(2)} s`
    if (document.activeElement !== this.startTarget) this.startTarget.value = formatTime(cue.start, ".")
    if (document.activeElement !== this.endTarget) this.endTarget.value = formatTime(cue.end, ".")
    if (document.activeElement !== this.textTarget) this.textTarget.value = cue.text
    const badge = (el, text, bad, warn) => {
      el.textContent = text
      el.className = `badge badge-sm ${bad ? "badge-error" : warn ? "badge-warning" : "badge-success"} badge-soft`
    }
    badge(this.cpsTarget, `${k.cps.toFixed(0)} CPS`, k.cps > 21, k.cps > 17)
    badge(this.charsTarget, `${k.maxLine} / 42 chars`, k.maxLine > 42, false)
    if (k.gap === null) badge(this.gapTarget, "last cue", false, false)
    else badge(this.gapTarget, k.gap < 0 ? `overlaps next by ${(-k.gap).toFixed(2)} s` : `${k.gap.toFixed(2)} s gap to next`, k.gap < 0, k.gap < this.frameLength * 2)
  }

  renderStepButtons() {
    for (const b of this.stepsTarget.querySelectorAll("button")) {
      const on = b.dataset.value === this.step
      b.classList.toggle("btn-primary", on)
      b.setAttribute("aria-pressed", on)
    }
  }

  renderTimeline() {
    if (!this.rulerTarget.isConnected) return
    const iv = TICKS[this.span]
    const ticks = []
    for (let k = Math.ceil(this.viewStart / iv) * iv; k <= this.viewStart + this.span + 1e-6; k += iv) {
      ticks.push(`<span class="absolute bottom-0 -translate-x-1/2 whitespace-nowrap" style="left:${this.pct(k)}%">${clock(k, iv < 1)}</span>`)
    }
    setHtml(this.rulerTarget, ticks.join(""))
    this.renderWave()
    this.renderRows()
    this.renderPlayhead()
  }

  renderWave() {
    const canvas = this.waveTarget
    const w = canvas.clientWidth
    const h = canvas.clientHeight
    if (!w) return
    const dpr = window.devicePixelRatio || 1
    canvas.width = w * dpr
    canvas.height = h * dpr
    const ctx = canvas.getContext("2d")
    ctx.scale(dpr, dpr)
    ctx.clearRect(0, 0, w, h)
    if (!this.peaks) {
      const s = this.status || {}
      const text = {
        pending: `Drawing the waveform from Jellyfin… ${Math.round((s.waveform_progress || 0) * 100)}%`,
        failed: `Couldn't draw the waveform${s.waveform_error ? ` (${s.waveform_error})` : ""}.`,
        none: "No waveform: it needs Jellyfin and an audio track.",
      }[s.waveform] || ""
      ctx.fillStyle = "rgba(160,180,200,0.5)"
      ctx.font = "11px system-ui"
      ctx.fillText(text, 4, h / 2 + 4)
      return
    }
    ctx.fillStyle = getComputedStyle(this.element).getPropertyValue("--color-base-content") || "#a6adbb"
    ctx.globalAlpha = 0.45
    for (let x = 0; x < w; x += 2) {
      const a = Math.floor((this.viewStart + (x / w) * this.span) * this.peaksRate)
      const b = Math.max(a + 1, Math.floor((this.viewStart + ((x + 2) / w) * this.span) * this.peaksRate))
      let peak = 0
      for (let i = a; i < b && i < this.peaks.length; i++) if (this.peaks[i] > peak) peak = this.peaks[i]
      const bar = Math.max(1, (peak / 255) * h)
      ctx.fillRect(x, (h - bar) / 2, 1.5, bar)
    }
  }

  renderRows() {
    const end = this.viewStart + this.span
    setHtml(this.rowsTarget, this.visible.filter((t) => t.cues).map((t) => {
      const editing = t.key === this.editing
      const cur = editing ? this.index : -1
      const from = Math.max(0, cueAt(t.cues, this.viewStart) - 1)
      const blocks = []
      for (let i = from; i < t.cues.length && t.cues[i].start < end; i++) {
        const c = t.cues[i]
        if (c.end < this.viewStart) continue
        const width = ((c.end - c.start) / this.span) * 100
        const level = editing ? check(t.cues, i, this.frameLength).level : "ok"
        const color = !editing ? "bg-base-300" : i === cur ? "bg-primary text-primary-content ring-2 ring-base-content" : level === "error" ? "bg-error/80 text-error-content" : level === "warn" ? "bg-warning/80 text-warning-content" : "bg-primary/60 text-primary-content"
        blocks.push(`<span class="absolute inset-y-0 rounded ${color} text-[11px] px-1 overflow-hidden whitespace-nowrap leading-6 ${editing ? "cursor-grab" : "cursor-pointer"}"
          style="left:${this.pct(c.start)}%;width:${width}%" data-key="${t.key}" data-index="${i}" data-action="pointerdown->studio#dragBlock">${width > 3 ? i + 1 : ""}</span>`)
      }
      return `<div class="flex items-center gap-2" data-tip="studio.rows"><span class="w-14 text-[11px] truncate ${editing ? "text-primary" : "opacity-70"}">${esc(t.language || t.lang)}</span>
        <div class="relative grow h-6 overflow-hidden">${blocks.join("")}</div></div>`
    }).join(""))
  }

  renderPlayhead() {
    const p = this.pct(this.time)
    const inView = p >= 0 && p <= 100
    this.trackTarget.style.top = `${this.rulerTarget.parentElement.offsetTop - 2}px`
    this.trackTarget.hidden = !inView
    this.lineTarget.style.left = `${p}%`
    this.handleTarget.style.left = `${p}%`
    this.handleTarget.setAttribute("aria-valuenow", Math.round(p))
    this.handleTarget.setAttribute("aria-valuetext", formatTime(this.time, "."))
  }
}
