# One per service; also what the "Test" button on an integration card runs.
class IntegrationCheck < Check
  def initialize(kind) = @integration = Integration.for(kind)

  def key = @integration.check_key
  def title = @integration.name
  def group = "Integrations"

  def call
    return skip("Not configured") unless @integration.configured?
    return skip("Marked as not used") unless @integration.enabled?
    if @integration.credentials_unreadable?
      return failure("The saved secret can't be decrypted (the app's secret key changed).", fix: "Re-enter it in Settings → Integrations.")
    end

    version = @integration.client.test!
    pass("Connected · #{version}", details: { version: })
  rescue ApiClient::Error => e
    failure(e.message, fix: "Check the URL and credentials in Settings → Integrations.")
  end
end
