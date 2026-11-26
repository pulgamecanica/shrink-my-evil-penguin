#!/bin/bash
# NFS setup for ShrinkMyEvilPenguin (SPEC §3). Safe to re-run.
#
#   yoga (media server): sudo bash nfs.sh server
#   mini (prod worker):  sudo bash nfs.sh prod
#   laptop (dev):        sudo bash nfs.sh dev
#
# Override any address with env vars, e.g. sudo PROD_IP=192.168.1.104 bash nfs.sh server
set -euo pipefail

SERVER_LAN_IP=${SERVER_LAN_IP:-192.168.1.106}   # yoga on the LAN (used by mini)
SERVER_TS_IP=${SERVER_TS_IP:-100.85.162.0}      # yoga on Tailscale (used by the laptop, which isn't on the LAN)
PROD_IP=${PROD_IP:-192.168.1.104}               # mini
DEV_IP=${DEV_IP:-100.80.103.78}                 # laptop's Tailscale IP
EXPORT=/srv/data/media
MOUNTPOINT=/mnt/yoga-media
UID_GID=1000                                    # owner of the media on yoga

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }

add_fstab() { # $1 = server address, $2 = mount options
  local line="$1:$EXPORT $MOUNTPOINT nfs4 nfsvers=4.2,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s,$2 0 0"
  mkdir -p "$MOUNTPOINT"
  umount -l "$MOUNTPOINT" 2>/dev/null || true      # drop a mount made with older options
  sed -i "\# $MOUNTPOINT nfs4 #d" /etc/fstab   # replace any older line for this mountpoint
  echo "$line" >> /etc/fstab
  systemctl daemon-reload
  systemctl restart remote-fs.target
}

check_client() {
  if ls "$MOUNTPOINT/.smep-sentinel" >/dev/null 2>&1; then
    echo "OK: $(findmnt -no SOURCE,FSTYPE,OPTIONS "$MOUNTPOINT" | tail -1)"
  else
    echo "Sentinel not visible yet. Is the server step done? Try: ls $MOUNTPOINT" >&2
    exit 1
  fi
}

case "${1:-}" in
  server)
    apt-get install -y nfs-kernel-server
    # NFSv4 only, so port 2049 is the only one to open.
    grep -q '^vers3=n' /etc/nfs.conf || sed -i '/^\[nfsd\]/a vers3=n' /etc/nfs.conf
    # mp=: export only while the media disk is really mounted (never the empty folder on the root SSD).
    # The laptop is a second worker for development. Its user isn't uid 1000, so every write from it
    # is mapped to 1000 (all_squash): files stay owned by the media user and the *arrs can manage them.
    cat > /etc/exports.d/smep.exports <<EOF
$EXPORT $PROD_IP(rw,sync,root_squash,no_subtree_check,mp=/srv/data)
$EXPORT $DEV_IP(rw,sync,all_squash,anonuid=$UID_GID,anongid=$UID_GID,no_subtree_check,mp=/srv/data)
EOF
    mkdir -p /etc/systemd/system/nfs-server.service.d
    printf '[Unit]\nRequiresMountsFor=/srv/data\n' > /etc/systemd/system/nfs-server.service.d/smep.conf
    systemctl daemon-reload
    systemctl enable nfs-server
    systemctl restart nfs-server
    exportfs -ra
    ufw allow from "$PROD_IP" to any port 2049 proto tcp comment 'smep nfs prod'
    ufw allow in on tailscale0 from "$DEV_IP" to any port 2049 proto tcp comment 'smep nfs dev'
    install -d -o $UID_GID -g $UID_GID "$EXPORT/.smep/tmp"
    [ -e "$EXPORT/.smep-sentinel" ] || install -o $UID_GID -g $UID_GID -m 644 /dev/null "$EXPORT/.smep-sentinel"
    exportfs -v
    ;;

  prod)
    apt-get install -y nfs-common
    install -d -o $UID_GID -g $UID_GID /srv/smep/scratch   # compose.yaml mounts it at /scratch
    add_fstab "$SERVER_LAN_IP" "hard,timeo=600"   # hard: never lose a write
    check_client
    ;;

  dev)
    apt-get install -y nfs-common
    # Read-write, so `hard` like prod (soft can silently lose writes). Unmounted after 10 idle minutes,
    # so a laptop away from home only blocks if something touches /data while yoga is unreachable.
    add_fstab "$SERVER_TS_IP" "hard,timeo=600,x-systemd.idle-timeout=10min"
    # Same /data path as the *arrs and the prod container, so paths from Radarr/Sonarr match.
    if [ -L /data ] || [ ! -e /data ]; then ln -sfn "$MOUNTPOINT" /data; else echo "/data exists and is not a symlink; left alone." >&2; fi
    check_client
    ;;

  *)
    sed -n '2,8p' "$0"
    exit 1
    ;;
esac
