class HealthController < ApplicationController
  def show
    @rows = HealthCheck.all.index_by(&:key)
    @checks = Check.all.group_by(&:group)
  end

  def run
    RunHealthChecksJob.perform_later
    redirect_to health_path, notice: "Checks queued; the page updates when they finish."
  end
end
