class VerifyStage < Stage
  def call
    out = shrink.output_path
    ok, json = Probe.run("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", out, timeout: 120, stderr: false)
    raise Failure, "ffprobe can't read the result." unless ok
    probe = JSON.parse(json)

    expected = shrink.media_file.duration.to_f
    actual = probe.dig("format", "duration").to_f
    raise Failure, "Duration differs: #{actual.round(1)}s vs #{expected.round(1)}s." if expected.positive? && (actual - expected).abs > 1.0

    planned = shrink.kept_tracks.map { _1["type"] }.tally
    found = probe["streams"].map { _1["codec_type"] }.tally
    raise Failure, "Streams differ from the plan: #{found} vs #{planned}." unless planned == found

    decode!(out, "verify")

    size = File.size(out)
    shrink.update!(output_bytes: size)
    original = shrink.snapshot["size"].to_i
    gain = original.positive? ? ((original - size) * 100.0 / original).round : 0
    min = shrink.settings.min_gain_pct
    raise NoGain, "Only #{gain}% smaller (minimum #{min}%): the original is kept." if gain < min
    shrink.event!("Verified: #{(size / 1e9).round(2)} GB, #{gain}% smaller than the original.")
  rescue JSON::ParserError
    raise Failure, "ffprobe returned invalid JSON for the result."
  end
end
