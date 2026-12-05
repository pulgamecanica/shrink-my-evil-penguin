# Runs on db:prepare when the database is created, and is safe to re-run.
[
  { name: "Balanced", default: true, values: { "profile" => "hevc" } },
  { name: "Quick cleanup", values: { "profile" => "tracks-only" } },
  { name: "Smallest grainy", values: { "profile" => "av1-grain" } }
].each do |attrs|
  Preset.find_or_create_by!(name: attrs[:name]) { _1.assign_attributes(attrs) }
end

load Rails.root.join("db/playground_seeds.rb") if Rails.env.wasm?
