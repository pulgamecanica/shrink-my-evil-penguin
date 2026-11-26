# Radarr: delete the movie (files kept, import exclusion added). Sonarr: unmonitor this file's episodes.
# Done first, so neither can react to the file changing. Safe to repeat: "already gone" counts as done.
class UntrackStage < Stage
  def call
    file = shrink.media_file
    integration = Integration.for(shrink.movie? ? :radarr : :sonarr)
    return shrink.event!("#{integration.name} isn't configured: skipped.", level: "warn") unless integration.active?
    return shrink.event!("Not tracked in #{integration.name}: skipped.", level: "warn") if file.arr_id.nil?

    client = integration.client
    if shrink.movie?
      begin
        client.delete_movie(file.arr_id)
      rescue ApiClient::Error => e
        raise unless e.not_found?
      end
      shrink.event!("Removed from Radarr (files kept, import exclusion added).")
    elsif file.episode_ids.any?
      client.unmonitor_episodes(file.episode_ids)
      shrink.event!("Unmonitored #{file.episode_ids.size} episode(s) in Sonarr.")
    else
      shrink.event!("No Sonarr episodes linked to this file: skipped.", level: "warn")
    end
  end
end
