class TelemetryController < ApplicationController
  def show = render(json: Telemetry.current)
end
