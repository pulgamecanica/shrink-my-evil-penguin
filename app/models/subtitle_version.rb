class SubtitleVersion < ApplicationRecord
  belongs_to :media_file, optional: true
  belongs_to :user, optional: true

  validates :path, :body, presence: true
  validate(on: :create) { errors.add(:path, "must be a subtitle next to the video") unless media_file && Studio.sidecar?(media_file.path, File.basename(path.to_s)) && File.dirname(path.to_s) == File.dirname(media_file.path) }

  scope :for_path, ->(path) { where(path:).order(created_at: :desc) }
end
