# Radarr and Sonarr report paths as they see them; the worker must see the same paths (both mount /data).
class ArrPathsCheck < Check
  def title = "Radarr/Sonarr paths visible"
  def group = "Integrations"
  def needs_storage? = true

  def call
    arrs = %w[radarr sonarr].map { Integration.for(_1) }.select(&:active?)
    return skip("Radarr and Sonarr not configured") if arrs.empty?

    folders = arrs.flat_map { |i| i.client.root_folders.map { [ i.name, _1 ] } }
    missing = folders.reject { |_, path| Probe.run("test", "-d", path).first }
    return pass("All root folders visible: #{folders.map(&:last).join(', ')}") if missing.empty?

    failure("Not visible here: #{missing.map { "#{_1}: #{_2}" }.join(', ')}",
            fix: "Mount the media at the same path the *arrs use (/data → /data).")
  rescue ApiClient::Error => e
    skip("Couldn't ask Radarr/Sonarr (#{e.message})")
  end
end
