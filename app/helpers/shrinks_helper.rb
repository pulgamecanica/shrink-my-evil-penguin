module ShrinksHelper
  STATUS = {
    "queued" => [ "queued", "badge-ghost" ], "running" => [ "running", "badge-info" ],
    "waiting_storage" => [ "waiting for storage", "badge-warning" ], "needs_attention" => [ "needs attention", "badge-error" ],
    "ready" => [ "ready to swap", "badge-success" ], "done" => [ "done", "badge-success" ], "no_gain" => [ "kept original", "badge-ghost" ],
    "stale" => [ "file changed", "badge-warning" ], "cancelled" => [ "cancelled", "badge-ghost" ]
  }.freeze

  def shrink_status_badge(shrink)
    label, css = STATUS.fetch(shrink.status)
    label, css = [ "sound ✓", "badge-success" ] if shrink.status == "done" && shrink.error.blank?
    label, css = [ "done, see audit", "badge-warning" ] if shrink.status == "done" && shrink.error.present?
    tag.span(label, class: "badge badge-sm badge-soft #{css} whitespace-nowrap")
  end

  SWAP_CONFIRM = "This is the point of no return: the movie is removed from Radarr (or its episodes unmonitored in Sonarr), " \
                 "the library file is replaced by the verified result, and the torrent is deleted with its files."

  def duration_words(seconds)
    return "" unless seconds
    seconds = seconds.to_i
    seconds >= 3600 ? "#{seconds / 3600}h #{seconds % 3600 / 60}m" : "#{seconds / 60}m #{seconds % 60}s"
  end
end
