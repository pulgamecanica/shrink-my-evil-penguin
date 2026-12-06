class Shrink < ApplicationRecord
  STAGES = {
    "preflight" => :default, "fetch" => :io, "import" => :cpu, "encode" => :cpu, "verify" => :cpu, "return" => :io,
    "recheck" => :default, "untrack" => :default, "swap" => :default, "release" => :default, "refresh" => :default, "audit" => :default
  }.freeze
  PREPARE = %w[preflight fetch encode verify return].freeze
  REPLACE = %w[preflight import return].freeze
  UPLOADS = Rails.root.join("storage/uploads").to_s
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
  def output_path = replace? ? replacement_path : File.join(work_dir, "out.#{ext}")
  def tmp_path = File.join(Config.get(:tmp_dir), "shrink-#{id}.#{target_ext}")

  def target_ext = replace? ? File.extname(replacement_path).delete(".") : ext
  def target_path = File.join(File.dirname(source_path), snapshot["target_name"] || "#{File.basename(source_path, '.*')}.#{target_ext}")
  def old_path = snapshot["path"] || source_path
  def renames? = old_path != target_path
  def lock_dir = File.join(File.dirname(Config.get(:tmp_dir)), "locks", snapshot.fetch("inode", media_file.inode).to_s)
  def lock_owner = "#{Socket.gethostname} shrink-#{id}"
  # ponytail: ids are per database; two installs sharing one media disk would need the install in the owner line
  def stale_lock?(owner)
    holder = owner.strip[/shrink-(\d+)\z/, 1]&.to_i
    holder.nil? || holder == id || !Shrink.active.exists?(id: holder)
  end
  def log_path = Rails.root.join("storage/logs/shrinks/#{id}.log")

  def cancelled? = reload.status == "cancelled"

  def cancellable? = status.in?(ACTIVE) && stages.index(stage) <= stages.index("recheck")
  def restartable? = status == "needs_attention" && cancellable? && (!replace? || File.exist?(replacement_path))

  def cancel!(by)
    return false unless cancellable?
    was_running = running?
    update!(status: "cancelled", finished_at: Time.current)
    event!("Cancelled by #{by}.", level: "warn")
    CleanupShrinkJob.perform_later(self) unless was_running
    broadcast
    true
  end

  def restart!(by)
    return false unless restartable?
    update!(stage: "preflight", status: "queued", progress: 0, eta_seconds: nil, detail: nil, error: nil, output_bytes: nil)
    event!("Restart from scratch requested by #{by}.")
    RestartShrinkJob.perform_later(self)
    broadcast
    true
  end
  def applying? = APPLY.include?(stage) && status != "ready"
  def phase_stages = applying? ? APPLY : stages - APPLY
  def stages = (replace? ? REPLACE : PREPARE) + APPLY
  def replace? = !replacement_path.nil?
  def upload_name = operation.settings["upload_name"] || File.basename(replacement_path)

  def remove_upload! = (FileUtils.rm_rf(File.dirname(replacement_path)) if replace? && replacement_path.start_with?("#{UPLOADS}/"))

  def movie? = media_file.library == "movie"

  def swap!
    return false unless status == "ready"
    update!(stage: "recheck", status: "queued", progress: 0)
    AdvanceShrinkJob.set(queue: Shrink.lane("recheck")).perform_later(self, "recheck")
    true
  end
  def running? = status == "running"

  def stage_started_at = events.where(stage:).where("message LIKE 'Started %'").maximum(:created_at)

  def ahead_in_lane
    stages = STAGES.select { _2 == Shrink.lane(stage) }.keys
    Shrink.where(stage: stages, status: %w[queued running waiting_storage]).where.not(id:)
          .where("status = 'running' OR updated_at < ?", updated_at).count
  end

  def event!(message, level: "info")
    events.create!(stage:, level:, message:, created_at: Time.current)
  end

  def log
    FileUtils.mkdir_p(File.dirname(log_path))
    File.open(log_path, "a") { |f| f.sync = true; yield f }
  end

  def progress!(fraction, eta: nil, detail: nil)
    return if @last_progress && Time.now - @last_progress < 2
    @last_progress = Time.now
    update!(progress: fraction.clamp(0, 1), eta_seconds: eta&.round, detail:)
    broadcast_progress
  end

  # A progress tick replaces only this row (no page fetch); the shrink's own page refreshes for its live log
  def broadcast_progress
    Turbo::StreamsChannel.broadcast_replace_to(:shrinks, target: self, partial: "shrinks/shrink", locals: { shrink: self })
    Turbo::StreamsChannel.broadcast_refresh_to(self)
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
