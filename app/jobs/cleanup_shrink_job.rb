# Removes what a finished or cancelled shrink left behind: scratch, the result on the media disk, its lock.
# The library file itself is never touched here.
class CleanupShrinkJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  def perform(shrink)
    FileUtils.rm_rf(shrink.work_dir) # ponytail: scratch is per machine; a shrink is always cleaned where it ran
    Probe.run("rm", "-f", shrink.tmp_path, "#{shrink.tmp_path}.part", timeout: 30)
    _, owner = Probe.run("cat", File.join(shrink.lock_dir, "owner"), timeout: 30)
    Probe.run("rm", "-rf", shrink.lock_dir, timeout: 30) if owner.strip == shrink.lock_owner
    shrink.update!(finished_at: shrink.finished_at || Time.current)
    shrink.broadcast
  rescue Probe::Timeout
    retry_job(wait: 5.minutes)
  end
end
