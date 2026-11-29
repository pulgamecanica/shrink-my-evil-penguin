class RefreshStage < Stage
  def call
    integration = Integration.for(:jellyfin)
    return shrink.event!("Jellyfin isn't configured: it picks the change up at its next library scan.") unless integration.active?

    prefix = Config.get(:jellyfin_path_prefix)
    root = Config.get(:media_root)
    jellyfin = ->(path) { path.sub(/\A#{Regexp.escape(root)}/, prefix) }
    updates = shrink.renames? ? { jellyfin.(shrink.old_path) => "Deleted", jellyfin.(shrink.target_path) => "Created" } : { jellyfin.(shrink.target_path) => "Modified" }
    integration.client.media_updated(updates)
    shrink.event!("Asked Jellyfin to refresh #{updates.keys.join(' and ')}.")
  end
end
