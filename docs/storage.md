# Storage, Directories and Ownership

> **Status:** storage layout is **Confirmed** at the device/filesystem level and
> a **design** at the directory level. The directories below are designs and do
> not imply that they exist. Every value marked **To be check from server** must
> be read from the live system before any write.
> **Never** treat a device name as an identity: verify UUID, filesystem type,
> mount point and mount options.

---

## 1. Protected storage baseline (Confirmed)

| Device | Size | Filesystem | Mount point | Role |
|---|---|---|---|---|
| `/dev/sdb` | 128 GB | Btrfs (multiple subvolumes) | `/` | operating system |
| `/dev/sdb1` | — | FAT32 ESP | `/efi` | bootloader |
| `/dev/sda` | 480 GB | ext4 | `/sda` | applications and user data |
| cold backup disk | 1 TB external | ext4 | `${COLD_BACKUP_MOUNTPOINT}` | Restic repository (not permanently mounted) |

From `docs/INSTALL.md`, the Btrfs subvolumes are `@` (root), `@home`,
`@log`, `@pkg`, `@snapshots`, `@swap`. `/sda` is at the same level as
`/home` and `/usr` and is **not** a symlink or a relocated system directory.

### 1.1 Hard prohibitions

Any operation that would do one of the following is **forbidden** and must stop
and ask the user:

- re-partition `/dev/sda` or `/dev/sdb`;
- run `mkfs.*`, `mkswap`, `sgdisk`, `parted`, `fdisk`/`cfdisk` write mode,
  `btrfs filesystem delete`, `btrfs subvolume delete` of an existing subvolume
  (except the explicitly documented Snapper workflow, which is separate and
  requires approval);
- change the `/sda` mount point, device name, filesystem, or mount options
  that affect data visibility (`noatime` may be added only with approval);
- move system-critical directories (`/usr`, `/var`, `/etc`, `/home`, `/boot`,
  `/efi`) to `/sda`;
- write appdata before verifying the mount;
- introduce LUKS or re-encrypt;
- delete or overwrite existing directories under `/sda` that are not explicitly
  owned by this project.

### 1.2 Read-only inspection (Phase 0, repeat before any storage write)

```bash
lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,UUID,MOUNTPOINTS
blkid
findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS
findmnt / /efi /home /var/log /var/cache/pacman/pkg /.snapshots /swap /sda
df -hT / /sda
sudo btrfs subvolume list /
sudo btrfs filesystem usage /
sudo tune2fs -l /dev/sda1    # read-only; confirm the device is the ext4 DATA disk first
sudo smartctl -a /dev/sda
sudo smartctl -a /dev/sdb
getent passwd; getent group
```

Acceptance for this step: the observed **UUIDs** are recorded in
`docs/variables.md` (`SDB_UUID`, `SDA_UUID`), the `/sda` source UUID matches
`SDA_UUID`, the filesystem is `ext4`, and the mount is `rw,noatime`.

`findmnt --verify` must not report an error in `/etc/fstab`.

---

## 2. Directory layout (design)

The project uses **`appdata`**, never `apps`. Container images are separate from
configuration, which is separate from user data, which is separate from backup.

```text
/sda/
├── containers/
│   ├── images/                       # exported image archives only (podman save/load)
│   └── storage/
│       ├── podman/                   # rootless graphroot for user "podman"
│       ├── vaultwarden/              # rootless graphroot for user "vaultwarden"
│       └── rootful/                  # rootful graphroot (Technitium only)
├── appdata/
│   ├── postgres/
│   │   ├── data/                     # shared PostgreSQL cluster (nextcloud, paperless)
│   │   └── dumps/                    # logical dumps before Restic (staging)
│   ├── vaultwarden/
│   │   ├── data/                     # Vaultwarden application data
│   │   └── postgres/                 # isolated PostgreSQL cluster
│   ├── nextcloud/
│   │   ├── html/                     # Nextcloud code/config volume
│   │   └── cache/                    # non-critical cache (not backed up)
│   ├── nextcloud-cache/              # Valkey data (nextcloud-cache)
│   ├── paperless-ngx/
│   │   ├── data/                     # SQLite-free config + search index (if any)
│   │   └── ...
│   ├── paperless-cache/              # Valkey data (paperless-cache)
│   ├── bentopdf/
│   ├── jellyfin/
│   │   ├── config/
│   │   └── cache/                    # not backed up
│   ├── technitium/
│   │   └── config/                   # DNS zones, settings
│   ├── prometheus/
│   │   ├── data/                     # TSDB
│   │   └── config/                   # rendered prometheus.yml + rules (Git source in configs/)
│   ├── alertmanager/
│   │   └── data/
│   ├── grafana/
│   │   ├── data/                     # grafana.db, plugins
│   │   └── provisioning/             # datasources + dashboards (Git source in configs/)
│   └── ntfy/                         # reserved; not deployed initially
├── data/
│   ├── nextcloud/                    # user files (external storage mount for Nextcloud)
│   ├── jellyfin/                     # media library (current location, Confirmed)
│   └── paperless-ngx/
│       ├── media/                    # original + archive documents
│       ├── consume/                  # inbox
│       └── export/                   # export output
└── backups/
    ├── staging/                      # short-lived dump staging (also backed up if a run is interrupted)
    └── restic-cache/                 # local Restic cache (regenerable, not backed up)
```

