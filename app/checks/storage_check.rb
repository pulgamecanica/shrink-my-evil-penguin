class StorageCheck < Check
  def title = "Media storage mounted"

  def call
    sentinel = Config.get(:sentinel)
    ok, _ = Probe.run("stat", "-c", "%n", sentinel)
    return pass("Sentinel found: #{sentinel}") if ok

    failure("#{sentinel} not found: the media disk is not mounted here.",
            fix: "Check the media disk is mounted on this host (the NFS automount). On the media server, once the disk is mounted, " \
                 "create the file #{File.basename(sentinel)} at the top of the media folder.")
  end
end
