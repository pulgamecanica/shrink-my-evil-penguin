const TIME = /(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})/

export function parseTime(value) {
  const m = TIME.exec(String(value).trim())
  if (!m) return null
  return (Number(m[1] || 0) * 3600) + Number(m[2]) * 60 + Number(m[3]) + Number(m[4].padEnd(3, "0")) / 1000
}

export function formatTime(seconds, sep = ",") {
  const ms = Math.max(0, Math.round(seconds * 1000))
  const pad = (n, w = 2) => String(n).padStart(w, "0")
  return `${pad(Math.floor(ms / 3600000))}:${pad(Math.floor(ms / 60000) % 60)}:${pad(Math.floor(ms / 1000) % 60)}${sep}${pad(ms % 1000, 3)}`
}

export function parse(text) {
  const clean = String(text).replace(/^\uFEFF/, "").replace(/\r\n?/g, "\n")
  if (/^\[Script Info\]/m.test(clean)) return parseAss(clean)

  const cues = []
  for (const block of clean.split(/\n{2,}/)) {
    const lines = block.split("\n")
    const at = lines.findIndex((l) => l.includes("-->"))
    if (at < 0) continue
    const [from, to] = lines[at].split("-->")
    const start = parseTime(from)
    const end = parseTime(to)
    if (start === null || end === null) continue
    cues.push({ start, end, text: lines.slice(at + 1).join("\n").replace(/\s+$/, "") })
  }
  return cues.sort((a, b) => a.start - b.start)
}

function parseAss(text) {
  const cues = []
  let format = null
  let section = ""
  for (const line of text.split("\n")) {
    if (line.startsWith("[")) section = line.trim()
    if (section === "[Events]" && line.startsWith("Format:")) format = line.slice(7).split(",").map((s) => s.trim())
    if (!line.startsWith("Dialogue:")) continue
    const fields = format || ["Layer", "Start", "End", "Style", "Name", "MarginL", "MarginR", "MarginV", "Effect", "Text"]
    const parts = line.slice(9).split(",")
    const value = (name) => parts[fields.indexOf(name)]
    const body = parts.slice(fields.indexOf("Text")).join(",")
    cues.push({
      start: parseTime(value("Start")),
      end: parseTime(value("End")),
      text: body.replace(/\{[^}]*\}/g, "").replace(/\\N/gi, "\n").trim(),
    })
  }
  return cues.filter((c) => c.start !== null && c.end !== null).sort((a, b) => a.start - b.start)
}

export function serialize(cues) {
  return cues.map((c, i) => `${i + 1}\n${formatTime(c.start)} --> ${formatTime(c.end)}\n${c.text.trim()}\n`).join("\n")
}

export function plain(text) {
  return String(text).replace(/<[^>]+>/g, "").replace(/\{[^}]*\}/g, "")
}

export const LIMITS = { cpsWarn: 17, cpsMax: 21, lineMax: 42 }

export function check(cues, i, frame) {
  const cue = cues[i]
  const next = cues[i + 1]
  const text = plain(cue.text)
  const duration = Math.max(0.001, cue.end - cue.start)
  const cps = text.replace(/\s+/g, "").length / duration
  const maxLine = Math.max(0, ...text.split("\n").map((l) => l.length))
  const gap = next ? next.start - cue.end : null
  const issues = []
  if (!text.trim()) issues.push(["error", "Empty cue"])
  if (cue.end <= cue.start) issues.push(["error", "Ends before it starts"])
  if (gap !== null && gap < 0) issues.push(["error", "Overlaps the next cue"])
  if (cps > LIMITS.cpsMax) issues.push(["error", "Too fast to read"])
  else if (cps > LIMITS.cpsWarn) issues.push(["warn", "Fast to read"])
  if (maxLine > LIMITS.lineMax) issues.push(["error", "Line too long"])
  if (gap !== null && gap >= 0 && gap < frame * 2) issues.push(["warn", "Almost touches the next cue"])
  const level = issues.some((x) => x[0] === "error") ? "error" : issues.length ? "warn" : "ok"
  return { cps, maxLine, gap, issues, level }
}

export function cueAt(cues, t) {
  let lo = 0
  let hi = cues.length - 1
  let found = -1
  while (lo <= hi) {
    const mid = (lo + hi) >> 1
    if (cues[mid].start <= t) { found = mid; lo = mid + 1 } else hi = mid - 1
  }
  return found
}
