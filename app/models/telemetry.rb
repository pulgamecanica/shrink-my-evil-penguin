require "socket"

module Telemetry
  EVERY = 2
  KEEP = 90
  STALE_AFTER = 10

  module_function

  def path = Rails.root.join(Rails.env.test? ? "tmp/telemetry-test-#{Process.pid}.json" : "storage/telemetry.json")

  def start
    Thread.new do
      loop do
        sample
      rescue => e
        Rails.logger.warn("Telemetry sample failed: #{e.class}: #{e.message}")
      ensure
        sleep EVERY
      end
    end
  end

  def read
    JSON.parse(File.read(path))
  rescue Errno::ENOENT, JSON::ParserError
    {}
  end

  def current
    data = read
    data.merge("stale" => data["at"].nil? || Time.current.to_f - data["at"] > STALE_AFTER)
  end

  def sample(mountstats: (File.read("/proc/self/mountstats") rescue ""), netdev: (File.read("/proc/net/dev") rescue ""))
    previous = read
    now = Time.current.to_f
    traffic = nfs(mountstats) || interfaces(netdev)
    host = Config.get(:nfs_host).presence || traffic[:host]
    elapsed = now - previous["at"].to_f
    rate = ->(key) { previous[key] && elapsed.positive? && elapsed < 30 ? [ (traffic[key.to_sym] - previous[key]) / elapsed, 0 ].max.round : nil }
    entry = { "at" => now, "host" => host, "ping" => host && ping(host), "down" => rate.("read"), "up" => rate.("written"),
              "read" => traffic[:read], "written" => traffic[:written], "source" => traffic[:source] }
    entry["history"] = (Array(previous["history"]) + [ entry.values_at("at", "ping", "down", "up") ]).last(KEEP)
    tmp = "#{path}.#{Process.pid}"
    File.write(tmp, entry.to_json)
    File.rename(tmp, path)
    ActionCable.server.broadcast("telemetry", entry.except("history"))
    entry
  end

  # The media disk is an NFS mount: its byte counters are exactly the traffic with the media server.
  def nfs(mountstats)
    root = File.realpath(Config.get(:media_root)) rescue Config.get(:media_root)
    mounts = mountstats.split(/^(?=device )/).filter_map do |block|
      next unless (m = block.match(/\Adevice (\S+?):\S* mounted on (\S+) with fstype nfs/))
      next unless (bytes = block[/^\s*bytes:\s+(.+)$/, 1]&.split&.map(&:to_i))

      { host: m[1].delete("[]"), mount: m[2], read: bytes[4], written: bytes[5], source: "nfs" }
    end
    mounts.select { root.to_s.start_with?(_1[:mount]) }.max_by { _1[:mount].size } || mounts.first
  end

  def interfaces(netdev)
    rows = netdev.lines.drop(2).map { _1.split(/[:\s]+/).reject(&:empty?) }.reject { _1.first == "lo" }
    { host: nil, read: rows.sum { _1[1].to_i }, written: rows.sum { _1[9].to_i }, source: "network" }
  end

  def ping(host)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Socket.tcp(host, 2049, connect_timeout: 2) { }
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(1)
  rescue SystemCallError, SocketError, IOError
    nil
  end
end