Rules:

- `containers/` holds **only** image storage/archives; no appdata.
- `appdata/<service>` holds configuration and service-private state.
- `data/<service>` holds user documents/media; a container rebuild must never
  touch it.
- `backups/staging` is transient; the authoritative backup is the encrypted
  Restic repository on the **cold** disk.
- PostgreSQL and Valkey data directories are **not** inside an application
  directory (except Vaultwarden's isolated instance, which is intentionally
  under `appdata/vaultwarden/`).
- Prometheus TSDB and Grafana's database are separate from configuration.

What is **not** backed up because it can be regenerated: container images,
`containers/storage`, caches (`nextcloud/cache`, `jellyfin/cache`),
`backups/restic-cache`, journal files beyond the retention policy, and
`/var/cache/pacman/pkg` (already a separate subvolume).

---

## 3. Ownership and permission model

All service UIDs/GIDs are **To be provided by user** after a read-only check.
The numbers below are **placeholders**, not assignments.

| Path | Owner | Group | Mode | Rationale |
|---|---|---|---|---|
| `/sda` | `root` | `root` | `0755` | shared top-level mount, no recursive chmod |
| `/sda/containers` | `root` | `root` | `0755` | structure only |
| `/sda/containers/storage/podman` | `${PODMAN_UID}` | `${PODMAN_GID}` | `0700` | rootless image store |
| `/sda/containers/storage/vaultwarden` | `${VAULTWARDEN_UID}` | `${VAULTWARDEN_GID}` | `0700` | isolated image store |
| `/sda/containers/storage/rootful` | `root` | `root` | `0700` | rootful image store |
| `/sda/appdata/<podman-app>` | `${PODMAN_UID}` | `${PODMAN_GID}` | `0750` | private config, group read |
| `/sda/appdata/vaultwarden` | `${VAULTWARDEN_UID}` | `${VAULTWARDEN_GID}` | `0700` | isolated secrets/state |
| `/sda/appdata/postgres/data` | `999:999` mapped via subuid (see §4) | — | `0700` | PostgreSQL image runs as UID/GID 999 |
| `/sda/data/nextcloud` | `${PODMAN_UID}` | `${PODMAN_GID}` | `0750` | user files |
| `/sda/data/jellyfin` | `${PODMAN_UID}` | `${PODMAN_GID}` | `0750` | media |
| `/sda/data/paperless-ngx` | `${PODMAN_UID}` | `${PODMAN_GID}` | `0750` | documents |
| `/sda/backups` | `root` | `root` | `0700` | only Restic (root) writes |
| `/etc/caddy` | `root` | `${CADDY_GID}` | `0750`; config `0640` | readable by the Caddy group only |
| `/etc/caddy/env` | `root` | `${CADDY_GID}` | `0640` | DNS API token, never in Git |
| `/etc/cloudflared` | `root` | `${CLOUDFLARED_GID}` | `0750`; token `0640` | token readable by cloudflared only |
| `/etc/restic/password` | `root` | `root` | `0600` | Restic password (also hand-copied) |
| `/var/lib/caddy` | `${CADDY_UID}` | `${CADDY_GID}` | `0700` | certificates/state |
| `/var/log/caddy` | `${CADDY_UID}` | `${CADDY_GID}` | `0750` | only if file logging is enabled |

