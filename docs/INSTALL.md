# INSTALL.md

> [!CAUTION]
> This document records a one-time Arch Linux installation procedure
> for a blank machine. It is NOT a deployment or reinstallation script
> for the existing HomeLab server.
>
> The existing HomeLab system is already installed.
> Do NOT execute the partitioning, formatting, filesystem creation,
> or subvolume creation sections on the existing server.
>
> The existing disk layout, filesystem UUIDs, mount points, and
> Btrfs subvolumes are protected.
> Any destructive disk operation requires explicit approval
> after a separate review.
>
> For the existing server, use read-only inspection and verification
> commands only.

## Pre-install

### Check If the Computer Uses UEFI Boot

```bash
cat /sys/firmware/efi/fw_platform_size
test -d /sys/firmware/efi/efivars && echo "UEFI variables available"
```

Expected output:

```text
64
UEFI variables available
```

### Network Configuration

```bash
iwctl

device list
station <device> scan
station <device> get-networks

station <device> connect <SSID>

exit
```

Check if the connection is working:

```bash
ip -br addr
ip route
ping -c 4 1.1.1.1
ping -c 4 archlinux.org
```

Expected output:

```text

```

### Update System Clock

```bash
timedatectl set-ntp true
timedatectl status
```
### Set Up Mirrorlist

Insert the following two lines to the beginning of `/etc/pacman.d/mirrorlist`:

```text
Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/$repo/os/$arch
Server = https://mirrors.ustc.edu.cn/archlinux/$repo/os/$arch
```

## Disk Configuration

### Create New Partition Table

Investigate the disks:

```bash
lsblk -pf
fdisk -l <disk>
```

Create a new partition table:

```bash
cfdisk -z <disk>
```

Note that there may be more than one disk (for example `/dev/sda` and `/dev/sdb`), in which situation, you can repeatedly execute the aforementioned command.

### Format the Disk

```bash
mkfs.fat -F32 -n EFI /dev/sdb1
mkfs.btrfs -f -L ARCH /dev/sdb2
mkfs.ext4 -F -L DATA /dev/sda1
```

Verify:

```bash
lsblk -f
blkid
```

### Create Subvolumes

```bash
# Mount the Btrfs top-level subvolume
mount -o subvolid=5 /dev/sdb2 /mnt

# Create system subvolumes
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@log
btrfs subvolume create /mnt/@pkg
btrfs subvolume create /mnt/@snapshots
btrfs subvolume create /mnt/@swap

# Verify
btrfs subvolume list /mnt

umount /mnt
```

### Mount the System

Mount the system disk:

```bash
# Mount the root subvolume
mount -o compress=zstd:3,noatime,space_cache=v2,subvol=@ /dev/sdb2 /mnt

# Create mount points
mkdir -p /mnt/{efi,home,var/log,var/cache/pacman/pkg,.snapshots,swap,sda}

# Mount system subvolumes
mount -o compress=zstd:3,noatime,space_cache=v2,subvol=@home /dev/sdb2 /mnt/home
mount -o compress=zstd:3,noatime,space_cache=v2,subvol=@log /dev/sdb2 /mnt/var/log
mount -o compress=zstd:3,noatime,space_cache=v2,subvol=@pkg /dev/sdb2 /mnt/var/cache/pacman/pkg
mount -o compress=zstd:3,noatime,space_cache=v2,subvol=@snapshots /dev/sdb2 /mnt/.snapshots

# Mount the dedicated swap subvolume
mount -o compress=zstd:3,noatime,space_cache=v2,subvol=@swap /dev/sdb2 /mnt/swap

# Mount EFI partition
mount /dev/sdb1 /mnt/efi
```

Mount the data disk:

```bash
mount -o noatime /dev/sda1 /mnt/sda
```

Check if everything is OK:

```bash
df -h
findmnt -R /mnt
findmnt /mnt
findmnt /mnt/efi
findmnt /mnt/boot
```

The ESP is mounted at `/efi`. `/boot` remains a directory on the root
filesystem; do not mount the ESP at `/boot` in this layout.

## Basic Installation

### System Installation

```bash
pacstrap -K /mnt \
  base linux linux-lts linux-firmware intel-ucode \
  btrfs-progs e2fsprogs smartmontools networkmanager neovim sudo zram-generator snapper
```

### Generate Swapfile

```bash
btrfs filesystem mkswapfile --size 8g --uuid clear /mnt/swap/swapfile
chmod 600 /mnt/swap/swapfile

ls -lh /mnt/swap/swapfile
lsattr /mnt/swap/swapfile
btrfs inspect-internal map-swapfile /mnt/swap/swapfile

swapon /mnt/swap/swapfile
```

Make sure that CoW isn't turned on for swapfile:

```bash
lsattr /mnt/swap/swapfile
```

Expected output: `C` in the output.

### Generate fstab

```bash
genfstab -U /mnt > /mnt/etc/fstab
```

Check if `/swap` is mounted:

