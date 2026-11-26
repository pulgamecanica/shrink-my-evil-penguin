class JellyfinClient < ApiClient
  def test! = get_json("/System/Info", auth).fetch("Version")

  # Tells Jellyfin one file changed, so it re-reads it now instead of at the next library scan.
  def media_updated(path) = send_json(:post, "/Library/Media/Updated", { Updates: [ { Path: path, UpdateType: "Modified" } ] }, auth)

  private
    def auth = { "Authorization" => %(MediaBrowser Token="#{secret('api_key')}") }
end
