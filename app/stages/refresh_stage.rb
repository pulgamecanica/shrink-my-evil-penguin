# Tells Jellyfin the file changed, so it shows the new codec and size right away.
class RefreshStage < Stage
  def call
    integration = Integration.for(:jellyfin)
    return shrink.event!("Jellyfin isn't configured: it picks the change up at its next library scan.") unless integration.active?

    prefix = Config.get(:jellyfin_path_prefix)
    root = File.dirname(Config.get(:sentinel)) # the media root, e.g. /data
    path = shrink.source_path.sub(/\A#{Regexp.escape(root)}/, prefix)
    integration.client.media_updated(path)
    shrink.event!("Asked Jellyfin to refresh #{path}.")
  end
end
