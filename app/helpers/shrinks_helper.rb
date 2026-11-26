module ShrinksHelper
  STATUS = {
    "queued" => [ "queued", "badge-ghost" ], "running" => [ "running", "badge-info" ],
    "waiting_storage" => [ "waiting for storage", "badge-warning" ], "needs_attention" => [ "needs attention", "badge-error" ],
    "ready" => [ "ready to swap", "badge-success" ], "done" => [ "done", "badge-success" ], "no_gain" => [ "kept original", "badge-ghost" ],
    "stale" => [ "file changed", "badge-warning" ], "cancelled" => [ "cancelled", "badge-ghost" ]
  }.freeze

  def shrink_status_badge(shrink)
    label, css = STATUS.fetch(shrink.status)
    tag.span(label, class: "badge badge-sm badge-soft #{css} whitespace-nowrap")
  end

  def duration_words(seconds)
    return "" unless seconds
    seconds = seconds.to_i
    seconds >= 3600 ? "#{seconds / 3600}h #{seconds % 3600 / 60}m" : "#{seconds / 60}m #{seconds % 60}s"
  end
end
