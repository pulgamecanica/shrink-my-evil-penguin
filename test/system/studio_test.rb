require "application_system_test_case"

class StudioTest < ApplicationSystemTestCase
  setup do
    now = Time.current
    streams = [ { "index" => 0, "codec_type" => "video", "r_frame_rate" => "24/1" },
                { "index" => 2, "codec_type" => "subtitle", "codec_name" => "subrip", "tags" => { "language" => "spa" } },
                { "index" => 3, "codec_type" => "subtitle", "codec_name" => "hdmv_pgs_subtitle", "tags" => { "language" => "jpn" } },
                { "index" => 4, "codec_type" => "subtitle", "codec_name" => "subrip", "tags" => { "language" => "fra" } } ]
    @file = MediaFile.create!(path: "/data/movies/Big (2001)/Big (2001).mkv", library: "movie", size: 1, inode: 1, mtime: now, scanned_at: now,
                              duration: 60, probe: { "streams" => streams })
    dir = Studio.dir(@file)
    FileUtils.mkdir_p(dir)
    File.write(dir.join("e2.srt"), "1\n00:00:01,000 --> 00:00:03,000\nHola\n\n2\n00:00:04,000 --> 00:00:06,000\nAdiós\n")
    File.write(dir.join("e4.srt"), "1\n00:00:01,000 --> 00:00:03,000\nBonjour\n")
    File.write(dir.join("sabc.srt"), "1\n00:00:01,200 --> 00:00:03,000\nHello\n")
    tracks = Studio.embedded_tracks(@file).map { _1["text"] ? _1.merge("file" => "#{_1['key']}.srt") : _1 } +
             [ { "key" => "sabc", "kind" => "sidecar", "lang" => "eng", "forced" => false, "text" => true, "file" => "sabc.srt",
                 "path" => "/data/movies/Big (2001)/Big (2001).en.srt", "name" => "Big (2001).en.srt" } ]
    Studio.write_manifest(@file, "key" => Studio.cache_key(@file), "state" => "ready", "extracted" => true, "tracks" => tracks)
    sign_in users(:member)
  end

  teardown { FileUtils.rm_rf(Studio.dir(@file)) }

  def sign_in(user) = sign_in_through_dom(user)

  test "pick a track, edit a cue, save it as a sidecar" do
    visit studio_path(@file)
    page.execute_script("localStorage.clear()")
    visit studio_path(@file)

    assert_text "Editing English"
    within("[data-studio-target=tabs]") { assert_text "Spanish\n#2 · SRT"; assert_text "Japanese\n#3 · PGS"; assert_text "English\nfile" }
    assert_selector "[data-studio-target=columns] [data-list]", minimum: 3
    within("[data-studio-target=columns]") { assert_text "Hola"; assert_text "Hello" }
    tap find("[data-studio-target=rails] button", text: "Japanese")
    assert_text "Picture subtitles"

    tap find("[data-studio-target=tabs] [data-action='studio#pickTrack']", text: "Spanish")
    assert_text "Editing Spanish"
    tap find("[data-studio-target=columns] button", text: "Adiós")
    assert_field "Text", with: "Adiós", disabled: false
    type_into find("[data-studio-target=text]"), "Adiós, amigo"
    assert_text "1 unsaved change"
    within("[data-studio-target=columns]") { assert_text "Adiós, amigo" }
    assert_selector "[data-studio-target=rows] [data-index]", minimum: 2

    tap find_button("Save Spanish")
    assert_text "Saving Big (2001).es.srt"
    version = SubtitleVersion.last
    assert_equal "/data/movies/Big (2001)/Big (2001).es.srt", version.path
    assert_match "Adiós, amigo", version.body
    assert_text "All changes saved"
  end

  test "the columns never grow taller than the player column" do
    visit studio_path(@file)
    assert_selector "[data-list]", minimum: 2
    left, right = page.evaluate_script(<<~JS)
      [...document.querySelectorAll("[aria-label=Player], [aria-label=Tracks]")].map((el) => el.getBoundingClientRect().height)
    JS
    assert_in_delta left, right, 1
  end

  test "hide a track, see it in + Track, and close the window by clicking outside" do
    visit studio_path(@file)
    page.execute_script("localStorage.clear()")
    visit studio_path(@file)
    assert_selector "[data-studio-target=columns] [data-list]", count: 3
    tap find("[data-studio-target=tabs] [aria-label='Hide French']")
    assert_selector "[data-studio-target=rails] button", text: "French"
    assert_selector "[data-studio-target=columns] [data-list]", count: 2

    tap find_button("+ Track")
    within("dialog[open]") { assert_text "French" }
    tap find("dialog[open]") # a click on the dialog itself is a click on the dimmed backdrop (Esc is the browser's own <dialog> behaviour)
    assert_no_selector "dialog[open]"
  end

  test "a tooltip explains a control and links to the docs" do
    visit studio_path(@file)
    page.execute_script("arguments[0].dispatchEvent(new MouseEvent('mousemove', { bubbles: true }))", find("[data-tip='studio.save']"))
    assert_no_selector "[role=tooltip]", text: "Save track", wait: 1.5
    assert_selector "[role=tooltip]", text: "Save track", wait: 4
    tap find("[role=tooltip] button", text: "More in the docs")
    within("dialog[open]") do
      assert_selector "h2#saving-and-versions"
      assert_selector "nav[aria-label=Contents] a", text: "Keyboard shortcuts"
    end
  end

  test "the navbar opens the Studio home: search a title and open it" do
    visit root_path
    tap find("nav a", text: "Subtitles")
    assert_selector "h1", text: "Subtitle Studio"
    assert_selector "h2", text: "Projects"
    assert_selector "a.card", text: "Big (2001)", minimum: 1
    type_into find("input[name=q]"), "big"
    assert_selector "turbo-frame#studio-results a", text: "Big (2001)"
    visit find("turbo-frame#studio-results a", text: "Big (2001)")[:href]
    assert_selector "[data-studio-target=summary]", text: /\AEditing /, wait: 6
    tap find("a", text: "← Subtitle Studio")
    assert_selector "h2", text: "Recent"
  end
end
