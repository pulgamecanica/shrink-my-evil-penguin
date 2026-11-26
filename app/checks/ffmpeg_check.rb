require "open3"

class FfmpegCheck < Check
  ENCODERS = { "libx265" => "HEVC", "libsvtav1" => "AV1 + film grain", "libopus" => "Opus audio" }.freeze

  def title = "ffmpeg and encoders"
  def group = "System"

  def call
    version = Open3.capture2e("ffmpeg", "-version").first.lines.first.to_s[/ffmpeg version (\S+)/, 1]
    encoders = Open3.capture2e("ffmpeg", "-hide_banner", "-encoders").first
    missing = ENCODERS.keys.reject { encoders.include?(" #{_1} ") }
    return pass("ffmpeg #{version} with #{ENCODERS.keys.join(', ')}", details: { version: }) if missing.empty?

    warning("ffmpeg #{version} lacks #{missing.join(', ')}: #{missing.map { ENCODERS[_1] }.join(', ')} won't run.",
            fix: "Use the Docker image, which ships a complete ffmpeg.")
  rescue Errno::ENOENT
    failure("ffmpeg is not installed", fix: "It ships in the Docker image. Locally: sudo apt install ffmpeg")
  end
end
