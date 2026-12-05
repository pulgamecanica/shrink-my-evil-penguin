source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4", ">= 8.1.4.1", group: %i[ default wasm ]
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft", group: %i[ default wasm ]
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails", group: %i[ default wasm ]
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails", group: %i[ default wasm ]
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails", group: %i[ default wasm ]
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# No zoneinfo files on Windows or in a browser (the playground)
gem "tzinfo-data", group: %i[ default wasm ]

# Database-backed Active Job and Action Cable (no Solid Cache: nothing needs it)
gem "solid_queue", group: %i[ default wasm ]
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Loads .env in development (compose passes it to the containers in production)
  gem "dotenv"
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

# Job dashboard at /admin/jobs
gem "mission_control-jobs", group: %i[ default wasm ]

group :test do
  gem "webmock"
  # Browser tests for the JavaScript pages (headless Chrome)
  gem "capybara"
  gem "selenium-webdriver"
end

gem "kramdown", "~> 2.6", group: %i[ default wasm ]
gem "kramdown-parser-gfm", "~> 1.1", group: %i[ default wasm ]

gem "wasmify-rails", "~> 0.5", group: %i[ development wasm ]
