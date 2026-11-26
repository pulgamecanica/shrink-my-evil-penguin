# Base class for one health check (SPEC §6). A check returns a Result and never raises:
# run! turns timeouts and errors into a failed result and stores it in health_checks.
class Check
  Result = Data.define(:status, :message, :fix, :details)
  GROUPS = %w[Storage System Integrations].freeze

  # Order matters: StorageCheck runs before the checks that need storage.
  def self.all
    %w[StorageCheck NfsCheck MountCheck WritableCheck SameFilesystemCheck DataDiskCheck HardlinksCheck
       ScratchDiskCheck WorkerCheck FfmpegCheck ResourcesCheck].map { _1.constantize.new } +
      Integration::KINDS.keys.map { IntegrationCheck.new(_1) } + [ ArrPathsCheck.new ]
  end

  def key = self.class.name.delete_suffix("Check").underscore
  def title = raise(NotImplementedError)
  def group = "Storage"
  def needs_storage? = false
  def call = raise(NotImplementedError)

  def run!(storage_ok: true)
    result =
      begin
        needs_storage? && !storage_ok ? skip("Storage offline") : call
      rescue Probe::Timeout => e
        failure(e.message, fix: "The media server or its disk is not answering. See the Storage checks above.")
      rescue => e
        failure("#{e.class}: #{e.message}")
      end
    HealthCheck.record(key, result)
    result
  end

  private
    def pass(message, details: {}) = Result.new("ok", message, nil, details)
    def warning(message, fix: nil) = Result.new("warn", message, fix, {})
    def failure(message, fix: nil) = Result.new("fail", message, fix, {})
    def skip(message) = Result.new("skipped", message, nil, {})

    def data_root = File.dirname(Config.get(:sentinel))
    def libraries = Config.get(:movie_libraries) + Config.get(:show_libraries)

    # "df -Pk" → { size:, used:, avail: } in bytes for the filesystem holding path
    def disk_usage(path)
      ok, out = Probe.run("df", "-Pk", path)
      return nil unless ok
      size, used, avail = out.lines.last.split[1, 3].map { _1.to_i * 1024 }
      { size:, used:, avail: }
    end

    def gb(bytes) = "#{(bytes / 1e9).round} GB"
end
