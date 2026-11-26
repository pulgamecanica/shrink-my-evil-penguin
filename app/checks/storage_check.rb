class StorageCheck < Check
  def title = "Media storage mounted"

  def call
    sentinel = Config.get(:sentinel)
    ok, _ = Probe.run("stat", "-c", "%n", sentinel)
    return pass("Sentinel found: #{sentinel}") if ok

    failure("#{sentinel} not found: the media disk is not mounted here.",
            fix: "On this host: ls /mnt/yoga-media (the NFS automount). On the media server, once the disk is mounted: " \
                 "touch /srv/data/media/.smep-sentinel")
  end
end
