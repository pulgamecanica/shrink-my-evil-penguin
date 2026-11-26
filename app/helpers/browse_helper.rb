module BrowseHelper
  # Path segments from the library root down to the current folder, for breadcrumbs.
  def browse_crumbs(root, path)
    rel = path.delete_prefix(root).delete_prefix("/")
    rel.split("/").each_with_object([ [ File.basename(root), root ] ]) { |seg, crumbs| crumbs << [ seg, "#{crumbs.last.last}/#{seg}" ] }
  end

  def parent_browse_path(root, path)
    return root_path if path.nil? || path == root
    browse_path(path: File.dirname(path))
  end

  # Audio badge: green = the default preset keeps it, amber = it would be removed, gray = no language tag.
  # The original language (from Radarr/Sonarr) is bold and kept when the preset keeps originals.
  def audio_badge(lang, preset, original)
    is_original = lang == original
    kept = preset.nil? || preset.keep_langs.include?(lang) || (is_original && preset.keep_original_lang)
    css = if lang == "und" then "badge-ghost"
    elsif kept then "badge-success"
    else "badge-warning"
    end
    tag.span(lang, class: "badge badge-xs badge-soft #{css} #{'font-bold' if is_original}",
                   title: [ ("original language" if is_original), (kept ? "kept" : "would be removed") ].compact.join(", "))
  end

  # Small service logo: full colour when matched, faded when not.
  def service_mark(kind, matched, title)
    image_tag("services/#{kind}.svg", alt: kind, title:, class: "size-4 inline #{'opacity-25 grayscale' unless matched}")
  end
end
