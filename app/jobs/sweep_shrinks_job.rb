# A running shrink reports progress every few seconds. One that has been silent for 15 minutes lost its
# worker (container restart, crash): put it back in the queue at the same stage.
class SweepShrinksJob < ApplicationJob
  queue_as :default

  def perform
    Shrink.where(status: "running").where(updated_at: ...15.minutes.ago).find_each do |shrink|
      shrink.update!(status: "queued")
      shrink.event!("The worker stopped during #{shrink.stage}; restarting that stage.", level: "warn")
      AdvanceShrinkJob.set(queue: Shrink.lane(shrink.stage)).perform_later(shrink, shrink.stage)
    end
  end
end
