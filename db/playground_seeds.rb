# Demo data for the docs playground: one shrink in every state, nothing on disk behind it. Loaded by db/seeds.rb in wasm.

load Rails.root.join("db/queue_schema.rb") unless ActiveRecord::Base.connection.table_exists?(:solid_queue_jobs)

admin = User.find_or_create_by!(email_address: PLAYGROUND_ADMIN[:email_address]) { _1.assign_attributes(password: PLAYGROUND_ADMIN[:password], admin: true) }
Setting[:onboarded_at] = Time.current

titles = [
  [ "Arrival (2016)", "done", "audit", nil ],
  [ "Blade Runner 2049 (2017)", "ready", "return", nil ],
  [ "Dune (2021)", "needs_attention", "recheck", "This machine no longer holds the lock (smep shrink-22)." ],
  [ "Heat (1995)", "needs_attention", "encode", "Not enough scratch space: need 48 GB free in /scratch." ],
  [ "Interstellar (2014)", "running", "encode", nil ],
  [ "Jaws (1975)", "queued", "fetch", nil ],
  [ "Moon (2009)", "cancelled", "fetch", nil ],
  [ "Sunshine (2007)", "no_gain", "verify", "The result was only 3% smaller (preset minimum 10%)." ],
  [ "Tenet (2020)", "stale", "recheck", "The library file changed since it was shrunk (Radarr/Sonarr upgrade?); nothing was changed." ]
]

files = titles.each_with_index.map do |(title, *), i|
  MediaFile.find_or_create_by!(path: "/data/movies/#{title}/#{title}.mkv") do |f|
    f.assign_attributes(library: "movie", size: (18 + i * 3) * 1_000_000_000, inode: 1000 + i, mtime: 3.months.ago,
                        scanned_at: 1.hour.ago, container: "mkv", video_codec: "h264", height: 2160, duration: 7200 + i * 600)
  end
end

operation = Operation.find_or_create_by!(user: admin, status: "confirmed", media_file_ids: files.map(&:id)) { _1.preset = Preset.find_by(default: true) }

titles.zip(files).each do |(_, status, stage, error), file|
  next if operation.shrinks.exists?(media_file: file)

  finished = status.in?(Shrink::FINISHED)
  shrink = operation.shrinks.create!(media_file: file, status:, stage:, error:, estimate_bytes: file.size * 0.55,
                                     output_bytes: (%w[done ready].include?(status) ? (file.size * 0.52).round : nil),
                                     progress: status == "running" ? 0.42 : (finished ? 1 : 0), detail: ("7.3 fps" if status == "running"),
                                     snapshot: { "inode" => file.inode, "size" => file.size, "path" => file.path },
                                     started_at: 2.hours.ago, finished_at: (30.minutes.ago if finished))
  shrink.event!("Started preflight on smep.")
  shrink.event!(error, level: "error") if error
end
