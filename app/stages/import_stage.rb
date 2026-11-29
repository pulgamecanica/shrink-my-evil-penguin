class ImportStage < Stage
  def call
    path = shrink.output_path
    ok, json = Probe.run("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", path, timeout: 120, stderr: false)
    raise Failure, "ffprobe can't read the uploaded file; it may be incomplete or not a video." unless ok
    info = MediaFile.new.tap { _1.apply_probe(JSON.parse(json)) }
    raise Failure, "The uploaded file has no video stream." unless info.video_codec

    decode!(path, "import", duration: info.duration)
    size = File.size(path)
    shrink.update!(output_bytes: size, snapshot: shrink.snapshot.merge("original" => summary(shrink.media_file), "replacement" => summary(info, size),
                                                                         "target_name" => ArrNaming.target_name(shrink)))
    shrink.event!("Checked #{File.basename(path)}: #{(size / 1e9).round(2)} GB, plays through.")
    if shrink.renames?
      raise Failure, "#{shrink.target_path} already exists in the library; remove one of the two first." if stat(shrink.target_path)
      shrink.event!("It will be named #{File.basename(shrink.target_path)} (was #{File.basename(shrink.old_path)}).")
    end
  rescue JSON::ParserError
    raise Failure, "ffprobe returned invalid JSON for the uploaded file."
  end

  private
    def summary(file, size = file.size) = file.slice(:video_codec, :height, :duration, :audio, :subtitle_count).merge("size" => size)
end