**Forbidden:** `chmod -R 777`, granting the whole `/sda` to a container,
mounting `/sda` into a container, making appdata world-readable, or using the
`root` group as a shortcut.

### 3.1 Why appdata is `0750`, not `0777`

Rootless containers run in a user namespace. The container's internal UID maps
to a host subordinate UID, so the host directory must be owned by the **mapped**
UID. The correct recipe is to create the directory as the owning account and
then map the internal UID explicitly, for example (read the image's
documentation for its internal UID first):

```bash
# Example pattern only; substitute the verified internal UID/GID and paths.
sudo -u podman podman unshare chown -R <container_uid>:<container_gid> /sda/appdata/<service>
sudo -u podman podman unshare stat -c '%u:%g %a %n' /sda/appdata/<service>
```

Never solve a permission error by widening modes to `777`; either map the
internal UID correctly or set `User=`/`Group=` in the Quadlet file to a UID the
image supports.

---

## 4. Rootless and rootful container storage

Both rootless accounts and rootful Podman must store images on `/sda`, not on
the 128 GB system disk.

### 4.1 Rootless `storage.conf`

Path: `~<owner>/.config/containers/storage.conf` (per account: `podman`,
`vaultwarden`).

```toml
[storage]
# Images and writable layers live on the data disk.
driver = "overlay"
graphroot = "/sda/containers/storage/<owner>"
runroot = "/run/user/<owner_uid>/containers"

[storage.options.overlay]
# Keep the overlay metadata on the data disk as well.
mount_program = "/usr/bin/fuse-overlayfs"
```

`mount_program` is needed only when the kernel's native overlay on the chosen
filesystem is not usable for rootless Podman; verify with
`podman info --format '{{.Store.GraphDriverName}}'` and, if native overlay
works, omit `mount_program`. **To be check from server.**

`runroot` must be on a temporary filesystem (`/run/user/<uid>`), not `/sda`.

### 4.2 Rootful `storage.conf`

Path: `/etc/containers/storage.conf`. Change only `graphroot` (and `runroot`
only if the distribution default conflicts):

```toml
[storage]
driver = "overlay"
graphroot = "/sda/containers/storage/rootful"
runroot = "/run/containers/storage"
```

This is a **host-wide** change. Before applying it:

1. record `podman info --format '{{.Store.GraphRoot}}'`;
2. list existing images and containers (`podman images`, `podman ps -a`);
3. if images already exist, either accept re-pull or perform a reviewed
   migration; **do not** delete storage without approval;
4. create the directory with `root:root 0700` before restarting anything.

Because it affects the rootful store, it is an **approval-gated** change
(`deployment.md` Phase 2, gate G2).

### 4.3 `containers/images`

`/sda/containers/images` is only for offline archives produced by
`podman save` and consumed by `podman load` (air-gapped rollback of a pinned
image). It is not an active graphroot.

---

## 5. Disk-space plan (480 GB)

The following are **planning ceilings**, not reservations:

| Area | Planned ceiling | Notes |
|---|---:|---|
| `/sda/containers` (images, layers) | 60 GB | prune unused images; pinned versions are re-pullable |
| `/sda/appdata` | 40 GB | config, indexes, PostgreSQL clusters |
| `/sda/appdata/prometheus/data` | 15 GB hard cap | enforced by retention-by-size plus time retention |
| `/sda/data` (Nextcloud/Paperless/Jellyfin) | 300 GB | user data; monitor and migrate before full |
| `/sda/backups/staging` | 10 GB | transient DB dumps |
| `/sda/backups/restic-cache` | 5 GB | regenerable |
| free space reserve | ≥ 50 GB | ext4 performance and emergency room |

Prometheus must have **both** a time retention (90 days) and a size cap. A
TSDB that fills `/sda` causes application write failures, so the size cap is
mandatory (see `monitoring.md`).

### 5.1 Monitoring disk usage

- `node_filesystem_avail_bytes` rules: warning < 20 %, critical < 10 %.
- Inode usage rules as well (small-file workloads under `/sda/data`).
- `btrfs filesystem usage` and `btrfs device stats` for the system disk.
- ext4 has no scrub; rely on SMART + `tune2fs` + periodic read-only `fsck -n`
  when unmounted.

---

## 6. Mount verification and write guards

### 6.1 Pre-write guard

