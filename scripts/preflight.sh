#!/usr/bin/env bash
# scripts/preflight.sh
# Phase 0: READ-ONLY inventory of the existing server.
# This script changes nothing. Run as `admin` (it may use sudo for read-only
# commands). Review the output and fill docs/variables.md.

set -u
set -o pipefail

section() { printf '\n=== %s ===\n' "$*"; }
show() { printf '\n$ %s\n' "$*"; "$@" 2>&1 || printf '[command failed: %s]\n' "$*"; }
show_sudo() { printf '\n# %s\n' "$*"; sudo -n "$@" 2>&1 || printf '[skipped: sudo -n failed]\n'; }

printf 'HomeLab Phase 0 read-only preflight\nDate: %s\nUser: %s\nHost: %s\n' \
    "$(date -Is)" "$(id -un)" "$(hostnamectl --static 2>/dev/null || hostname)"

section "OS and kernel"
show cat /etc/os-release
show uname -a
show uname -r
show bootctl status

section "Installed packages (versions)"
show pacman -Q linux linux-lts podman caddy cloudflared firewalld snapper snap-pac grub-btrfs restic ansible btrfs-progs smartmontools lm_sensors
show podman --version
show systemctl --version

section "Running kernel packages and boot entry"
show efibootmgr -v
show cat /proc/cmdline
show ls /boot

section "Disks, filesystems, UUIDs"
show lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,UUID,MOUNTPOINTS
show blkid
show findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS
show findmnt / /efi /home /var/log /var/cache/pacman/pkg /.snapshots /swap /sda
show df -hT
show df -i

section "Btrfs / snapshots"
show_sudo btrfs subvolume list /
show_sudo btrfs filesystem usage /
show_sudo btrfs device stats /
show snapper -c root list
show snapper -c home list
show systemctl status grub-btrfsd --no-pager
show systemctl status snapper-timeline.timer snapper-cleanup.timer --no-pager

section "Users, groups, subordinate IDs"
show getent passwd
show getent group
show cat /etc/subuid
show cat /etc/subgid
show id admin
show loginctl list-users
show loginctl show-user podman --property=Linger

section "Memory, swap, zram"
show free -h
show swapon --show
show zramctl
show systemctl status systemd-zram-setup@zram0.service --no-pager

section "Kernel pressure and limits"
show cat /proc/sys/kernel/kptr_restrict
show cat /proc/sys/kernel/unprivileged_bpf_disabled
show sysctl fs.inotify.max_user_watches fs.inotify.max_user_instances

section "Network"
show ip -br addr
show ip route
show ip -br link
show resolvectl status
show cat /etc/resolv.conf
show tailscale status
show tailscale ip -4

section "Listeners"
show ss -lntup
show ss -lunp

section "Firewall"
show firewall-cmd --state
show firewall-cmd --get-active-zones
show firewall-cmd --list-all-zones

section "Podman (existing state; read-only)"
show podman info --format '{{.Store.GraphRoot}} {{.Store.GraphDriverName}} {{.Store.RunRoot}}'
show podman network ls
show podman ps -a
show podman images
show_sudo podman network ls
show_sudo podman ps -a
show_sudo podman images
show ls -la /etc/containers
show ls -la /etc/containers/systemd

section "Existing container/Quadlet files (read-only)"
show find /home -maxdepth 6 -path '*/.config/containers/systemd/*' -type f
show find /home -maxdepth 5 -name 'storage.conf' -o -name 'containers.conf'

section "Existing service state"
show systemctl --failed
show systemctl --user --failed
show systemctl list-timers --all
show systemctl status caddy cloudflared cockpit.socket --no-pager

section "Health warnings"
show journalctl -b -p err --no-pager
show_sudo smartctl -a /dev/sda
show_sudo smartctl -a /dev/sdb
show_sudo tune2fs -l /dev/sda1

printf '\n=== End of read-only preflight ===\n'
printf 'Nothing was modified. Record observed values in docs/variables.md and\n'
printf 'compare the disk layout with docs/HANDOVER.md before Phase 1.\n'
