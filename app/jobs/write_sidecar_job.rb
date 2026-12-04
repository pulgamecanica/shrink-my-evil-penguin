class WriteSidecarJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  def perform(version)
    backup_original(version)
    staged = Studio.dir(version.media_file).join("save-#{version.id}.srt").to_s
    FileUtils.mkdir_p(File.dirname(staged))
    File.write(staged, version.body)
    part = "#{version.path}.smep-part"
    copied, out = Probe.run("cp", staged, part, timeout: 60)
    moved, out = Probe.run("mv", "-f", part, version.path, timeout: 30) if copied
    raise Runner::Failed, out unless moved

    version.update!(status: "written", error: nil)
    refresh_jellyfin(version.media_file)
    Studio.prepare(version.media_file)
  rescue Probe::Timeout, Runner::Failed => e
    version.update!(status: "failed", error: e.message.truncate(250))
  ensure
    FileUtils.rm_f(staged) if staged
  end

  private
    def backup_original(version)
      return if SubtitleVersion.where(path: version.path, status: "written").exists?

      found, body = Probe.run("cat", version.path, timeout: 30, stderr: false)
      return unless found && body.present?

      SubtitleVersion.create!(media_file: version.media_file, path: version.path, body:, status: "written",
                              note: "As it was before the first save from the Studio", created_at: version.created_at - 1)
    end

    def refresh_jellyfin(media_file)
      integration = Integration.for(:jellyfin)
      return unless integration.active?

      path = media_file.path.sub(/\A#{Regexp.escape(Config.get(:media_root))}/, Config.get(:jellyfin_path_prefix))
      integration.client.media_updated(path => "Modified")
    rescue ApiClient::Error => e
      Rails.logger.warn("Jellyfin refresh after subtitle save failed: #{e.message}")
    end
end
