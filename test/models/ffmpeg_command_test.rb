require "test_helper"

class FfmpegCommandTest < ActiveSupport::TestCase
  def shrink(tracks, ext: "mkv", values: {})
    operation = Operation.new(user: users(:admin), settings: { "profile" => "hevc" }.merge(values))
    media = MediaFile.new(path: "/data/movies/X/X.#{ext}", container: ext)
    Shrink.new(id: 7, operation:, media_file: media, tracks:)
  end

  def track(index, type, action, **extra)
    { "index" => index, "type" => type, "action" => action, "lang" => "eng", "title" => "T#{index}" }.merge(extra.transform_keys(&:to_s))
  end

  test "maps kept streams in order, encodes video and audio, sets metadata, skips dropped tracks" do
    cmd = FfmpegCommand.new(shrink([
      track(0, "video", "encode", out_codec: "hevc"),
      track(3, "subtitle", "copy", forced: true),
      track(1, "audio", "encode", out_codec: "opus", channels: 6),
      track(2, "audio", "drop")
    ])).to_a.join(" ")

    assert_match "-map 0:0 -c:v:0 libx265", cmd
    assert_match "-crf:v:0 21", cmd
    assert_match "-map 0:1 -c:a:0 libopus -b:a:0 256k -filter:a:0 aformat=channel_layouts=5.1", cmd
    assert_match "-map 0:3 -c:s:0 copy", cmd
    assert_match "-disposition:s:0 forced", cmd
    assert_no_match "0:2", cmd
    assert_match "-map_metadata -1", cmd
    assert_match "-metadata:s:1 title= ", cmd # re-encoded audio loses its old "DTS-HD MA" title
    assert cmd.index("-map 0:1") < cmd.index("-map 0:3") # video, audio, then subtitles
  end

  test "MP4 text subtitles become mov_text; AV1 uses film grain" do
    cmd = FfmpegCommand.new(shrink([ track(0, "video", "encode", out_codec: "av1"), track(1, "subtitle", "copy") ],
                                   ext: "mp4", values: { "profile" => "av1-grain" })).to_a.join(" ")
    assert_match "libsvtav1", cmd
    assert_match "film-grain=8", cmd
    assert_match "-c:s:0 mov_text", cmd
    assert_match "-movflags +faststart", cmd
  end
end
