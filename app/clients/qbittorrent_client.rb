class QbittorrentClient < ApiClient
  def test! = get("/api/v2/app/version", session_headers).body.strip
  def torrents = get_json("/api/v2/torrents/info", session_headers)
  def torrent(hash) = get_json("/api/v2/torrents/info?hashes=#{hash}", session_headers).first

  def delete_with_files(hash) = post_form("/api/v2/torrents/delete", { hashes: hash, deleteFiles: "true" }, session_headers)

  private
    def session_headers
      @session_headers ||= login
    end

    def login
      headers = { "Referer" => base_url }
      return headers if secret("username").blank?

      res = post_form("/api/v2/auth/login", { username: secret("username"), password: secret("password").to_s }, headers)
      cookie = res["set-cookie"].to_s[/\b\w*SID\w*=[^;]+/]
      raise Error, "Login rejected: wrong username or password" if cookie.nil? || res.body.to_s.strip == "Fails."
      headers.merge("Cookie" => cookie)
    end
end
