module OperationsHelper
  ACTION_BADGES = { copy: [ "keep", "badge-success" ], encode: [ "re-encode", "badge-info" ], drop: [ "drop", "badge-ghost" ] }.freeze

  def track_action_badge(track)
    label, css = ACTION_BADGES.fetch(track.action)
    tag.span(label, class: "badge badge-xs badge-soft #{css}")
  end

  def gb(bytes) = number_to_human_size(bytes, precision: 3)

  def gain_badge(plan)
    css = plan.worth_it? ? "badge-success" : "badge-warning"
    title = plan.worth_it? ? nil : "Below the #{plan.settings.min_gain_pct}% minimum: the original would be kept"
    tag.span("−#{plan.gain_pct}%", class: "badge badge-sm badge-soft #{css}", title:)
  end
end
