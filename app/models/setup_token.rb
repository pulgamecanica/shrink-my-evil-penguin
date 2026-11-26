# Token required to create the first (admin) account. Derived from the secret key, so web and worker agree
# without storing it anywhere; SMEP_SETUP_TOKEN overrides it.
module SetupToken
  module_function

  def value
    ENV["SMEP_SETUP_TOKEN"].presence ||
      Base64.urlsafe_encode64(Rails.application.key_generator.generate_key("smep setup token", 18), padding: false)
  end

  def valid?(token) = token.present? && ActiveSupport::SecurityUtils.secure_compare(token.to_s, value)
end
