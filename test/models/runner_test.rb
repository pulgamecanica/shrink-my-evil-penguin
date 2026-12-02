require "test_helper"

class RunnerTest < ActiveSupport::TestCase
  test "yields lines split on carriage returns too" do
    lines = []
    Runner.stream("printf", "a\\rb\\nc\\n") { lines << _1 }
    assert_equal %w[a b c], lines
  end

  test "non-zero exit raises with the last output" do
    error = assert_raises(Runner::Failed) { Runner.stream("sh", "-c", "echo boom; exit 3") }
    assert_match "boom", error.message
  end

  test "non-UTF-8 output becomes valid UTF-8 lines" do
    lines = []
    Runner.stream("printf", "\\320\\240\\321\\203\\n\\377x\\n") { lines << _1 }
    assert_equal [ "Ру", "�x" ], lines
  end

  test "the failure message skips ffmpeg progress keys" do
    error = assert_raises(Runner::Failed) { Runner.stream("sh", "-c", "echo real error; echo speed=N/A; echo progress=end; exit 1") }
    assert_equal "`sh` failed: real error", error.message
  end

  test "a silent command is killed after the idle timeout" do
    assert_raises(Probe::Timeout) { Runner.stream("sleep", "10", idle_timeout: 1) }
  end

  test "cancellation kills the command" do
    started = Time.now
    assert_raises(Runner::Cancelled) { Runner.stream("sleep", "30", cancelled: -> { Time.now - started > 1 }) }
    assert_operator Time.now - started, :<, 10
  end
end
