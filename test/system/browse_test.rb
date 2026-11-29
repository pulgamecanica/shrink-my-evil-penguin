require "application_system_test_case"

class BrowseTest < ApplicationSystemTestCase
  setup do
    now = Time.current
    { "Big (2001)" => 50, "Small (2002)" => 5 }.each_with_index do |(title, gb), i|
      MediaFile.create!(path: "/data/movies/#{title}/#{title}.mkv", library: "movie", size: gb * 1_000_000_000, inode: i + 1,
                        mtime: now, scanned_at: now, duration: 7200, container: "mkv", probe: { "streams" => [] })
    end
    sign_in users(:member)
  end

  test "keyboard: open a library, select with space, plan with p" do
    visit browse_path(path: "/data/movies")
    assert_selector "tbody tr.bg-base-300"
    assert_text "Big (2001)"
    page.execute_script("localStorage.clear()")

    press(:space)
    assert_text "1 file selected"
    press("j", :space)
    assert_text "2 files selected"
    press(:escape)
    assert_no_text "selected ·"

    press("k", :enter)
    assert_current_path browse_path(path: "/data/movies/Big (2001)")
    assert_text "Big (2001).mkv"
    press(:backspace)
    assert_current_path browse_path(path: "/data/movies")

    press(:space, "p")
    assert_text "Plan shrink"
    assert_text "Big (2001).mkv"
  end

  test "mouse: ticking a checkbox selects, and the selection survives moving between folders" do
    visit browse_path(path: "/data/movies")
    assert_selector "tbody tr.bg-base-300"
    page.execute_script("localStorage.clear()")
    page.execute_script("arguments[0].click()", all("tbody input[type=checkbox]").last)
    assert_text "1 file selected"
    click_on "All libraries"
    assert_text "1 file selected"
  end

  test "replace from the tray only with exactly one file selected" do
    visit browse_path(path: "/data/movies")
    assert_selector "tbody tr.bg-base-300"
    assert_text "Big (2001)"
    page.execute_script("localStorage.clear()")
    press(:space, "j", :space)
    assert_text "2 files selected"
    assert_selector "a.btn-disabled", text: "Replace…"

    press(:space)
    assert_text "1 file selected"
    big = MediaFile.find_by!(path: "/data/movies/Big (2001)/Big (2001).mkv")
    link = find("a:not(.btn-disabled)", text: "Replace…")
    assert_equal new_replacement_path(media_file_id: big.id), URI(link[:href]).request_uri
    visit link[:href]
    assert_text "Replace Big (2001).mkv"
  end
end
