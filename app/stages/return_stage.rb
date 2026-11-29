class ReturnStage < Stage
  BLOCK = 8 * 1024 * 1024
  SAMPLES = 8
  SAMPLE_BYTES = 4 * 1024 * 1024

  def call
    src = shrink.output_path
    size = File.size(src)
    part = "#{shrink.tmp_path}.part"
    data_root = File.dirname(Config.get(:tmp_dir))
    if free_bytes(data_root) < (size - (stat(part)&.dig(1) || 0)) * 1.05
      raise Failure, "Not enough space on the media disk for the result (#{(size / 1e9).round(1)} GB)."
    end

    copy_to_media(src, part, size)
    _, copied, _ = stat(part)
    raise Failure, "The copy on the media disk has the wrong size (#{copied} vs #{size})." if copied != size
    spot_check!(src, part, size)

    run!("mv", "-f", part, shrink.tmp_path)
    FileUtils.rm_rf(shrink.work_dir)
    shrink.remove_upload!
  end

  private
    # Direct I/O: a buffered copy over NFS reports 100% from RAM, then goes silent for minutes while it drains.
    def copy_to_media(src, part, size)
      have = stat(part)&.dig(1).to_i
      have = 0 if have > size
      have -= have % BLOCK
      started = Time.now
      shrink.log do |log|
        log.puts "== return: #{src} → #{part}#{" (resuming at #{(have / 1e9).round(2)} GB)" if have.positive?}"
        Runner.stream("dd", "if=#{src}", "of=#{part}", "bs=#{BLOCK}", "iflag=skip_bytes", "oflag=seek_bytes,direct",
                      "conv=notrunc", "skip=#{have}", "seek=#{have}", "status=progress", log:, cancelled:) do |line|
          next unless (m = line.match(/\A(\d+) bytes .* copied, ([\d.,]+) s/))
          copied = m[1].to_i
          rate = copied / [ m[2].tr(",", ".").to_f, 0.001 ].max
          shrink.progress!((have + copied).fdiv(size), eta: rate.positive? ? (size - have - copied) / rate : nil,
                           detail: "#{(rate / 1e6).round(1)} MB/s to the media disk")
        end
      end
      shrink.event!("Copied #{(size / 1e9).round(2)} GB to the media disk in #{duration(Time.now - started)}.")
    end

    def spot_check!(src, part, size)
      offsets = (0...SAMPLES).map { (size - SAMPLE_BYTES).clamp(0, size) * _1 / (SAMPLES - 1) }.uniq
      offsets.each do |offset|
        ok, out = Probe.run("cmp", "-i", offset.to_s, "-n", SAMPLE_BYTES.to_s, src, part, timeout: 120)
        next if ok

        Probe.run("rm", "-f", part, timeout: 30)
        raise Failure, "The copy on the media disk differs from the source (#{out.lines.first.to_s.strip}); it was removed, Retry copies it again."
      end
    end

    def duration(seconds) = seconds >= 60 ? "#{(seconds / 60).floor}m #{(seconds % 60).round}s" : "#{seconds.round}s"
end
