Rails.application.config.after_initialize do
  generator = Rails.application.key_generator
  derive = ->(purpose) { generator.generate_key("smep active record encryption #{purpose}", 32).unpack1("H*") }
  ActiveRecord::Encryption.configure(
    primary_key: derive.("primary key"),
    deterministic_key: derive.("deterministic key"),
    key_derivation_salt: derive.("key derivation salt")
  )
end
