# The jobs process (the worker, next to the media disk) samples the network for the Appearance network display.
SolidQueue.on_start { Telemetry.start } unless Rails.env.test?
