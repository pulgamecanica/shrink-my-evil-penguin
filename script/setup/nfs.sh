#!/bin/bash
set -euo pipefail

SERVER_LAN_IP=${SERVER_LAN_IP:-192.168.1.106}
SERVER_TS_IP=${SERVER_TS_IP:-100.85.162.0}
PROD_IP=${PROD_IP:-192.168.1.104}
DEV_IP=${DEV_IP:-100.80.103.78}
EXPORT=/srv/data/media
MOUNTPOINT=/mnt/yoga-media
UID_GID=1000

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }

add_fstab() { # $1 = server address, $2 = mount options
  local line="$1:$EXPORT $MOUNTPOINT nfs4 nfsvers=4.2,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s,$2 0 0"
  mkdir -p "$MOUNTPOINT"
  umount -l "$MOUNTPOINT" 2>/dev/null || true
  sed -i "\# $MOUNTPOINT nfs4 #d" /etc/fstab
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
    grep -q '^vers3=n' /etc/nfs.conf || sed -i '/^\[nfsd\]/a vers3=n' /etc/nfs.conf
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
    install -d -o $UID_GID -g $UID_GID /srv/smep/scratch
    add_fstab "$SERVER_LAN_IP" "hard,timeo=600"
    check_client
    ;;

  dev)
    apt-get install -y nfs-common
    add_fstab "$SERVER_TS_IP" "hard,timeo=600,x-systemd.idle-timeout=10min"
    if [ -L /data ] || [ ! -e /data ]; then ln -sfn "$MOUNTPOINT" /data; else echo "/data exists and is not a symlink; left alone." >&2; fi
    check_client
    ;;

  *)
    sed -n '2,8p' "$0"
    exit 1
    ;;
esac
