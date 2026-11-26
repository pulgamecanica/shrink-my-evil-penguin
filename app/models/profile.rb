# Encoding profiles (SPEC §7). Constants: presets pick one and may override crf/encoder_preset.
module Profile
  ALL = {
    "tracks-only" => { name: "Tracks only", video: :copy, note: "Drops tracks and metadata. No re-encode; minutes per file." },
    "hevc" => { name: "HEVC (x265)", video: :libx265, crf: 21, encoder_preset: "slow",
                note: "Plays on nearly every TV, phone and browser." },
    "av1-grain" => { name: "AV1 + film grain", video: :libsvtav1, crf: 30, encoder_preset: "4",
                     note: "Smallest files, best for grainy films. Check your TVs can play AV1 first." }
  }.freeze

  module_function

  def keys = ALL.keys
  def [](key) = ALL.fetch(key)
  def options = ALL.map { |key, p| [ p[:name], key ] }
end
