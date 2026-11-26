# One pipeline step (SPEC §8). call does the work and must be safe to run again after a crash.
# Raise Failure for problems a person must look at; Stale / NoGain end the shrink without touching anything.
class Stage
  Failure = Class.new(StandardError)
  Stale = Class.new(StandardError)
  NoGain = Class.new(StandardError)

  def self.for(name) = "#{name.camelize}Stage".constantize

  attr_reader :shrink

  def initialize(shrink) = @shrink = shrink

  def call = raise(NotImplementedError)

  private
    def run!(*cmd, timeout: 30)
      ok, out = Probe.run(*cmd, timeout:)
      raise Failure, "`#{cmd.first}` failed: #{out.lines.last(3).join(' ').strip}" unless ok
      out
    end

    # [inode, size, mtime] of a path, through a timeout (it may be on NFS).
    def stat(path)
      ok, out = Probe.run("stat", "-c", "%i %s %Y", path, timeout: 30)
      ok ? out.split.map(&:to_i) : nil
    end

    def free_bytes(path)
      ok, out = Probe.run("df", "-Pk", path, timeout: 30)
      ok ? out.lines.last.split[3].to_i * 1024 : 0
    end

    def cancelled = -> { shrink.cancelled? }

    PROGRESS_KEYS = /\A(frame|fps|stream_\d+_\d+_q|bitrate|total_size|out_time(_us|_ms)?|dup_frames|drop_frames|speed|progress)=/

    # ffmpeg with -progress on stdout: progress and ETA go to the shrink, everything else to its log.
    def ffmpeg(cmd, label)
      duration = shrink.media_file.duration.to_f
      speed = nil
      shrink.log do |log|
        log.puts "== #{label}: #{cmd.shelljoin}"
        Runner.stream(*cmd, cancelled:, idle_timeout: 900) do |line|
          if line.start_with?("speed=")
            speed = line[/[\d.]+/].to_f
          elsif line.start_with?("out_time_us=") && duration.positive?
            done = line.split("=").last.to_f / 1_000_000
            eta = speed.to_f.positive? ? (duration - done) / speed : nil
            shrink.progress!(done / duration, eta:, detail: speed ? "#{speed.round(2)}x" : nil)
          elsif !line.match?(PROGRESS_KEYS)
            log.puts line
          end
        end
      end
    end

    def rsync(src, dst, label)
      args = [ "rsync", "--partial", "--inplace", "--info=progress2", "--no-inc-recursive" ]
      mbps = Config.get(:transfer_bwlimit_mbps)
      args << "--bwlimit=#{mbps * 1000}" if mbps.positive?
      shrink.log do |log|
        log.puts "== #{label}: #{src} → #{dst}"
        Runner.stream(*args, src, dst, cancelled:) do |line|
          next unless (m = line.match(/(\d+)%\s+(\S+\/s)\s+(\d+):(\d+):(\d+)/))
          shrink.progress!(m[1].to_f / 100, eta: m[3].to_i * 3600 + m[4].to_i * 60 + m[5].to_i, detail: m[2])
        end
      end
    end
end
