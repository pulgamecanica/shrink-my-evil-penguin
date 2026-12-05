# frozen_string_literal: true

require_relative "production"

# Stand-ins for what Ruby on Wasm lacks (bcrypt, socket, io/wait); the app's network code loads but never connects
$LOAD_PATH.unshift File.expand_path("../../lib/wasm", __dir__)
require "socket"
require "openssl"
require "net/http"
# The browser's WASI file system answers readable? false for files it reads fine; send_file checks it
File.singleton_class.prepend(Module.new { def readable?(path) = exist?(path) })
OpenSSL::SSL = Module.new.tap { _1.const_set(:SSLError, Class.new(OpenSSL::OpenSSLError)) } unless defined?(OpenSSL::SSL)

PLAYGROUND_ADMIN = { email_address: "admin@example.com", password: "password" }.freeze
# Played straight from the playground's static files; Subtitle Studio normally streams from Jellyfin
PLAYGROUND_VIDEOS = { "/data/movies/Penguin Planet (2026)/Penguin Planet (2026).mp4" => "demo/penguin-planet.mp4" }.freeze

ActiveSupport::Notifications.subscribe("load_config_initializer.railties") { |*, payload| puts "Loading #{File.basename(payload[:initializer])}" }

require "playground_prefix"

Rails.application.configure do
  config.relative_url_root = ENV["PLAYGROUND_PREFIX"].presence
  config.middleware.insert_before 0, PlaygroundPrefix, ENV["PLAYGROUND_PREFIX"]

  config.enable_reloading = false

  config.assume_ssl = false
  config.force_ssl  = false

  # FIXME: Tags are not being reset right now
  config.log_tags = []

  if ENV["DEBUG"] == "1"
    config.consider_all_requests_local = true
    config.action_dispatch.show_exceptions = :none
    config.log_level = :debug
    config.logger = Logger.new($stdout)
  end

  config.cache_store = :memory_store

  if config.respond_to?(:active_job)
    # Jobs wait in the primary database for a worker that never comes (no ffmpeg or media disk in a browser);
    # Mission Control at /admin/jobs lists them
    config.active_job.queue_adapter = :solid_queue
    config.solid_queue.connects_to = nil
  end

  if config.respond_to?(:action_mailer)
    config.action_mailer.delivery_method = :null
  end

  if config.respond_to?(:active_storage)
    config.active_storage.variant_processor = :null
  end

  # Do not use the same secret key base in a local app (for security reasons)
  config.secret_key_base = "wasm-secret"
  # Use a different session cookie name to avoid conflicts
  config.session_store :cookie_store, key: "_local_session"
end
