require "net/http"

# Small Net::HTTP wrapper shared by the service clients: base URL (with optional path prefix),
# explicit timeouts, and one error class for anything that went wrong.
class ApiClient
  Error = Class.new(StandardError)
  TIMEOUT = 10

  NETWORK_ERRORS = [ SocketError, SystemCallError, IOError, Net::OpenTimeout, Net::ReadTimeout,
                     OpenSSL::SSL::SSLError, URI::InvalidURIError ].freeze

  attr_reader :integration

  def initialize(integration)
    @integration = integration
  end

  # Returns the service version; raises Error when the URL, network or credentials are wrong.
  def test! = raise(NotImplementedError)

  private
    def get(path, headers = {}) = request(Net::HTTP::Get.new(uri(path), headers))

    def post_form(path, form, headers = {})
      req = Net::HTTP::Post.new(uri(path), headers)
      req.set_form_data(form)
      request(req)
    end

    def get_json(path, headers = {}) = JSON.parse(get(path, headers).body)

    def request(req, attempts: 2)
      u = req.uri
      res = Net::HTTP.start(u.host, u.port, use_ssl: u.scheme == "https", open_timeout: TIMEOUT, read_timeout: TIMEOUT) do
        _1.request(req)
      end
      raise Error, error_message(res) unless res.is_a?(Net::HTTPSuccess)
      res
    rescue *NETWORK_ERRORS => e
      retry if req.is_a?(Net::HTTP::Get) && (attempts -= 1).positive? # one retry for a blip on reads
      raise Error, "#{e.class.name.demodulize}: #{e.message}"
    rescue JSON::ParserError
      raise Error, "Unexpected response (not JSON). Is the URL pointing at the right service?"
    end

    def error_message(res)
      case res.code.to_i
      when 401, 403 then "#{res.code} #{res.message}: the key or login was rejected"
      when 404 then "404 Not Found: wrong URL or path prefix?"
      else "#{res.code} #{res.message}"
      end
    end

    def base_url = integration.value("url").to_s
    def secret(field) = integration.value(field)

    def uri(path) = URI.join(base_url.chomp("/") + "/", path.delete_prefix("/"))
end
