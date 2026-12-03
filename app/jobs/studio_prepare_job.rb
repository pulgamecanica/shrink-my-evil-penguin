class StudioPrepareJob < ApplicationJob
  queue_as :studio
  limits_concurrency to: 1, key: ->(media_file) { "studio-#{media_file.id}" }, duration: 3.hours
  discard_on ActiveJob::DeserializationError

  SAMPLE_RATE = 8000

  def perform(media_file)
    @file = media_file
    @dir = Studio.dir(media_file)
    FileUtils.mkdir_p(@dir)
    previous = Studio.manifest(media_file)
    @base = { "key" => Studio.cache_key(media_file), "duration" => media_file.duration, "peaks_rate" => Studio::PEAKS_PER_SECOND }
    fresh = previous && previous["key"] == @base["key"]
    @extracted = fresh && previous["extracted"]
    @waveform = fresh && previous["waveform"] == "done" ? "done" : "pending"
    @tracks = fresh ? Array(previous["tracks"]) : []
    @errors = {}
    jellyfin = jellyfin_id

    update(@extracted ? "ready" : "preparing", "step" => "sidecars")
    sidecars = load_sidecars
    unless @extracted
      jellyfin ? subtitles_from_jellyfin(jellyfin) : extract_with_ffmpeg
      @extracted = true
    end
    @tracks = embedded + sidecars
    audio = Array(@file.probe&.dig("streams")).any? { _1["codec_type"] == "audio" }
    @waveform = "none" if @waveform == "pending" && !(jellyfin && audio)
    update("ready")
    draw_waveform(jellyfin) if @waveform == "pending"
  rescue Probe::Timeout, Runner::Failed => e
    update("failed", "error" => e.message)
  end

  private
    def update(state, extra = {})
      peaks = @dir.join("peaks.bin")
      Studio.write_manifest(@file, @base.merge("state" => state, "extracted" => @extracted, "tracks" => @tracks, "waveform" => @waveform,
                                               "peaks" => (File.exist?(peaks) ? "peaks.bin" : nil)).merge(extra))
    end

    def jellyfin_id
      Studio.jellyfin_id(@file)
    rescue ApiClient::Error
      nil
    end

    def embedded
      Studio.embedded_tracks(@file).map do |track|
        next track unless track["text"]

        file = "#{track['key']}.srt"
        File.size?(@dir.join(file)) ? track.merge("file" => file) : track.merge("error" => @errors[track["key"]] || "This track couldn't be read.")
      end
    end

    def subtitles_from_jellyfin(id)
      text = Studio.embedded_tracks(@file).select { _1["text"] }
      text.each_with_index do |track, i|
        update("preparing", "step" => "subtitles", "progress" => i.to_f / text.size)
        File.write(@dir.join("#{track['key']}.srt"), Integration.for(:jellyfin).client.subtitle(id, track["index"]))
      rescue ApiClient::Error => e
        @errors[track["key"]] = "Jellyfin couldn't extract it (#{e.message})."
      end
    end

    def draw_waveform(id)
      part = @dir.join("peaks.bin.part")
      window = SAMPLE_RATE / Studio::PEAKS_PER_SECOND * 2
      total = [ @file.duration.to_f * SAMPLE_RATE * 2, 1 ].max
      buffer = "".b
      header = 44
      received = 0
      last = Time.at(0)
      File.open(part, "wb") do |out|
        Integration.for(:jellyfin).client.audio(id, SecureRandom.hex(8), sample_rate: SAMPLE_RATE) do |chunk|
          chunk = chunk.b
          if header.positive?
            cut = [ header, chunk.bytesize ].min
            chunk = chunk.byteslice(cut..)
            header -= cut
          end
          buffer << chunk
          received += chunk.bytesize
          out.write(Studio.peak(buffer.slice!(0, window))) while buffer.bytesize >= window
          next if Time.now - last < 2

          last = Time.now
          update("ready", "waveform_progress" => (received / total).clamp(0, 1))
        end
      end
      File.rename(part, @dir.join("peaks.bin"))
      @waveform = "done"
      update("ready")
    rescue ApiClient::Error => e
      @waveform = "failed"
      update("ready", "waveform_error" => e.message)
    ensure
      FileUtils.rm_f(part) if part
    end

    def load_sidecars
      ok, listing = Probe.run("ls", "-1", File.dirname(@file.path), timeout: 30)
      return [] unless ok

      listing.lines.map(&:chomp).select { Studio.sidecar?(@file.path, _1) }.sort.map do |name|
        key = "s#{Digest::MD5.hexdigest(name)[0, 10]}"
        copy = @dir.join("#{key}.src#{File.extname(name)}").to_s
        path = File.join(File.dirname(@file.path), name)
        track = Studio.sidecar_meta(@file.path, name).merge("key" => key, "kind" => "sidecar", "path" => path, "name" => name, "text" => true)
        copied, = Probe.run("cp", path, copy, timeout: 60)
        converted, = Probe.run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", copy, "-f", "srt", @dir.join("#{key}.srt").to_s, timeout: 60) if copied
        FileUtils.rm_f(copy)
        converted ? track.merge("file" => "#{key}.srt") : track.merge("text" => false, "error" => "Couldn't read this file as subtitles.")
      end
    end

    # Without Jellyfin the worker reads the whole file over the network: much slower, but it needs nothing else.
    def extract_with_ffmpeg
      text = Studio.embedded_tracks(@file).select { _1["text"] }
      audio = Array(@file.probe&.dig("streams")).any? { _1["codec_type"] == "audio" }
      return if text.empty? && !audio

      raw = @dir.join("audio.raw").to_s
      cmd = %w[nice -n 10 ffmpeg -nostdin -hide_banner -y -progress pipe:1 -nostats -i] + [ @file.path ]
      text.each { cmd += [ "-map", "0:#{_1['index']}", "-c:s", "srt", @dir.join("#{_1['key']}.srt").to_s ] }
      cmd += [ "-map", "0:a:0", "-vn", "-ac", "1", "-ar", SAMPLE_RATE.to_s, "-f", "s16le", raw ] if audio
      duration = @file.duration.to_f
      last = Time.at(0)
      Runner.stream(*cmd, idle_timeout: 900) do |line|
        next unless line.start_with?("out_time_us=") && duration.positive? && Time.now - last > 2

        last = Time.now
        update("preparing", "step" => "reading", "progress" => (line.split("=").last.to_f / 1_000_000 / duration).clamp(0, 1))
      end
      if audio
        Studio.peaks(raw, @dir.join("peaks.bin"), sample_rate: SAMPLE_RATE)
        @waveform = "done"
      end
    ensure
      FileUtils.rm_f(raw) if raw
    end
end