Every deployment script and every backup script sources
`scripts/lib/guards.sh`, which implements:

```bash
# Abort unless /sda is the expected ext4 filesystem with the expected UUID.
findmnt --target /sda --output SOURCE,FSTYPE,OPTIONS --noheadings
lsblk --noheadings --output UUID "$(findmnt --target /sda --output SOURCE --noheadings)"
```

The guard fails closed if:

- `/sda` is not a mount point (`mountpoint -q /sda` fails);
- the source UUID does not equal `SDA_UUID`;
- the filesystem is not `ext4`;
- `/sda` is not writable by the invoking account;
- the target directory is a symlink that escapes `/sda`;
- the cold disk UUID does not equal `COLD_BACKUP_UUID` (backup only).

A mount that exists but is the **wrong** device is more dangerous than an
unmounted path, because writes succeed. The UUID check is not optional.

### 6.2 Bootstrap order

`/sda` is mounted by `/etc/fstab` at boot. Container units declare
`RequiresMountsFor=/sda/appdata` (or `/sda/data`), so systemd will not start
them before the mount. The fstab entry is generated by `genfstab -U` and uses
UUIDs, not device names. It must not be edited without approval.

---

## 7. Filesystem maintenance

### 7.1 Btrfs (system disk)

```bash
sudo btrfs device stats /
sudo btrfs scrub start -B /
sudo btrfs filesystem usage /
sudo btrfs subvolume list /
snapper -c root list
snapper -c home list
```

- Scrub monthly (systemd timer or manual with recorded date).
- `device stats` must stay at zero errors; a non-zero value is an alert
  condition, not a normal state.
- Snapper's `/.snapshots` and `@snapshots` are for **system rollback**, not
  user-data backup. See `maintenance.md`.
- Never run a recursive `chown`/`chmod` from `/`.

### 7.2 ext4 (data disk)

```bash
sudo tune2fs -l /dev/sda1 | grep -E 'Filesystem state|Filesystem features|Last checked|Reserved block count'
sudo smartctl -a /dev/sda
# only while /sda is unmounted:
sudo fsck.ext4 -fn /dev/sda1
```

`fsck` in read-only mode is permitted only when `/sda` is unmounted; running it
on a mounted filesystem is forbidden. Never run a repairing `fsck` without a
fresh backup and explicit approval.

### 7.3 SMART and temperature

SMART is monitored by `smartctl_exporter`; temperature and fans by
`lm-sensors` via node-exporter's hwmon collector. A failing SMART attribute is
an **alert**, and replacement planning starts before the disk fails. See
`monitoring.md` §5 and `troubleshooting.md` §18.

---

## 8. Future disks and relocation

- Application configuration references **mount points**, never `/dev/sdX`.
- Data roots are variables (`${NEXTCLOUD_DATA_ROOT}`, `${JELLYFIN_DATA_ROOT}`,
  `${PAPERLESS_DATA_ROOT}`), defined once in `configs/env.example`.
- Adding a disk means: verify it is new, create a filesystem on the **new**
  device only, mount it at a new mount point (e.g. `/mnt/media2`), copy with
  `rsync -aHAX --info=progress2`, verify checksums, switch the variable,
  restart the service, keep the old copy for a rollback window.
- Jellyfin's data root is `/sda/data/jellyfin` today; it must be able to move to
  a new mount with a variable change only.
- Moving data is a destructive operation for the destination and requires an
  explicit approval with a rollback plan.

---

## 9. Storage acceptance checklist

- [ ] `findmnt /sda` shows the ext4 UUID equal to `SDA_UUID`.
- [ ] `/sda` mount point unchanged; filesystem types unchanged.
- [ ] `btrfs subvolume list /` matches the recorded baseline (no new or deleted
      subvolume).
- [ ] All planned directories exist with the intended owner/mode
      (`stat -c '%U:%G %a %n'`).
- [ ] No directory under `/sda` is mode `0777`.
- [ ] Rootless `podman info` graphroot is on `/sda` for both users.
- [ ] Rootful `podman info` graphroot is on `/sda` (if the migration was
      approved).
- [ ] `/sda` free space ≥ 50 GB after deployment.
- [ ] SMART attributes for `/dev/sda` and `/dev/sdb` pass.
- [ ] Cold disk UUID check fails closed when unmounted (tested with the disk
      disconnected, see `backup-restore.md`).
