class JellyfinClient < ApiClient
  def test! = get_json("/System/Info", auth).fetch("Version")

  private
    def auth = { "Authorization" => %(MediaBrowser Token="#{secret('api_key')}") }
end
