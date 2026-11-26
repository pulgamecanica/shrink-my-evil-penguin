# One video file in a library, as last seen by the scanner (SPEC §10).
class MediaFile < ApplicationRecord
  EXTENSIONS = %w[mkv mp4 m4v avi m2ts ts mov webm wmv].freeze

  scope :under, ->(dir) { where("path LIKE ?", "#{sanitize_sql_like(dir.chomp('/'))}/%") }

  def name = File.basename(path)
  def seeding? = nlink > 1

  def resolution
    case height.to_i
    when 1..576 then "SD"
    when 577..800 then "720p"
    when 801..1200 then "1080p"
    when 1201.. then "2160p"
    end
  end

  def audio_langs = audio.map { _1["lang"] }.uniq

  # Fills the summary columns from ffprobe's JSON.
  def apply_probe(json)
    streams = json.fetch("streams", [])
    video = streams.find { _1["codec_type"] == "video" && _1.dig("disposition", "attached_pic").to_i.zero? }
    self.probe = json
    self.probe_error = nil
    self.video_codec = video&.dig("codec_name")
    self.height = video&.dig("height")
    self.duration = json.dig("format", "duration")&.to_f
    self.audio = streams.select { _1["codec_type"] == "audio" }.map do |s|
      { "lang" => Language.normalize(s.dig("tags", "language").presence || "und"), "codec" => s["codec_name"], "channels" => s["channels"] }
    end
    self.subtitle_count = streams.count { _1["codec_type"] == "subtitle" }
  end
end
