# Runs one stage of a shrink, then queues the next stage on its lane (SPEC §8).
# Duplicate deliveries do nothing: the job only runs a stage the shrink is actually waiting on.
class AdvanceShrinkJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(shrink, stage)
    return unless shrink.stage == stage && shrink.status.in?(Shrink::RUNNABLE)

    shrink.update!(status: "running", worker_host: Socket.gethostname, error: nil, started_at: shrink.started_at || Time.current)
    shrink.event!("Started #{stage} on #{Socket.gethostname}.")
    shrink.broadcast
    Stage.for(stage).new(shrink).call
    advance(shrink)
  rescue Probe::Timeout => e
    shrink.update!(status: "waiting_storage", error: e.message)
    shrink.event!("Storage not answering; retrying in a minute. (#{e.message})", level: "warn")
    self.class.set(queue: Shrink.lane(stage), wait: 1.minute).perform_later(shrink, stage)
  rescue Runner::Cancelled
    CleanupShrinkJob.perform_later(shrink)
  rescue Stage::Stale => e
    finish(shrink, "stale", e.message)
  rescue Stage::NoGain => e
    finish(shrink, "no_gain", e.message)
  rescue Stage::Failure, Runner::Failed => e
    shrink.update!(status: "needs_attention", error: e.message)
    shrink.event!(e.message, level: "error")
  ensure
    shrink&.broadcast
  end

  private
    def advance(shrink)
      stages = Shrink::STAGES.keys
      next_stage = stages[stages.index(shrink.stage) + 1]
      if next_stage
        shrink.update!(stage: next_stage, status: "queued", progress: 0, eta_seconds: nil, detail: nil)
        self.class.set(queue: Shrink.lane(next_stage)).perform_later(shrink, next_stage)
      else
        shrink.update!(status: "ready", progress: 1, eta_seconds: nil, detail: nil)
        shrink.event!("Ready: the shrunk file waits on the media disk for the swap.")
      end
    end

    def finish(shrink, status, message)
      shrink.update!(status:, error: message, finished_at: Time.current)
      shrink.event!(message, level: "warn")
      CleanupShrinkJob.perform_later(shrink)
    end
end
