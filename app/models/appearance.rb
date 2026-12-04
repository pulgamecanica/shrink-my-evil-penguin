module Appearance
  OPTIONS = {
    "theme" => %w[dim light system],
    "network" => %w[off dot navbar lines waves],
    "numbers" => %w[hover always never],
    "background" => %w[plain soft texture calm]
  }.freeze
  DEFAULTS = { "theme" => "dim", "network" => "off", "intensity" => 60, "numbers" => "hover", "background" => "plain", "follow_reduced_motion" => true }.freeze

  module_function

  def default = DEFAULTS.merge(Setting[:appearance_default] || {})
  def for(user) = default.merge(user&.appearance || {})

  def clean(values)
    values = values.to_h.stringify_keys
    picked = OPTIONS.to_h { |key, allowed| [ key, values[key] ] }.select { |key, value| OPTIONS[key].include?(value) }
    picked["intensity"] = values["intensity"].to_i.clamp(0, 100) if values.key?("intensity")
    picked["follow_reduced_motion"] = ActiveModel::Type::Boolean.new.cast(values["follow_reduced_motion"]) if values.key?("follow_reduced_motion")
    picked
  end
end
