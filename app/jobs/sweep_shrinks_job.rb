class SweepShrinksJob < ApplicationJob
  queue_as :default

  def perform
    Shrink.where(status: "running").where(updated_at: ...15.minutes.ago).find_each do |shrink|
      shrink.update!(status: "queued")
      shrink.event!("The worker stopped during #{shrink.stage}; restarting that stage.", level: "warn")
      AdvanceShrinkJob.set(queue: Shrink.lane(shrink.stage)).perform_later(shrink, shrink.stage)
    end
    Dir.glob("#{Shrink::UPLOADS}/*").each { FileUtils.rm_rf(_1) if File.mtime(_1) < 2.days.ago }
  end
end
