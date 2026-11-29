class SameFilesystemCheck < Check
  def title = "Tmp dir and libraries on one filesystem"
  def needs_storage? = true

  def call
    paths = [ Config.get(:tmp_dir), *libraries ]
    _, out = Probe.run("stat", "-c", "%d\t%n", *paths)
    devices = out.lines.filter_map { _1.chomp.split("\t", 2).reverse if _1.include?("\t") }.to_h
    missing = paths - devices.keys
    return failure("Not found: #{missing.join(', ')}", fix: "Check the paths in Settings → System.") if missing.any?
    return pass("All on one filesystem, so the swap is an atomic rename.") if devices.values.uniq.one?

    failure("Different filesystems: #{devices.map { "#{_1} (dev #{_2})" }.join(', ')}. The swap could not be atomic.",
            fix: "Keep the tmp dir on the media disk (default #{Config.default(:tmp_dir)}).")
  end
end
