# Encryption keys for secrets stored in the database (integration API keys), derived from SECRET_KEY_BASE
# so nothing else has to be configured. A changed secret makes old values unreadable, never a crash
# (see Integration#credentials_unreadable?).
Rails.application.config.after_initialize do
  generator = Rails.application.key_generator
  derive = ->(purpose) { generator.generate_key("smep active record encryption #{purpose}", 32).unpack1("H*") }
  ActiveRecord::Encryption.configure(
    primary_key: derive.("primary key"),
    deterministic_key: derive.("deterministic key"),
    key_derivation_salt: derive.("key derivation salt")
  )
end
