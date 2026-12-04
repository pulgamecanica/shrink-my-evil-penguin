require "test_helper"

class ShrinksControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:admin)
    now = Time.current
    operation = Operation.create!(user: users(:admin), media_file_ids: [ 1 ], status: "confirmed")
    @shrinks = 2.times.map do |i|
      file = MediaFile.create!(path: "/data/movies/M#{i}.mkv", library: "movie", size: 10, inode: i + 1, mtime: now, scanned_at: now)
      operation.shrinks.create!(media_file: file, stage: "recheck", status: "needs_attention", error: "This machine no longer holds the lock (smep shrink-22).")
    end
  end

  test "needs attention offers restart and a bulk action" do
    get shrinks_path
    assert_select "button", text: "Restart", count: 2
    assert_select "form#bulk-shrinks select[name=act]"
    assert_select "input[name='ids[]'][form=bulk-shrinks]", count: 2
  end

  test "bulk restart and cancel" do
    assert_enqueued_jobs 2, only: RestartShrinkJob do
      post bulk_shrinks_path, params: { act: "restart", ids: @shrinks.map(&:id) }
    end
    assert_equal %w[preflight preflight], @shrinks.map { _1.reload.stage }

    post bulk_shrinks_path, params: { act: "cancel", ids: [ @shrinks.first.id ] }
    assert_equal %w[cancelled queued], @shrinks.map { _1.reload.status }
  end
end