```bash
findmnt /mnt/swap
cat /mnt/etc/fstab
```

Check if `/swap/swapfile` is added to `/mnt/etc/fstab`:

```bash
grep -nF '/swap/swapfile' /mnt/etc/fstab
```

If there is no output, you should manually add `swapfile` line into `/mnt/etc/fstab`:

```ini
/swap/swapfile none swap defaults 0 0
```

Verify:

```bash
grep -cF '/swap/swapfile' /mnt/etc/fstab
findmnt --verify --tab-file /mnt/etc/fstab
```

Expected output: `1`.

## Post-install

```bash
arch-chroot /mnt
```

### Time

```bash
timedatectl list-timezones
timedatectl set-timezone <timezone>
hwclock --systohc
timedatectl status
```

### Localization

Generate localization config:

- Uncomment `en_US.UTF-8 UTF-8` in `/etc/locale.gen`.
- Run `locale-gen` in bash.
- Add `LANG=en_US.UTF-8` to `/etc/locale.conf`.

Verify:

```bash
locale
locale -a
```

### Set Hostname and /etc/hosts

```bash
nvim /etc/hostname
nvim /etc/hosts
```

Verify:

```bash
hostnamectl status
```

### Set Root Password

```bash
passwd
```

### Configure GRUB

```bash
pacman -S grub efibootmgr

grub-install --target=x86_64-efi --efi-directory=/efi --bootloader-id=ARCH
```

Edit GRUB configurations:

```bash
nvim /etc/default/grub
```

- Change `GRUB_TOP_LEVEL` to `/boot/vmlinuz-linux-lts`.
- In `GRUB_CMDLINE_LINUX_DEFAULT`:
  - delete `quiet` to show logs when booting;
  - set `loglevel` from `3` to `5`;
  - add `modprobe.blacklist=iTCO_wdt,nouveau`.
  - add `zswap.enabled=0`.

Generate GRUB configuration file:

```bash
grub-mkconfig -o /boot/grub/grub.cfg
```

### Initialize Btrfs Environment Block

```bash
grub-editenv - set ok=1
grub-editenv - list
```

Expected output:

```text
env_block=512+1
ok=1
```

### Configure ZRAM

Edit configuration file:

```bash
nvim /etc/systemd/zram-generator.conf
```

```ini
[zram0]
zram-size = ram
compression-algorithm = zstd
swap-priority = 100
fs-type = swap
```

### Configure Network

```bash
systemctl enable NetworkManager
```

Change the network backend to `iwd`.

```bash
pacman -S iwd
mkdir -p /etc/NetworkManager/conf.d
```

Edit configuration file:
```bash
nvim /etc/NetworkManager/conf.d/iwd.conf
```

```ini
[device]
wifi.backend=iwd
```

Enable services:

```bash
systemctl enable iwd
```

### Create an Admin Account

```bash
useradd -m -G wheel -s /bin/bash admin
passwd admin
```

Set default text editor:

```bash
nvim /etc/environment
```

```ini
EDITOR=nvim
```

Edit `/etc/sudoers`:

```bash
EDITOR=nvim visudo
```

Uncomment `%wheel ALL=(ALL:ALL) ALL`.

### Exit Chroot and Reboot

```bash
exit
```

Now we're in live environment again. Reboot and unplug the udisk.

```bash
reboot
```

### Connect Network

```bash
sudo systemctl enable --now NetworkManager
nmtui
```

### Configure SSH Login and Disable Password Login

Enable ssh on the homelab server:

```bash
sudo pacman -S openssh
sudo systemctl enable --now sshd.service
sudo systemctl status sshd.service
```

Generate SSH key on your laptop:

```bash
ssh-keygen -t ed25519 -a 64 -f ~/.ssh/admin@homelab -C admin@homelab
```

Check the server's SSH fingerprint:

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Transfer `~/.ssh/admin@homelab.pub` to `~/.ssh/authorized_keys` on the server：

```powershell
Get-Content $env:USERPROFILE\.ssh\admin@homelab.pub | ssh admin@192.168.2.100 "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

Add the newly generated key to Windows SSH Agent

```powershell
ssh-add -l
ssh-add "$env:USERPROFILE\.ssh\admin@homelab"
```

Copy [`10-hardening.conf`](../config/etc/ssh/sshd_config.d/10-hardening.conf) to `/etc/ssh/sshd_config.d/10-hardening.conf`, then `sshd -t` to see if there is any error.

Verify:

```bash
sudo sshd -t
sudo sshd -T | grep -E 'pubkeyauthentication|passwordauthentication'
sudo systemctl reload sshd
```

### Snapper

Install snapper:

```bash
pacman -S snapper grub-btrfs inotify-tools snap-pac

reboot
```

Initialize snapper:

```bash
sudo -i

systemctl enable --now grub-btrfsd

# Initialize snapper for /
umount /.snapshots
rmdir /.snapshots
snapper -c root create-config /
btrfs subvolume delete /.snapshots
mkdir /.snapshots
mount -a

