class ScanLibraryJob < ApplicationJob
  queue_as :default
  limits_concurrency to: 1, key: "library_scan", duration: 2.hours

  def perform(force: false)
    return unless force || due?
    if HealthCheck.storage_offline?
      return scan_state!("state" => "idle", "skipped" => "the media disk is offline", "skipped_at" => Time.current.iso8601)
    end

    LibraryScan.new.run
    scan_state!("state" => "matching")
    Setting[:match] = LibraryMatch.new.run.merge("finished" => Time.current.iso8601)
    scan_state!("state" => "idle")
  rescue => e
    scan_state!("state" => "idle", "error" => Setting[:scan]&.dig("error") || "#{e.class}: #{e.message}", "finished" => Time.current.iso8601)
    raise
  end

  private
    def scan_state!(changes)
      Setting[:scan] = (Setting[:scan] || {}).except("skipped", "skipped_at").merge(changes)
      Turbo::StreamsChannel.broadcast_refresh_to(:library)
    end

    def due?
      finished = Setting[:scan]&.dig("finished")
      finished.blank? || Time.iso8601(finished) < Config.get(:scan_interval_hours).hours.ago
    end
end
