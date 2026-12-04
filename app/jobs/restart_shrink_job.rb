class RestartShrinkJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  def perform(shrink)
    return unless shrink.stage == "preflight" && shrink.status == "queued"

    FileUtils.rm_rf(shrink.work_dir)
    Probe.run("rm", "-f", shrink.tmp_path, "#{shrink.tmp_path}.part", timeout: 30)
    _, owner = Probe.run("cat", File.join(shrink.lock_dir, "owner"), timeout: 30)
    Probe.run("rm", "-rf", shrink.lock_dir, timeout: 30) if shrink.stale_lock?(owner)
    AdvanceShrinkJob.set(queue: Shrink.lane("preflight")).perform_later(shrink, "preflight")
  rescue Probe::Timeout
    retry_job(wait: 1.minute)
  end
end
