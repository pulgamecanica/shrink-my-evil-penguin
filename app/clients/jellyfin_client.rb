class JellyfinClient < ApiClient
  def test! = get_json("/System/Info", auth).fetch("Version")

  def media_updated(updates) = send_json(:post, "/Library/Media/Updated", { Updates: updates.map { { Path: _1, UpdateType: _2 } } }, auth)

  private
    def auth = { "Authorization" => %(MediaBrowser Token="#{secret('api_key')}") }
end
