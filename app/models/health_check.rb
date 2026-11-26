# Latest result of each health check (SPEC §6). Written by the worker (and by the Test buttons);
# the web UI only reads it.
class HealthCheck < ApplicationRecord
  STATUSES = %w[ok warn fail skipped].freeze
  STALE_AFTER = 3.minutes

  validates :status, inclusion: { in: STATUSES }

  def self.record(key, result)
    find_or_initialize_by(key: key).update!(
      status: result.status, message: result.message, fix: result.fix, details: result.details, checked_at: Time.current
    )
  end

  # The worker writes its row on every run, so an old row means the worker is down.
  def self.worker_alive? = where(key: "worker").where(checked_at: STALE_AFTER.ago..).exists?

  def self.overall
    return "fail" unless worker_alive?
    statuses = pluck(:status)
    if statuses.include?("fail") then "fail"
    elsif statuses.include?("warn") then "warn"
    elsif statuses.include?("ok") then "ok"
    else "skipped"
    end
  end

  def self.storage_offline? = where(key: "storage", status: "fail").exists?
end
