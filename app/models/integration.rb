# One external service (SPEC §5.1). Each field resolves ENV["SMEP_<KIND>_<FIELD>"] first, then the database.
# Secrets are encrypted at rest; a row that can't be decrypted (lost secret key) reads as empty, never crashes.
class Integration < ApplicationRecord
  KINDS = {
    "radarr" => { port: 7878, name: "Radarr", secrets: %w[api_key],
                  unlocks: "Original language of movies, and removing a movie from Radarr after its shrink." },
    "sonarr" => { port: 8989, name: "Sonarr", secrets: %w[api_key],
                  unlocks: "Original language of shows, and unmonitoring shrunk episodes." },
    "qbittorrent" => { port: 8080, name: "qBittorrent", secrets: %w[username password], optional_secrets: true,
                       unlocks: "Finding the torrent behind a file and deleting it, which is what frees the space." },
    "seerr" => { port: 5055, name: "Seerr", secrets: %w[api_key],
                 unlocks: "Showing who requested a title (read-only; requests are never changed)." },
    "jellyfin" => { port: 8096, name: "Jellyfin", secrets: %w[api_key],
                    unlocks: "Refreshing the library right after a swap, and the final audit." }
  }.freeze

  serialize :credentials, coder: JSON
  encrypts :credentials

  validates :kind, inclusion: { in: KINDS.keys }, uniqueness: true
  validate { errors.add(:url, "must start with http:// or https://") if url.present? && !url.match?(%r{\Ahttps?://}) }

  def self.for(kind) = find_or_initialize_by(kind: kind.to_s)
  def self.all_kinds = KINDS.keys.map { self.for(_1) }

  def meta = KINDS.fetch(kind)
  def name = meta[:name]
  def fields = [ "url", *meta[:secrets] ]
  def secret?(field) = meta[:secrets].include?(field)

  def env_value(field) = ENV["SMEP_#{kind.upcase}_#{field.upcase}"].presence
  def locked?(field) = env_value(field).present?

  def value(field)
    env_value(field) || (field == "url" ? url : saved_secrets[field]).presence
  end

  def configured?
    value("url").present? && (meta[:optional_secrets] || meta[:secrets].all? { value(_1) })
  end

  def active? = enabled? && configured?

  def credentials_unreadable?
    saved_secrets
    @unreadable
  end

  # Blank secret fields keep what is saved (secrets are never sent back to the browser).
  def assign_form(params)
    self.url = params[:url].to_s.strip if params.key?(:url) && !locked?("url")
    self.enabled = params[:enabled] unless params[:enabled].nil?
    new_secrets = meta[:secrets].to_h { [ _1, params[_1].to_s.strip ] }.compact_blank
    self.credentials = (credentials_unreadable? ? {} : saved_secrets).merge(new_secrets)
  end

  def client = "#{kind.camelize}Client".constantize.new(self)
  def health = HealthCheck.find_by(key: check_key)
  def check_key = "integration:#{kind}"

  private
    def saved_secrets
      credentials || {}
    rescue ActiveRecord::Encryption::Errors::Decryption
      @unreadable = true
      {}
    end
end
