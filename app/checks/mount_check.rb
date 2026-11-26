class MountCheck < Check
  def title = "Mount type"
  def needs_storage? = true

  def call
    root = File.realpath(data_root) # dev links /data → /mnt/yoga-media; storage is known to answer here
    mounts = File.readlines("/proc/mounts").map(&:split)
    _, point, type, opts = mounts.select { |m| root == m[1] || root.start_with?("#{m[1].chomp('/')}/") }
                                 .reverse.max_by { _1[1].length } # same path twice (autofs + nfs4): the last one is on top
    return skip("Can't tell from /proc/mounts") unless type

    options = opts.split(",")
    if type.start_with?("nfs") && options.include?("soft")
      warning("#{point} is an NFS mount with `soft`: writes can be silently lost when the server hiccups.",
              fix: "Use `hard` in the NFS mount options (see SPEC §3).")
    elsif type == "nfs"
      warning("#{point} uses NFSv3; only NFSv4 is opened in the firewall.", fix: "Mount with nfsvers=4.2.")
    else
      pass("#{point}: #{type} (#{options.grep(/\A(vers|hard|rw|ro)/).join(', ')})")
    end
  rescue Errno::ENOENT
    skip("/proc/mounts not available")
  end
end
