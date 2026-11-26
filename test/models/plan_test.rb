require "test_helper"

class PlanTest < ActiveSupport::TestCase
  def stream(type, codec, lang: nil, title: nil, bytes: 1_000_000, **extra)
    tags = { "language" => lang, "title" => title, "NUMBER_OF_BYTES" => bytes.to_s }.compact
    { "codec_type" => type, "codec_name" => codec, "tags" => tags }.merge(extra.transform_keys(&:to_s))
  end

  def plan(streams, container: "mkv", original: nil, **settings)
    streams = streams.each_with_index.map { |s, i| s.merge("index" => i) }
    file = MediaFile.new(path: "/data/movies/x.#{container}", container:, size: streams.sum { _1["tags"]["NUMBER_OF_BYTES"].to_i },
                         duration: 7200, original_lang: original, probe: { "streams" => streams })
    Plan.build(file, Preset.new(values: { "keep_langs" => %w[eng] }.merge(settings.transform_keys(&:to_s))))
  end

  def actions(plan) = plan.tracks.map { [ _1.type[0], _1.lang, _1.action ] }

  test "keeps own and original language, drops the rest, best track per language" do
    p = plan([ stream("video", "h264", bytes: 30e9.to_i, height: 1080),
               stream("audio", "truehd", lang: "eng", channels: 8, bytes: 5e9.to_i),
               stream("audio", "ac3", lang: "eng", channels: 6, bit_rate: "448000"),
               stream("audio", "ac3", lang: "jpn", channels: 6, bit_rate: "448000"),
               stream("audio", "ac3", lang: "rus", channels: 6, bit_rate: "448000") ], original: "jpn")
    assert_equal [ %w[v und] + [ :encode ], [ "a", "eng", :encode ], [ "a", "eng", :drop ], [ "a", "jpn", :encode ], [ "a", "rus", :drop ] ], actions(p)
    assert_equal "a better eng track is kept", p.tracks[2].reason
    assert_equal "opus", p.tracks[1].out_codec
    assert p.worth_it?
  end

  test "B and T language codes match (ger = deu)" do
    p = plan([ stream("video", "h264"), stream("audio", "aac", lang: "ger", channels: 2, bit_rate: "96000") ], keep_langs: %w[deu])
    assert_equal :copy, p.tracks[1].action # small AAC is copied, not re-encoded
  end

  test "untagged audio only: keeps the first track and says so" do
    p = plan([ stream("video", "h264"), stream("audio", "dts", channels: 6), stream("audio", "ac3", channels: 2) ])
    assert_equal [ :encode, :drop ], p.tracks[1..].map(&:action)
    assert_match "keeping the first track", p.notes.join
  end

  test "commentary is dropped even in a kept language" do
    p = plan([ stream("video", "h264"), stream("audio", "ac3", lang: "eng", channels: 6, bit_rate: "640000"),
               stream("audio", "ac3", lang: "eng", title: "Director's Commentary", channels: 2) ], one_audio_per_lang: false)
    assert_equal [ :encode, :drop ], p.tracks[1..].map(&:action)
    assert_equal "commentary", p.tracks[2].reason
  end

  test "subtitles: text in kept languages, forced (flagged or tiny) also for the original, image subs dropped" do
    p = plan([ stream("video", "h264"),
               stream("subtitle", "subrip", lang: "eng", bytes: 70_000),
               stream("subtitle", "hdmv_pgs_subtitle", lang: "eng", bytes: 30_000_000),
               stream("subtitle", "hdmv_pgs_subtitle", lang: "jpn", bytes: 25_000_000),
               stream("subtitle", "hdmv_pgs_subtitle", lang: "jpn", bytes: 12_000),
               stream("subtitle", "subrip", lang: "fra", bytes: 60_000, disposition: { "forced" => 1 }) ], original: "jpn")
    assert_equal [ :copy, :drop, :drop, :copy, :drop ], p.tracks[1..].map(&:action)
    assert p.tracks[4].forced
    assert_equal "looks forced (very small)", p.tracks[4].reason
  end

  test "MP4: image subtitles can't stay, text becomes mov_text" do
    p = plan([ stream("video", "h264"), stream("subtitle", "subrip", lang: "eng"), stream("subtitle", "hdmv_pgs_subtitle", lang: "eng") ],
             container: "mp4", keep_image_subs: true)
    assert_equal "mov_text", p.tracks[1].out_codec
    assert_equal "MP4 can't hold image subtitles", p.tracks[2].reason
  end

  test "tracks-only copies video and audio; already-HEVC video is not re-encoded" do
    p = plan([ stream("video", "h264"), stream("audio", "dts", lang: "eng", channels: 6) ], profile: "tracks-only")
    assert_equal [ :copy, :copy ], p.tracks.map(&:action)
    p = plan([ stream("video", "hevc", height: 1080) ])
    assert_equal "already HEVC", p.tracks[0].reason
  end

  test "fonts are kept only for styled subtitles" do
    p = plan([ stream("video", "h264"), stream("subtitle", "ass", lang: "eng"), stream("attachment", "ttf") ])
    assert_equal :copy, p.tracks.last.action
    p = plan([ stream("video", "h264"), stream("subtitle", "subrip", lang: "eng"), stream("attachment", "ttf") ])
    assert_equal :drop, p.tracks.last.action
  end

  test "video without size info (m2ts) gets the rest of the file" do
    streams = [ { "index" => 0, "codec_type" => "video", "codec_name" => "h264", "height" => 1080, "tags" => {} },
                { "index" => 1, "codec_type" => "audio", "codec_name" => "ac3", "channels" => 6, "bit_rate" => "640000", "tags" => {} } ]
    file = MediaFile.new(path: "/data/movies/x.m2ts", container: "m2ts", size: 40_000_000_000, duration: 7200, probe: { "streams" => streams })
    p = Plan.build(file, Preset.new(values: { "profile" => "tracks-only", "keep_langs" => %w[eng] }))
    assert_equal 40_000_000_000 - 576_000_000, p.tracks[0].bytes
    assert_operator p.out_bytes, :>, 39_000_000_000
  end

  test "cropped widescreen 1080p is estimated as 1080p" do
    p = plan([ stream("video", "h264", width: 1920, height: 1036, bytes: 20e9.to_i) ])
    assert_equal "≈6 Mbit/s at CRF 21", p.tracks[0].reason
  end

  test "below the minimum gain is not worth it" do
    p = plan([ stream("video", "hevc", height: 1080), stream("audio", "aac", lang: "eng", channels: 2, bit_rate: "128000") ])
    assert_not p.worth_it?
  end
end
