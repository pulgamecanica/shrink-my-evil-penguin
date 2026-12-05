# Playground-only stand-in: bcrypt's C extension miscompiles to Wasm (bf_init_key fails validation).
# ponytail: unsalted SHA-256, fine for demo users in a browser tab; never load outside RAILS_ENV=wasm
require "digest"

module BCrypt
  module Engine
    MIN_COST = 4
    def self.cost = MIN_COST
  end

  class Password < String
    def self.create(secret, cost: nil) = new("wasm$#{Digest::SHA256.hexdigest(secret.to_s)}")
    def is_password?(secret) = self == self.class.create(secret)
    def salt = "wasm"
  end
end
