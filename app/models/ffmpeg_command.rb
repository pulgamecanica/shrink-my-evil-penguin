# Turns a shrink's frozen plan into ffmpeg arguments (SPEC §7).
class FfmpegCommand
  # libopus rejects ffmpeg's "5.1(side)"/"7.1(wide)" layouts that Blu-ray tracks often carry; normalise those two.
  OPUS_LAYOUTS = { 6 => "5.1", 8 => "7.1" }.freeze

  def initialize(shrink)
    @shrink = shrink
    @settings = shrink.settings
  end

  def to_a
    cmd = %w[nice -n 10 ffmpeg -hide_banner -nostdin -y -progress pipe:1 -nostats]
    cmd += [ "-i", @shrink.input_path ]
    cmd += %w[-map_metadata -1 -map_chapters 0]
    kept = @shrink.kept_tracks.sort_by { [ %w[video audio subtitle attachment].index(_1["type"]), _1["index"] ] }
    counters = Hash.new(0)
    kept.each_with_index do |track, out_index|
      cmd += [ "-map", "0:#{track['index']}" ]
      cmd += stream_args(track, out_index, counters[track["type"]])
      counters[track["type"]] += 1
    end
    cmd += %w[-disposition:a:0 default] if counters["audio"].positive?
    cmd += %w[-movflags +faststart] if mp4?
    cmd + [ @shrink.output_path ]
  end

  private
    def mp4? = @shrink.ext.in?(%w[mp4 m4v])

    def stream_args(track, out_index, type_index)
      spec = { "video" => "v", "audio" => "a", "subtitle" => "s", "attachment" => "t" }.fetch(track["type"])
      args = [ "-c:#{spec}:#{type_index}", *codec_args(track, spec, type_index) ]
      args += [ "-metadata:s:#{out_index}", "language=#{track['lang']}" ]
      args += [ "-metadata:s:#{out_index}", "title=#{track['action'] == 'encode' ? '' : track['title']}" ]
      args += [ "-disposition:s:#{type_index}", "forced" ] if track["type"] == "subtitle" && track["forced"]
      args
    end

    def codec_args(track, spec, i)
      return [ track["type"] == "subtitle" && mp4? ? "mov_text" : "copy" ] unless track["action"] == "encode"

      case track["out_codec"]
      when "hevc"
        [ "libx265", "-preset:#{spec}:#{i}", @settings.effective_encoder_preset, "-crf:#{spec}:#{i}", @settings.effective_crf.to_s,
          "-pix_fmt:#{spec}:#{i}", "yuv420p10le", "-x265-params", "pools=#{threads}:log-level=error" ]
      when "av1"
        [ "libsvtav1", "-preset:#{spec}:#{i}", @settings.effective_encoder_preset, "-crf:#{spec}:#{i}", @settings.effective_crf.to_s,
          "-pix_fmt:#{spec}:#{i}", "yuv420p10le", "-svtav1-params", "film-grain=8:lp=#{threads}" ]
      when "opus"
        channels = track["channels"].to_i
        kbps = channels <= 2 ? @settings.opus_stereo_kbps : channels <= 6 ? @settings.opus_51_kbps : @settings.opus_71_kbps
        args = [ "libopus", "-b:#{spec}:#{i}", "#{kbps}k" ]
        args += [ "-filter:#{spec}:#{i}", "aformat=channel_layouts=#{OPUS_LAYOUTS[channels]}" ] if OPUS_LAYOUTS[channels]
        args
      else
        raise Stage::Failure, "Don't know how to encode to #{track['out_codec']}."
      end
    end

    def threads = Config.get(:encoder_threads)
end
