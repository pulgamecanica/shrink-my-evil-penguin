class JellyfinClient < ApiClient
  def test! = get_json("/System/Info", auth).fetch("Version")

  def media_updated(updates) = send_json(:post, "/Library/Media/Updated", { Updates: updates.map { { Path: _1, UpdateType: _2 } } }, auth)

  def item_id(path, title:, series: nil)
    items = if series
      search("Series", series).flat_map { get_json("/Shows/#{_1['Id']}/Episodes?Fields=Path", auth).fetch("Items", []) }
    else
      search("Movie", title)
    end
    items.find { _1["Path"] == path }&.dig("Id")
  end

  def external_subtitles(item_id)
    item = get_json("/Items?#{{ Ids: item_id, Fields: 'MediaStreams' }.to_query}", auth).fetch("Items", []).first
    Array(item&.dig("MediaStreams")).select { _1["Type"] == "Subtitle" && _1["IsExternal"] }
  end

  def video(item_id, rest, query)
    res = request(Net::HTTP::Get.new(uri("/Videos/#{item_id}/#{rest}#{"?#{query}" if query.present?}"), auth), read_timeout: 60)
    [ res.body, res["Content-Type"] ]
  end

  def subtitle(item_id, index)
    request(Net::HTTP::Get.new(uri("/Videos/#{item_id}/#{item_id}/Subtitles/#{index}/0/Stream.srt"), auth), read_timeout: 1800).body.force_encoding(Encoding::UTF_8)
  end

  def audio(item_id, session, sample_rate:, &block)
    query = { AudioCodec: "pcm_s16le", AudioSampleRate: sample_rate, AudioChannels: 1, MaxAudioChannels: 1, Static: false,
              DeviceId: "smep-studio", PlaySessionId: session }.to_query
    req = Net::HTTP::Get.new(uri("/Audio/#{item_id}/stream.wav?#{query}"), auth)
    Net::HTTP.start(req.uri.host, req.uri.port, use_ssl: req.uri.scheme == "https", open_timeout: TIMEOUT, read_timeout: 300) do |http|
      http.request(req) do |res|
        raise Error.new(error_message(res), status: res.code.to_i) unless res.is_a?(Net::HTTPSuccess)
        res.read_body(&block)
      end
    end
  rescue *NETWORK_ERRORS => e
    raise Error, "#{e.class.name.demodulize}: #{e.message}"
  ensure
    stop_encoding("smep-studio", session) rescue nil
  end

  def stop_encoding(device_id, play_session_id)
    delete("/Videos/ActiveEncodings?#{{ DeviceId: device_id, PlaySessionId: play_session_id }.to_query}", auth)
  end

  private
    def auth = { "Authorization" => %(MediaBrowser Token="#{secret('api_key')}") }

    def search(type, term)
      get_json("/Items?#{{ Recursive: true, IncludeItemTypes: type, Fields: 'Path', SearchTerm: term }.to_query}", auth).fetch("Items", [])
    end
end
