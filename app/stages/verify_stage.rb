class VerifyStage < Stage
  def call
    out = shrink.output_path
    ok, json = Probe.run("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", out, timeout: 120, stderr: false)
    raise Failure, "ffprobe can't read the result." unless ok
    probe = JSON.parse(json)

    expected = kept_duration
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

  private
    # A dropped track can run past the video (commentary, a longer dub), which makes the file's duration longer
    def kept_duration
      kept = shrink.kept_tracks.filter_map { _1["index"] if _1["type"].in?(%w[video audio]) }
      streams = Array(shrink.media_file.probe&.dig("streams")).select { kept.include?(_1["index"]) }
      streams.filter_map { stream_duration(_1) || last_packet_end(_1["index"]) }.max || shrink.media_file.duration.to_f
    end

    # MPEG-TS (.m2ts) often reports no duration per stream: read where its last packets end instead
    def last_packet_end(index)
      source = File.exist?(shrink.input_path) ? shrink.input_path : shrink.source_path
      start = shrink.media_file.probe&.dig("format", "start_time").to_f
      from = start + [ shrink.media_file.duration.to_f - 120, 0 ].max
      ok, out = Probe.run("ffprobe", "-v", "error", "-select_streams", index.to_s, "-read_intervals", "#{from}%",
                          "-show_entries", "packet=pts_time,duration_time", "-of", "csv=p=0", source, timeout: 300, stderr: false)
      return unless ok

      ends = out.lines.filter_map { |line| pts, length = line.strip.split(","); pts.to_f + length.to_f if pts.present? && pts != "N/A" }
      ends.max&.-(start)
    end

    def stream_duration(stream)
      return stream["duration"].to_f if stream["duration"]
      h, m, sec = stream.dig("tags", "DURATION")&.split(":")
      h && sec ? h.to_i * 3600 + m.to_i * 60 + sec.to_f : nil
    end
end
