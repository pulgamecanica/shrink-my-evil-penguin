require "test_helper"

class StudioTest < ActiveSupport::TestCase
  VIDEO = "/data/movies/Big (2001)/Big (2001) Bluray-1080p.mkv"

  test "sidecars are files named after the video with a subtitle extension" do
    assert Studio.sidecar?(VIDEO, "Big (2001) Bluray-1080p.en.srt")
    assert Studio.sidecar?(VIDEO, "Big (2001) Bluray-1080p.SRT")
    assert_not Studio.sidecar?(VIDEO, "Big (2001) Bluray-1080p.nfo")
    assert_not Studio.sidecar?(VIDEO, "Big (2001).en.srt")
  end

  test "every kind of subtitle file is found, and a VobSub pair counts once" do
    base = "Big (2001) Bluray-1080p"
    names = %w[en.srt es.smi fr.sub de.idx de.sub it.sup nfo].map { "#{base}.#{_1}" }
    assert_equal %w[de.idx en.srt es.smi fr.sub it.sup].map { "#{base}.#{_1}" }, Studio.subtitle_files(VIDEO, names)
  end

  test "sidecar names give language, forced and SDH" do
    assert_equal({ "lang" => "spa", "forced" => true, "title" => nil }, Studio.sidecar_meta(VIDEO, "Big (2001) Bluray-1080p.es.forced.srt"))
    assert_equal({ "lang" => "eng", "forced" => false, "title" => "SDH" }, Studio.sidecar_meta(VIDEO, "Big (2001) Bluray-1080p.eng.sdh.srt"))
    assert_equal "und", Studio.sidecar_meta(VIDEO, "Big (2001) Bluray-1080p.srt")["lang"]
  end

  test "new sidecars use Jellyfin's two-letter names and never take a used one" do
    dir = "/data/movies/Big (2001)/Big (2001) Bluray-1080p"
    assert_equal "#{dir}.es.srt", Studio.sidecar_path(VIDEO, "spa", false, [])
    assert_equal "#{dir}.en.forced.srt", Studio.sidecar_path(VIDEO, "eng", true, [])
    assert_equal "#{dir}.es.2.srt", Studio.sidecar_path(VIDEO, "spa", false, [ "#{dir}.es.srt" ])
  end

  test "peaks keep the loudest sample of each slice" do
    Dir.mktmpdir do |dir|
      rate = 400
      slice = rate / Studio::PEAKS_PER_SECOND
      File.binwrite("#{dir}/raw", ([ 0 ] * slice + [ 100, -32_768 ] + [ 0 ] * (slice - 2)).pack("s<*"))
      Studio.peaks("#{dir}/raw", "#{dir}/peaks", sample_rate: rate)
      assert_equal [ 0, 255 ], File.binread("#{dir}/peaks").bytes
    end
  end
end
