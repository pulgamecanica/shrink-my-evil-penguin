class DataDiskCheck < Check
  def title = "Media disk space"
  def needs_storage? = true

  def call
    usage = disk_usage(data_root) or return failure("Can't read disk usage of #{data_root}")
    pct = (usage[:used] * 100.0 / usage[:size]).round
    limit = Config.get(:data_max_use_pct)
    summary = "#{pct}% used, #{gb(usage[:avail])} free (limit #{limit}%)"
    return pass(summary) if pct < limit

    failure(summary, fix: "Free space on the media disk or raise the limit in Settings → System. New shrinks are blocked.")
  end
end
