# ok | warn | fail | skipped (nil = never ran) → daisyUI classes. Used by cards, Health and the nav.
# Class names are written out in full: Tailwind only generates classes it can find literally in the source.
module StatusHelper
  DOT = { "ok" => "status-success", "warn" => "status-warning", "fail" => "status-error" }.freeze
  BADGE = { "ok" => "badge-success", "warn" => "badge-warning", "fail" => "badge-error" }.freeze
  LABELS = { "ok" => "OK", "warn" => "Warning", "fail" => "Failing", "skipped" => "Skipped", nil => "Not run yet" }.freeze

  def status_dot(status, size: "status-md")
    tag.span(class: "status #{size} #{DOT.fetch(status, 'status-neutral')}", aria: { label: LABELS.fetch(status) })
  end

  def status_badge(status, text = LABELS.fetch(status))
    tag.span(class: "badge badge-sm #{BADGE.key?(status) ? "badge-soft #{BADGE[status]}" : 'badge-ghost'} gap-1.5") do
      safe_join([ status_dot(status, size: "status-xs"), text ])
    end
  end

  # Health row, with the worker shown as failing once its heartbeat is stale.
  def effective_status(check, row)
    return "fail" if check.key == "worker" && row && !HealthCheck.worker_alive?
    row&.status
  end
end
