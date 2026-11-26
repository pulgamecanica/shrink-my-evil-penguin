# One file going through the pipeline (SPEC §8). Stages run in order, each on its lane;
# state lives here so any stage can be re-run after a crash.
class Shrink < ApplicationRecord
  # Phase 1 never touches the library; the shrink then waits as "ready" (unless auto-swap is on).
  # Phase 2 is the point of no return: untrack, swap the file in place, delete the torrent.
  STAGES = {
    "preflight" => :default, "fetch" => :io, "encode" => :cpu, "verify" => :cpu, "return" => :io,
    "recheck" => :default, "untrack" => :default, "swap" => :default, "release" => :default, "refresh" => :default, "audit" => :default
  }.freeze
  PREPARE = %w[preflight fetch encode verify return].freeze
  APPLY = %w[recheck untrack swap release refresh audit].freeze
  ACTIVE = %w[queued running waiting_storage needs_attention ready].freeze
  RUNNABLE = %w[queued waiting_storage].freeze
  FINISHED = %w[done no_gain stale cancelled].freeze

  belongs_to :operation
  belongs_to :media_file
  has_many :events, -> { order(:id) }, class_name: "ShrinkEvent", dependent: :delete_all

  scope :active, -> { where(status: ACTIVE) }

  def self.lane(stage) = STAGES.fetch(stage)

  def settings = operation.resolved
  def name = media_file.name
  def source_path = media_file.path
  def ext = File.extname(source_path).delete(".")
  def kept_tracks = tracks.select { _1["action"] != "drop" }

  def work_dir = File.join(Config.get(:scratch_dir), "shrink-#{id}")
  def input_path = File.join(work_dir, "in.#{ext}")
  def output_path = File.join(work_dir, "out.#{ext}")
  def tmp_path = File.join(Config.get(:tmp_dir), "shrink-#{id}.#{ext}")
  def lock_dir = File.join(File.dirname(Config.get(:tmp_dir)), "locks", snapshot.fetch("inode", media_file.inode).to_s)
  def lock_owner = "#{Socket.gethostname} shrink-#{id}"
  def log_path = Rails.root.join("storage/logs/shrinks/#{id}.log")

  def cancelled? = reload.status == "cancelled"

  # Once untrack has run, cancelling would leave things half done; from then on only Retry.
  def cancellable? = status.in?(ACTIVE) && STAGES.keys.index(stage) <= STAGES.keys.index("recheck")
  def applying? = APPLY.include?(stage) && status != "ready"
  def phase_stages = applying? ? APPLY : PREPARE
  def movie? = media_file.library == "movie"

  # Starts phase 2 for a shrink waiting as ready.
  def swap!
    return false unless status == "ready"
    update!(stage: "recheck", status: "queued", progress: 0)
    AdvanceShrinkJob.set(queue: Shrink.lane("recheck")).perform_later(self, "recheck")
    true
  end
  def running? = status == "running"

  def event!(message, level: "info")
    events.create!(stage:, level:, message:, created_at: Time.current)
  end

  def log
    FileUtils.mkdir_p(File.dirname(log_path))
    File.open(log_path, "a") { |f| f.sync = true; yield f }
  end

  # Progress from a running stage; written at most every 2s so SQLite and the browsers aren't flooded.
  def progress!(fraction, eta: nil, detail: nil)
    return if @last_progress && Time.now - @last_progress < 2
    @last_progress = Time.now
    update!(progress: fraction.clamp(0, 1), eta_seconds: eta&.round, detail:)
    broadcast
  end

  def broadcast = Turbo::StreamsChannel.broadcast_refresh_to(:shrinks)

  def log_tail(lines = 60)
    return "" unless File.exist?(log_path)
    File.open(log_path) do |f|
      f.seek([ f.size - 32_768, 0 ].max)
      f.read.gsub("\r", "\n").lines.last(lines).join
    end
  end
end
