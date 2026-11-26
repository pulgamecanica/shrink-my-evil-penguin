# Named, reusable settings for an operation (SPEC §5.3). Values live in one JSON column;
# SCHEMA gives each field its type and default, so forms and code read plain attributes.
class Preset < ApplicationRecord
  SCHEMA = {
    keep_langs: [ :langs, %w[eng] ],
    keep_original_lang: [ :boolean, true ],
    keep_forced_subs: [ :boolean, true ],
    keep_image_subs: [ :boolean, false ],
    drop_commentary: [ :boolean, true ],
    one_audio_per_lang: [ :boolean, true ],
    profile: [ :string, "hevc" ],
    crf: [ :integer, nil ],             # nil = profile default
    encoder_preset: [ :string, nil ],   # nil = profile default
    opus_stereo_kbps: [ :integer, 128 ],
    opus_51_kbps: [ :integer, 256 ],
    opus_71_kbps: [ :integer, 384 ],
    min_gain_pct: [ :integer, 10 ]
  }.freeze

  SCHEMA.each do |field, (type, default)|
    define_method(field) { values.fetch(field.to_s, default) }
    define_method(:"#{field}=") { |v| self.values = values.merge(field.to_s => self.class.cast(type, v)) }
  end

  validates :name, presence: true, uniqueness: true
  validates :profile, inclusion: { in: Profile.keys }
  validates :min_gain_pct, numericality: { in: 0..90 }
  validate { errors.add(:keep_langs, "need at least one language") if keep_langs.empty? }
  validate { errors.add(:keep_langs, "must be 3-letter ISO 639-2 codes") unless keep_langs.all? { _1.match?(/\A[a-z]{3}\z/) } }

  after_save :unset_other_defaults, if: :default?
  before_destroy { throw(:abort) if default? }

  scope :ordered, -> { order(default: :desc, name: :asc) }

  def self.default_preset = find_by(default: true) || ordered.first

  def self.cast(type, value)
    case type
    when :langs then Language.parse_list(value)
    when :boolean then ActiveModel::Type::Boolean.new.cast(value) || false
    when :integer then value.blank? ? nil : Integer(value.to_s, 10)
    else value.presence
    end
  end

  def effective_crf = crf || Profile[profile][:crf]
  def effective_encoder_preset = encoder_preset || Profile[profile][:encoder_preset]

  private
    def unset_other_defaults
      self.class.where.not(id: id).where(default: true).update_all(default: false)
    end
end
