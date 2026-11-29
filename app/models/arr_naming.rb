module ArrNaming
  module_function

  def target_name(shrink)
    current = File.basename(shrink.old_path)
    keep = "#{File.basename(current, '.*')}.#{shrink.target_ext}"
    integration = Integration.for(shrink.movie? ? :radarr : :sonarr)
    return keep unless shrink.operation.settings.fetch("rename", true) && integration.active? && shrink.media_file.arr_id

    base = basename(integration.client, movie: shrink.movie?, current:, upload: File.basename(shrink.replacement_path))
    base ? "#{base}.#{shrink.target_ext}" : keep
  rescue ApiClient::Error => e
    shrink.event!("Couldn't ask #{integration.name} how to name it (#{e.message}); keeping the current name.", level: "warn")
    keep
  end

  def basename(client, movie:, current:, upload:)
    naming = client.naming
    format = naming[movie ? "standardMovieFormat" : "standardEpisodeFormat"].to_s
    return nil unless naming[movie ? "renameMovies" : "renameEpisodes"] && format.match?(/\{Quality (Full|Title)\}/)

    full = format.include?("{Quality Full}")
    old_quality = quality(client.parse(current), full:)
    new_quality = quality(client.parse(upload), full:)
    base = File.basename(current, ".*")
    at = old_quality && new_quality && base.rindex(old_quality)
    return nil unless at

    base[0...at] + new_quality + base[(at + old_quality.size)..]
  end

  def quality(parsed, full:)
    q = (parsed["parsedMovieInfo"] || parsed["parsedEpisodeInfo"] || {})["quality"] || {}
    name = q.dig("quality", "name").presence or return nil
    return name unless full

    revision = q["revision"] || {}
    words = [ ("REAL" if revision["real"].to_i.positive?), (revision["isRepack"] ? "REPACK" : ("Proper" if revision["version"].to_i > 1)) ]
    [ name, *words.compact ].join(" ")
  end
end
