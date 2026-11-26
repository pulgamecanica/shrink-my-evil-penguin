class ScratchDiskCheck < Check
  def title = "Scratch disk space"

  def call
    dir = Config.get(:scratch_dir)
    usage = disk_usage(dir) or
      return failure("#{dir} does not exist", fix: "Mount a folder on the worker's SSD at #{dir} (see compose.yaml).")
    min = Config.get(:scratch_min_free_gb)
    summary = "#{gb(usage[:avail])} free in #{dir} (minimum #{min} GB)"
    return pass(summary) if usage[:avail] >= min * 1e9

    failure(summary, fix: "Free space on the scratch disk or lower the minimum. New shrinks are blocked.")
  end
end
