module Runner
  Failed = Class.new(StandardError)
  Cancelled = Class.new(StandardError)

  module_function

  def stream(*cmd, log: nil, idle_timeout: 600, cancelled: -> { false })
    reader, writer = IO.pipe
    pid = Process.spawn(*cmd, in: File::NULL, out: writer, err: writer, pgroup: true)
    writer.close
    buffer, tail = +"", []
    last_output = last_check = Time.now

    loop do
      if reader.wait_readable(1)
        chunk = reader.read_nonblock(65_536, exception: false)
        break if chunk.nil?
        next if chunk == :wait_readable

        log&.write(chunk)
        last_output = Time.now
        *lines, buffer = (buffer + chunk).split(/[\r\n]/, -1)
        lines.reject(&:empty?).each do |line|
          line = line.force_encoding(Encoding::UTF_8).scrub
          tail = (tail << line).last(20) unless line.match?(/\A[\w.]+=\S*\z/) # ffmpeg -progress keys bury the real error
          yield line if block_given?
        end
      end
      if Time.now - last_output > idle_timeout
        kill(pid)
        raise Probe::Timeout, "`#{cmd.first}` printed nothing for #{idle_timeout}s (storage hung?)"
      end
      if Time.now - last_check > 3
        last_check = Time.now
        (kill(pid) and raise Cancelled) if cancelled.call
      end
    end

    _, status = Process.wait2(pid)
    raise Failed, "`#{cmd.first}` failed: #{tail.last(4).join(' / ')}" unless status.success?
    tail
  ensure
    reader&.close
  end

  def kill(pid)
    Process.kill("KILL", -pid) rescue nil
    Process.detach(pid)
    true
  end
end
