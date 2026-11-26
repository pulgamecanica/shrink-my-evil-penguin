# While no account exists, print the one-time setup link to the web container's log (visible in Coolify).
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)

  begin
    if User.none?
      message = "Setup: open /onboarding?token=#{SetupToken.value} on this app to create the admin account."
      Rails.logger.info(message)
      $stdout.puts(message) unless Rails.env.production? # production already logs to stdout
    end
  rescue ActiveRecord::ActiveRecordError
    # Database not ready yet; the onboarding page explains where to find the link.
  end
end
