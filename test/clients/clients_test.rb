require "test_helper"

class ClientsTest < ActiveSupport::TestCase
  def integration(kind, **fields)
    Integration.for(kind).tap { _1.assign_form(ActionController::Parameters.new(fields).permit!) }
  end

  test "radarr returns its version and sends the key" do
    stub_request(:get, "http://radarr:7878/api/v3/system/status").with(headers: { "X-Api-Key" => "k" })
      .to_return(body: { version: "5.20.0" }.to_json)
    assert_equal "5.20.0", integration(:radarr, url: "http://radarr:7878", api_key: "k").client.test!
  end

  test "keeps a path prefix in the base URL" do
    stub_request(:get, "http://host/sonarr/api/v3/system/status").to_return(body: { version: "4.0" }.to_json)
    assert_equal "4.0", integration(:sonarr, url: "http://host/sonarr/", api_key: "k").client.test!
  end

  test "a rejected key is a readable error" do
    stub_request(:get, "http://radarr:7878/api/v3/system/status").to_return(status: 401)
    error = assert_raises(ApiClient::Error) { integration(:radarr, url: "http://radarr:7878", api_key: "bad").client.test! }
    assert_match "rejected", error.message
  end

  test "network errors become ApiClient::Error" do
    stub_request(:get, "http://radarr:7878/api/v3/system/status").to_raise(Errno::ECONNREFUSED)
    assert_raises(ApiClient::Error) { integration(:radarr, url: "http://radarr:7878", api_key: "k").client.test! }
  end

  test "qbittorrent logs in with a cookie" do
    stub_request(:post, "http://qbit:8080/api/v2/auth/login").to_return(body: "Ok.", headers: { "Set-Cookie" => "SID=abc; HttpOnly" })
    stub_request(:get, "http://qbit:8080/api/v2/app/version").with(headers: { "Cookie" => "SID=abc" }).to_return(body: "v5.0.3")
    assert_equal "v5.0.3", integration(:qbittorrent, url: "http://qbit:8080", username: "u", password: "p").client.test!
  end

  test "qbittorrent 5.x answers 204 with a per-port cookie" do
    stub_request(:post, "http://qbit:8090/api/v2/auth/login").to_return(status: 204, headers: { "Set-Cookie" => "QBT_SID_8090=xyz; HttpOnly; path=/" })
    stub_request(:get, "http://qbit:8090/api/v2/app/version").with(headers: { "Cookie" => "QBT_SID_8090=xyz" }).to_return(body: "v5.1.2")
    assert_equal "v5.1.2", integration(:qbittorrent, url: "http://qbit:8090", username: "u", password: "p").client.test!
  end

  test "qbittorrent wrong password" do
    stub_request(:post, "http://qbit:8080/api/v2/auth/login").to_return(body: "Fails.")
    assert_raises(ApiClient::Error) { integration(:qbittorrent, url: "http://qbit:8080", username: "u", password: "x").client.test! }
  end

  test "jellyfin and seerr" do
    stub_request(:get, "http://jf:8096/System/Info").to_return(body: { Version: "10.11.3" }.to_json)
    assert_equal "10.11.3", integration(:jellyfin, url: "http://jf:8096", api_key: "k").client.test!

    stub_request(:get, "http://seerr:5055/api/v1/auth/me").to_return(body: { id: 1 }.to_json)
    stub_request(:get, "http://seerr:5055/api/v1/status").to_return(body: { version: "3.0.0" }.to_json)
    assert_equal "3.0.0", integration(:seerr, url: "http://seerr:5055", api_key: "k").client.test!
  end
end
