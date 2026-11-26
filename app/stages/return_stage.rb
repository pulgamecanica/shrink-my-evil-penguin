# Copies the verified result onto the media disk, next to the library (same filesystem, so the
# later swap is an atomic rename). Written as .part and renamed only once complete.
class ReturnStage < Stage
  def call
    size = File.size(shrink.output_path)
    part = "#{shrink.tmp_path}.part"
    data_root = File.dirname(Config.get(:tmp_dir))
    if free_bytes(data_root) < size * 1.05
      raise Failure, "Not enough space on the media disk for the result (#{(size / 1e9).round(1)} GB)."
    end

    rsync(shrink.output_path, part, "return") # rsync checks every transfer with a whole-file checksum
    _, copied, _ = stat(part)
    raise Failure, "The copy on the media disk has the wrong size (#{copied} vs #{size})." if copied != size

    run!("mv", "-f", part, shrink.tmp_path)
    FileUtils.rm_rf(shrink.work_dir) # scratch is no longer needed
  end
end
