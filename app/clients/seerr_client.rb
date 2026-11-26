class SeerrClient < ApiClient
  def test!
    get_json("/api/v1/auth/me", auth) # proves the key works; /status alone is public
    get_json("/api/v1/status").fetch("version")
  end

  # Every request, newest first, across all pages.
  def requests
    (0..).step(100).lazy.map { get_json("/api/v1/request?take=100&skip=#{_1}&filter=all&sort=added", auth)["results"] }
         .take_while(&:present?).flat_map(&:itself).to_a
  end

  private
    def auth = { "X-Api-Key" => secret("api_key").to_s }
end
