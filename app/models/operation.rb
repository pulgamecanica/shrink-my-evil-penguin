# One launch: a selection of files plus the settings to shrink them with (SPEC §5.3, §11).
# While a draft, the settings follow the chosen preset plus per-run overrides; confirming freezes them.
class Operation < ApplicationRecord
  belongs_to :user
  belongs_to :preset, optional: true
  has_many :shrinks, dependent: :destroy

  validates :media_file_ids, length: { minimum: 1, message: "must include at least one file" }
  validates :status, inclusion: { in: %w[draft confirmed] }

  def draft? = status == "draft"
  def files = MediaFile.where(id: media_file_ids).order(size: :desc)

  # The settings as a (never saved) Preset, so plans and forms get typed values and defaults.
  def resolved = Preset.new(name: preset&.name || "custom", values: settings)

  def use_preset(new_preset, overrides = {})
    self.preset = new_preset
    base = new_preset&.values || {}
    typed = Preset.new(values: base)
    overrides.each { |key, value| typed.public_send(:"#{key}=", value) if Preset::SCHEMA.key?(key.to_sym) }
    self.settings = typed.values
  end

  def overridden_fields
    return [] unless preset
    Preset::SCHEMA.keys.reject { resolved.public_send(_1) == preset.public_send(_1) }
  end

  def plans = @plans ||= files.map { Plan.build(_1, resolved) }

  # Freezes the plan into one shrink per file worth shrinking. Files already being shrunk are skipped.
  def start!
    busy = Shrink.active.where(media_file_id: media_file_ids).pluck(:media_file_id)
    todo = plans.select(&:worth_it?).reject { busy.include?(_1.file.id) }
    created = transaction do
      update!(status: "confirmed")
      todo.map do |plan|
        tracks = plan.tracks.map { |t| t.to_h.transform_values { _1.is_a?(Symbol) ? _1.to_s : _1 } }
        shrinks.create!(media_file: plan.file, tracks:, estimate_bytes: plan.out_bytes)
      end
    end
    created.each { AdvanceShrinkJob.set(queue: Shrink.lane("preflight")).perform_later(_1, "preflight") }
    [ created.size, busy.size ]
  end

  # Season packs: other library files in the same torrents, which stop seeding when the torrent is deleted.
  def torrent_siblings
    hashes = files.filter_map(&:torrent_hash).uniq
    MediaFile.where(torrent_hash: hashes).where.not(id: media_file_ids).group_by(&:torrent_hash)
  end
end
