class RunHealthChecksJob < ApplicationJob
  queue_as :default
  limits_concurrency to: 1, key: "health_checks", duration: 5.minutes

  def perform
    storage_ok = true
    Check.all.each do |check|
      result = check.run!(storage_ok:)
      storage_ok = result.status == "ok" if check.key == "storage"
    end
    Turbo::StreamsChannel.broadcast_refresh_to(:health)
  end
end