# Initialize snapper for /home
snapper -c home create-config /home

exit
```

Configure snapper policies:

```bash
sudo snapper -c root get-config
sudo nvim /etc/snapper/configs/root
sudo nvim /etc/snapper/configs/home
```

Enable timers:

```bash
sudo systemctl enable --now snapper-timeline.timer
sudo systemctl enable --now snapper-cleanup.timer
```

Create first snapshots:

```bash
snapper -c root create -d "before containers"
snapper -c home create -d "before containers"
```

Verify:

```bash
findmnt /.snapshots
btrfs subvolume list /
snapper -c root list
snapper -c home list
```

Regenerate GRUB configuration file:

```bash
sudo grub-mkconfig -o /boot/grub/grub.cfg
```

### Initramfs

```bash
sudo mkinitcpio -P
```

确认两个内核的 initramfs 均生成成功。默认 `HOOKS` 已包含 `filesystems`; 系统盘 Btrfs 与数据盘 ext4 均不需要额外手动加入。

### Configure sysctl

Copy [`90-homelab.conf`](../config/etc/sysctl.d/90-homelab.conf) to `/etc/sysctl.d/90-homelab.conf`, then:

```bash
sudo sysctl --system
```

### Log Configuration

Copy [`10-homelab.conf`](../config/etc/systemd/journald.conf.d/10-homelab.conf) to `/etc/systemd/journald.conf.d/10-homelab.conf`, then:

```bash
sudo systemctl restart systemd-journald
```

### Disable Sleep When Lid Closed

Copy [`10-homelab.conf`](../config/etc/systemd/logind.conf.d/10-homelab.conf) to `/etc/systemd/logind.conf.d/10-homelab.conf`, then:

```bash
sudo systemctl restart systemd-logind
sudo systemd-analyze cat-config systemd/logind.conf
sudo systemctl status systemd-logind
sudo journalctl -u systemd-logind -b
```

### Configure Sensors

```bash
sudo pacman -S --needed lm_sensors
sensors
```

### Enable Basic Services

```bash
sudo systemctl enable --now systemd-timesyncd
sudo systemctl enable --now fstrim.timer
```

Verify:

```bash
timedatectl status
systemctl status systemd-timesyncd --no-pager
systemctl status fstrim.timer --no-pager
```

### Reboot

```bash
reboot
```

## Verify Installation

Log in as `admin`.

### Verify GRUB

```bash
findmnt /efi
find /efi/EFI -maxdepth 2 -type f
efibootmgr -v
grub-probe /
test -s /boot/grub/grub.cfg && echo "GRUB config exists"
grep -E 'menuentry|submenu' /boot/grub/grub.cfg
```

```bash
id $(whoami)
uname -r
cat /proc/cmdline
findmnt / /efi /home /var/log /var/cache/pacman/pkg /.snapshots /swap /sda
sudo btrfs subvolume list /
lsblk -f
df -T /sda
swapon --show
zramctl
sudo systemctl status systemd-zram-setup@zram0.service --no-pager
sudo journalctl -b -p err --no-pager
```

- GRUB 是当前实际使用的 UEFI bootloader。
- GRUB 默认启动 linux-lts。
- 普通 linux 内核可以从 GRUB 菜单中手动选择。
- /boot/grub/grub.cfg 存在且包含两个内核的启动项。
- /efi/EFI/ARCH/ 下存在 GRUB EFI 文件。
- 当前默认启动 `linux-lts`
- `/` 挂载参数含 `subvol=@`。
- `/efi` 是 FAT32 ESP。
- `swapon --show` 同时显示 `/swap/swapfile` 与 `/dev/zram0`, zram 优先级更高。

### ZRAM

```bash
zramctl
swapon --show
```

如果更新了内核或 NVIDIA 驱动, 重启后再验证：

```bash
sudo mkinitcpio -P
sudo reboot
```

系统盘 Btrfs 健康检查：

```bash
sudo btrfs device stats /
sudo btrfs scrub start -B /
```

数据盘 ext4 健康检查（ext4 不提供 `btrfs scrub`）：

```bash
sudo tune2fs -l /dev/sda1 | grep -E 'Filesystem state|Filesystem features|Last checked'
sudo smartctl -a /dev/sda
# 仅在 /sda 已卸载时执行只读检查：
# sudo fsck.ext4 -fn /dev/sda1
```

系统盘 Btrfs 快照只用于回滚, 数据盘 ext4 没有快照功能; 两者都不能替代 Restic 独立备份。真正备份见 `docs/MANAGE.md`。

## More to Read

- Containers Setup: [`CONTAINER.md`](./CONTAINER.md).
- Caddy, Tailscale, Cloudflared, firewalld, DNS: [`NETWORK.md`](./NETWORK.md).
- Ansible, Cockpit, Prometheus + Grafana, Restic：[`MANAGE.md`](./MANAGE.md).
