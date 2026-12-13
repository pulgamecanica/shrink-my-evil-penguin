# The worker pushes each network sample (every Telemetry::EVERY seconds) to the open pages
class TelemetryChannel < ActionCable::Channel::Base
  def subscribed = stream_from("telemetry")
end
