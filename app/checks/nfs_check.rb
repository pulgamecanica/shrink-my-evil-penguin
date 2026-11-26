require "socket"

class NfsCheck < Check
  def title = "NFS server reachable"

  def call
    host = Config.get(:nfs_host)
    return skip("No NFS host set (Settings → System), check skipped.") if host.blank?

    Socket.tcp(host, 2049, connect_timeout: 3) { }
    pass("#{host}:2049 answers")
  rescue SystemCallError, SocketError, IO::TimeoutError => e
    failure("Can't reach #{host}:2049 (#{e.message})",
            fix: "On the media server: sudo systemctl status nfs-server && " \
                 "sudo ufw allow from <this host's LAN IP> to any port 2049 proto tcp")
  end
end
