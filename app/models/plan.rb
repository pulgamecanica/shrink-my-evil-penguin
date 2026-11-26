# What a shrink will do with each stream of one file (SPEC §7). Pure: reads the stored ffprobe JSON,
# the original language and the operation's settings; touches nothing. Sizes are estimates.
class Plan
  Track = Data.define(:index, :type, :codec, :lang, :title, :channels, :forced, :bytes, :action, :out_codec, :out_bytes, :reason) do
    def kept? = action != :drop
  end

  LOSSY_AUDIO = %w[aac ac3 eac3 opus mp3 vorbis].freeze
  TEXT_SUBS = %w[subrip ass ssa mov_text webvtt text].freeze
  # Rough average bitrates (Mbit/s) of a film at the profile's default quality, by resolution.
  VIDEO_MBPS = { "hevc" => { 2160 => 16, 1080 => 6, 720 => 3, 0 => 1.5 },
                 "av1-grain" => { 2160 => 10, 1080 => 4, 720 => 2, 0 => 1 } }.freeze
  TARGET_CODEC = { "hevc" => "hevc", "av1-grain" => "av1" }.freeze

  attr_reader :file, :settings, :tracks, :notes

  def self.build(file, settings) = new(file, settings)

  def initialize(file, settings)
    @file, @settings, @notes = file, settings, []
    streams = file.probe&.fetch("streams", []) || []
    @duration = file.duration.to_f
    @sizes = estimate_sizes(streams)
    @tracks = plan_video(streams.select { _1["codec_type"] == "video" }) +
              plan_audio(streams.select { _1["codec_type"] == "audio" }) +
              plan_subtitles(streams.select { _1["codec_type"] == "subtitle" })
    @tracks += plan_attachments(streams.select { _1["codec_type"] == "attachment" })
    @notes << "Original language unknown (not matched in Radarr/Sonarr): only #{keep_langs.join(', ')} kept." if settings.keep_original_lang && original.nil?
  end

  def in_bytes = file.size
  def out_bytes = (tracks.select(&:kept?).sum(&:out_bytes) * 1.005).round # + container overhead
  def savings = [ in_bytes - out_bytes, 0 ].max
  def gain_pct = in_bytes.zero? ? 0 : (savings * 100.0 / in_bytes).round
  def worth_it? = gain_pct >= settings.min_gain_pct
  def mp4? = file.container.in?(%w[mp4 m4v])
  def changes? = tracks.any? { _1.action != :copy }

  private
    def keep_langs = settings.keep_langs
    def original = file.original_lang
    def wanted_langs = settings.keep_original_lang && original ? (keep_langs + [ original ]).uniq : keep_langs
    def lang(s) = Language.normalize(s.dig("tags", "language").presence || "und")
    def title(s) = s.dig("tags", "title").to_s

    def bytes(s) = @sizes.fetch(s["index"], 0)

    # MKV statistics tags when present, else bitrate × duration. Containers like m2ts often report neither
    # for the video, so the main video gets whatever the file's other streams don't account for.
    def estimate_sizes(streams)
      sizes = streams.to_h do |s|
        exact = (s["tags"] || {}).find { |k, _| k.start_with?("NUMBER_OF_BYTES") }&.last
        [ s["index"], exact ? exact.to_i : (bitrate(s) * @duration / 8).round ]
      end
      main = streams.find { _1["codec_type"] == "video" && _1.dig("disposition", "attached_pic").to_i.zero? }
      sizes[main["index"]] = [ file.size - sizes.except(main["index"]).values.sum, 0 ].max if main && sizes[main["index"]].zero?
      sizes
    end

    def bitrate(s)
      tags = s["tags"] || {}
      (s["bit_rate"] || tags.find { |k, _| k.match?(/\ABPS/) }&.last).to_i
    end

    def track(s, action:, out_codec: nil, out_bytes: nil, reason: nil, forced: false)
      size = bytes(s)
      Track.new(index: s["index"], type: s["codec_type"], codec: s["codec_name"], lang: lang(s), title: title(s),
                channels: s["channels"], forced:, bytes: size, action:, out_codec: out_codec || s["codec_name"],
                out_bytes: action == :drop ? 0 : (out_bytes || size), reason:)
    end

    def plan_video(streams)
      main = streams.find { _1.dig("disposition", "attached_pic").to_i.zero? }
      streams.map do |s|
        next track(s, action: :drop, reason: s == main ? nil : "cover art / extra video") unless s == main

        target = TARGET_CODEC[settings.profile]
        if target.nil?
          track(s, action: :copy)
        elsif s["codec_name"] == target
          track(s, action: :copy, reason: "already #{target.upcase}")
        else
          mbps = VIDEO_MBPS[settings.profile].fetch(resolution_class(s))
          estimate = [ (mbps * 1_000_000 * @duration / 8).round, (bytes(s) * 0.9).round ].min
          track(s, action: :encode, out_codec: target, out_bytes: estimate, reason: "≈#{mbps} Mbit/s at CRF #{settings.effective_crf}")
        end
      end
    end

    def plan_audio(streams)
      chosen = streams.select { wanted_langs.include?(lang(_1)) }
      commentary = ->(s) { settings.drop_commentary && title(s).match?(/commentary/i) }
      chosen = chosen.reject(&commentary)
      chosen = chosen.group_by { lang(_1) }.values.map { |same| same.max_by { audio_rank(_1) } } if settings.one_audio_per_lang
      if chosen.empty? && streams.any?
        chosen = [ streams.first ]
        @notes << "No audio track in #{wanted_langs.join(', ')}: keeping the first track (#{lang(streams.first)})."
      end

      streams.map do |s|
        if chosen.include?(s) then audio_keep(s)
        elsif commentary.(s) then track(s, action: :drop, reason: "commentary")
        elsif wanted_langs.include?(lang(s)) then track(s, action: :drop, reason: "a better #{lang(s)} track is kept")
        else track(s, action: :drop, reason: lang(s) == "und" ? "no language tag" : "language not kept")
        end
      end
    end

    # Cropped widescreen "1080p" is often 1920×800–1040, so classify by width or height, like MediaFile#resolution.
    def resolution_class(s)
      width, height = s["width"].to_i, s["height"].to_i
      if width > 2600 || height > 1200 then 2160
      elsif width > 1400 || height > 800 then 1080
      elsif width > 1000 || height > 576 then 720
      else 0
      end
    end

    # Best track first: more channels, then lossless, then higher bitrate.
    def audio_rank(s) = [ s["channels"].to_i, LOSSY_AUDIO.include?(s["codec_name"]) ? 0 : 1, bitrate(s) ]

    def audio_keep(s)
      return track(s, action: :copy) if settings.profile == "tracks-only"

      kbps = case s["channels"].to_i
      when 0..2 then settings.opus_stereo_kbps
      when 3..6 then settings.opus_51_kbps
      else settings.opus_71_kbps
      end
      if LOSSY_AUDIO.include?(s["codec_name"]) && bitrate(s) <= kbps * 1000
        track(s, action: :copy, reason: "already small")
      else
        track(s, action: :encode, out_codec: "opus", out_bytes: (kbps * 1000 * @duration / 8).round, reason: "#{kbps} kbit/s")
      end
    end

    def plan_subtitles(streams)
      biggest = streams.group_by { _1["codec_name"] }.transform_values { |same| same.map { bytes(_1) }.max.to_i }
      streams.map do |s|
        image = !TEXT_SUBS.include?(s["codec_name"])
        forced = s.dig("disposition", "forced").to_i == 1 || title(s).match?(/forced/i)
        looks_forced = !forced && bytes(s).positive? && bytes(s) < biggest[s["codec_name"]] * 0.1
        if mp4? && image
          track(s, action: :drop, reason: "MP4 can't hold image subtitles")
        elsif settings.keep_forced_subs && (forced || looks_forced) && wanted_langs.include?(lang(s))
          track(s, action: :copy, forced: true, reason: forced ? "forced" : "looks forced (very small)",
                   out_codec: mp4? ? "mov_text" : s["codec_name"])
        elsif keep_langs.include?(lang(s)) && (!image || settings.keep_image_subs)
          track(s, action: :copy, out_codec: mp4? ? "mov_text" : s["codec_name"])
        else
          track(s, action: :drop, reason: image && keep_langs.include?(lang(s)) ? "image subtitle" : "language not kept")
        end
      end
    end

    def plan_attachments(streams)
      styled = tracks.any? { _1.type == "subtitle" && _1.kept? && _1.codec.in?(%w[ass ssa]) }
      streams.map { track(_1, action: styled && !mp4? ? :copy : :drop, reason: styled ? "fonts for styled subtitles" : "not needed") }
    end
end
