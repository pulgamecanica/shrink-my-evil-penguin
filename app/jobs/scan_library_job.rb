class ScanLibraryJob < ApplicationJob
  queue_as :default
  limits_concurrency to: 1, key: "library_scan", duration: 2.hours

  # force: the Rescan button. The hourly recurring run only scans once the interval has passed.
  def perform(force: false)
    return unless force || due?
    return if HealthCheck.storage_offline?

    LibraryScan.new.run
    Setting[:match] = LibraryMatch.new.run.merge("finished" => Time.current.iso8601)
    Turbo::StreamsChannel.broadcast_refresh_to(:library)
  end

  private
    def due?
      finished = Setting[:scan]&.dig("finished")
      finished.blank? || Time.iso8601(finished) < Config.get(:scan_interval_hours).hours.ago
    end
end
