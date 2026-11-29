class HealthController < ApplicationController
  def show
    @rows = HealthCheck.all.index_by(&:key)
    @checks = Check.all.group_by(&:group)
    requested = Setting[:health_requested]
    @requested_at = requested && Time.iso8601(requested)
    @requested_at = nil if @requested_at && @rows.values.map(&:checked_at).max.to_i >= @requested_at.to_i
  end

  def run
    Setting[:health_requested] = Time.current.iso8601
    RunHealthChecksJob.perform_later
    redirect_to health_path
  end
end
