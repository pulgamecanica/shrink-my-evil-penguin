Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)

  begin
    if User.none?
      message = "Setup: open /onboarding?token=#{SetupToken.value} on this app to create the admin account."
      Rails.logger.info(message)
      $stdout.puts(message) unless Rails.env.production?
    end
  rescue ActiveRecord::ActiveRecordError
  end
end
