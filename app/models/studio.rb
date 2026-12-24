module Studio
  TEXT_CODECS = %w[subrip srt ass ssa webvtt mov_text text].freeze
  SIDECAR_EXTS = %w[srt vtt ass ssa].freeze
  READ_ONLY_EXTS = %w[smi sami sub].freeze
  PICTURE_EXTS = { "sup" => "hdmv_pgs_subtitle", "idx" => "dvd_subtitle" }.freeze
  PEAKS_PER_SECOND = 20

  module_function

  def root = Rails.env.test? ? Rails.root.join("tmp/studio-test", Process.pid.to_s) : Rails.root.join("storage/studio")
  def dir(media_file) = root.join(media_file.id.to_s)
  def cache_key(media_file) = "#{media_file.inode}-#{media_file.mtime.to_i}-#{media_file.size}"

  def manifest(media_file)
    JSON.parse(File.read(dir(media_file).join("manifest.json")))
  rescue Errno::ENOENT, JSON::ParserError
    nil
  end

  def write_manifest(media_file, data)
    FileUtils.mkdir_p(dir(media_file))
    path = dir(media_file).join("manifest.json")
    tmp = "#{path}.#{SecureRandom.hex(4)}"
    File.write(tmp, data.merge("updated_at" => Time.current.iso8601).to_json)
    File.rename(tmp, path)
  end

  def busy?(manifest)
    manifest && (%w[queued preparing].include?(manifest["state"]) || manifest["waveform"] == "pending" || manifest["refreshing"]) &&
      Time.parse(manifest["updated_at"]) > 15.minutes.ago
  end

  def prepare(media_file)
    current = manifest(media_file)
    return if busy?(current)

    ready = current&.dig("state") == "ready" && current["key"] == cache_key(media_file)
    write_manifest(media_file, ready ? current.merge("refreshing" => true) : (current || {}).merge("state" => "queued", "progress" => 0))
    StudioPrepareJob.perform_later(media_file)
  end

  def jellyfin_path(path) = path.sub(/\A#{Regexp.escape(Config.get(:media_root))}/, Config.get(:jellyfin_path_prefix))

  def jellyfin_id(media_file)
    return media_file.jellyfin_id if media_file.jellyfin_id

    integration = Integration.for(:jellyfin)
    return unless integration.active?

    path = jellyfin_path(media_file.path)
    bare = title_of(media_file)[:name].sub(/\s*[(\[].*\z/, "")
    id = media_file.library == "show" ? integration.client.item_id(path, title: nil, series: bare) : integration.client.item_id(path, title: bare)
    media_file.update_column(:jellyfin_id, id) if id
    id
  end

  def title_of(media_file)
    if media_file.library == "show"
      root = Config.get(:show_libraries).find { media_file.path.start_with?("#{_1.chomp('/')}/") }.to_s.chomp("/")
      { kind: "show", name: media_file.path.delete_prefix("#{root}/").split("/").first.to_s }
    else
      { kind: "movie", name: File.basename(File.dirname(media_file.path)) }
    end
  end

  def opened
    return {} unless root.exist?

    root.children.filter_map { |dir| [ dir.basename.to_s.to_i, File.mtime(dir.join("manifest.json")) ] if dir.join("manifest.json").exist? }.to_h
  end

  def projects(files, activity = {})
    files.group_by { title_of(_1) }.map do |title, group|
      title.merge(files: group.sort_by(&:path), last: group.filter_map { activity[_1.id] }.max)
    end.sort_by { [ -(_1[:last]&.to_f || 0), _1[:name] ] }
  end

  def embedded_tracks(media_file)
    Array(media_file.probe&.dig("streams")).select { _1["codec_type"] == "subtitle" }.map do |s|
      lang = Language.normalize(s.dig("tags", "language").presence || "und")
      { "key" => "e#{s['index']}", "kind" => "embedded", "index" => s["index"], "lang" => lang,
        "title" => s.dig("tags", "title").presence, "codec" => s["codec_name"],
        "forced" => s.dig("disposition", "forced").to_i == 1, "text" => TEXT_CODECS.include?(s["codec_name"]) }
    end
  end

  def extension(filename) = File.extname(filename).delete(".").downcase

  def sidecar?(video_path, filename, exts = SIDECAR_EXTS)
    filename.start_with?("#{File.basename(video_path, ".*")}.") && exts.include?(extension(filename))
  end

  def subtitle_files(video_path, filenames)
    found = filenames.select { sidecar?(video_path, _1, SIDECAR_EXTS + READ_ONLY_EXTS + PICTURE_EXTS.keys) }
    vobsubs = found.select { extension(_1) == "idx" }.map { File.basename(_1, ".*") }
    found.reject { extension(_1) == "sub" && vobsubs.include?(File.basename(_1, ".*")) }.sort
  end

  def sidecar_meta(video_path, filename)
    parts = File.basename(filename, ".*").delete_prefix(File.basename(video_path, ".*")).split(".").reject(&:empty?).map(&:downcase)
    lang = parts.find { _1.match?(/\A[a-z]{2,3}\z/) && !%w[sdh cc].include?(_1) }
    { "lang" => lang ? Language.from_iso1(lang) : "und", "forced" => parts.include?("forced"),
      "title" => (parts & %w[sdh cc hi]).any? ? "SDH" : nil }
  end

  def sidecar_path(video_path, lang, forced, taken)
    stem = File.join(File.dirname(video_path), File.basename(video_path, ".*"))
    flags = [ Language.iso1(lang.presence || "und"), ("forced" if forced) ].compact.join(".")
    candidates = [ "#{stem}.#{flags}.srt", *(2..99).map { "#{stem}.#{flags}.#{_1}.srt" } ]
    candidates.find { !taken.include?(_1) }
  end

  def peaks(raw_path, out_path, sample_rate:)
    window = sample_rate / PEAKS_PER_SECOND * 2
    File.open(out_path, "wb") do |out|
      File.open(raw_path, "rb") { |raw| while (chunk = raw.read(window)) do out.write(peak(chunk)) end }
    end
  end

  def peak(samples) = [ [ samples.unpack("s<*").map(&:abs).max.to_i * 255 / 32_768, 255 ].min ].pack("C")
end
