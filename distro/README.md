# distro/: xbps repository and ISO

Prototype of a distribution built from this repository: **Filigrane**, the OS present like a watermark, leaving RAM and CPU to applications. Commands and packages use the short name `fili` (`distro.env`).
It is not a Void fork: the distribution stays downstream of Void (same mirrors, same security updates) and only maintains its own layer.

## How it fits together

| Piece | Role |
|---|---|
| Git repository (root) | The source: package lists, services, system settings, dotfiles, Rust tools. `bootstrap.sh` applies it |
| Layers | distribution (root) → hardware (`hardware/<machine>`) → personal (`users/<login>`, never in the ISO) |
| xbps repository (`build-repo.sh`) | `fili-<app>`: one package per tool in `apps/`, already built, no cargo needed (version from `Cargo.toml`, revision `_N` = commits touching `apps/<app>`, so every change to a tool is an update; dependencies in `apps/<app>/package.env`). `fili-apps`: meta-package depending on all of them. `fili-<list>`: one meta-package per `packages/<list>.txt` |
| `fili-niri` (`niri/`) | niri with the Filigrane patch, replacing Void's `niri` until niri fixes [#2691](https://github.com/niri-wm/niri/issues/2691): rebuilt every day from Void's template by `.github/workflows/niri.yml`, with alerts (see `niri/README.md`) |
| ISO (`build-iso.sh`) | Live system (`void-mklive`): the Filigrane desktop itself (default, `ISO_KIND=desktop`) or a Void console (`ISO_KIND=console`), with the xbps repository, a generic copy of the git repository and the `fili-install` installer |

Philosophy (see `AGENTS.md`): the OS leaves RAM and CPU to the browser, agents and containers. Native Void packages come first, with no unnecessary daemon, no Electron, JVM or resident Node. Home-made tools are Rust binaries. `budget` measures how well this rule is kept.

## Building

```
distro/build-repo.sh              # no root: distro/out/repo (unsigned packages)
distro/build-repo.sh --app fili-file   # a single tool, no meta-packages (cargo cache kept in FILI_TARGET_DIR)
sudo distro/build-iso.sh          # root (void-mklive mounts and chroots): distro/out/fili-live-desktop-x86_64-<date>.iso
sudo ISO_KIND=console distro/build-iso.sh   # console only, smaller
```

Instead of building the repository, the published one can be downloaded into `distro/out/repo` (`gh release download repo -D distro/out/repo`).

In CI (`.github/workflows/distro.yml`, on `main` or a manual run with the kind of ISO): the published repository is downloaded (or built with `build_repo`), the ISO is built in a privileged Void container, then booted in QEMU. The desktop ISO must reach the niri session: a probe of `SERIAL=1` builds reports it on the serial port, and a screenshot (`screen.png`) is kept with the ISO for 7 days as an artifact. The probe only checks the processes, and the CI VM has no 3D acceleration, so its screenshot shows the console: without 3D, niri does not draw on a virtual GPU. On `main`, a desktop ISO that passed replaces the one of the `iso` release (`fili-live-desktop-x86_64.iso` and its SHA-256), the public download. A release asset must stay under 2 GiB: the build checks it, and `build-iso.sh` compresses with 1 MiB blocks and the x86 filter.

## The desktop live system

`distro/live/postsetup.sh` runs inside the image (`mklive.sh -x`): it creates the live user (`anon`) and runs `bootstrap.sh` in a chroot with `IMAGE=1`, which configures the image exactly like an installed machine (services, autologin into niri, dotfiles, fili-shell, applications) without installing packages or touching the build machine (no sysctl, no firewall load). The packages are the meta-packages of a physical machine (`fili-base`, `fili-desktop`, `fili-baremetal`, the free Intel and AMD GPU drivers), `fili-niri`, `fili-apps`, Chromium and the shell tools of `dev.txt` (no compilers). Microcode and NVIDIA drivers need the nonfree repository and are left to the installation. Nothing is saved: the session lives in RAM. The password of `anon` and `root` is `voidlinux` (void-mklive), `sudo` asks for none.

What the live session adds or shows:

- **No lock on idle**: `postsetup.sh` writes `~/.config/filigrane/power.toml` for `anon` with `lock = 0` (the screen still turns off after 10 minutes, 5 on battery). The installer does not copy the live home, so an installed system keeps the normal lock.
- **Default applications**: the files open with the Filigrane applications (`dotfiles/config/mimeapps.list`): music with Baladeur (`fili-music`, mp3, FLAC, M4A; Ogg and WAV stay on mpv), video with Cinéma (`fili-video`), Markdown with Carnet (`fili-notes`), PDF and images with Épreuve (`fili-preview`).
- **The fili-bar adapts to the machine**: without a battery (a desktop, a VM) the power module is a power button that opens the system menu; without an audio output the sound module says *unavailable*; without a Wi-Fi device the network panel is about the wired network and its restart button restarts `dhcpcd`.
- **Applications are packages** in `/usr/bin` (`fili-apps`): the distribution calls them by name, never through `~/.local/bin` (`tests/fili-shell/check-packaged-bin-paths.sh`).

## Installing from the ISO

Boot the ISO (the `anon` session opens automatically, into niri for the desktop ISO), connect the network (the network menu of the bar, or a cable), then open **Install Filigrane** in the launcher, or run `fili-install`. The installer asks for the disk, the user and the machine name, then runs `install-void.sh`, which erases the whole disk and asks you to type its path to confirm. Then `bootstrap.sh --user-layer none` runs in the chroot and installs `fili-apps` from the embedded repository.

## Trying it in a virtual machine

`scripts/try-iso.sh --fetch` downloads the ISO of the last successful CI run, `scripts/try-iso.sh` boots it in QEMU with a window (UEFI, 4 GiB, a 30 GB virtual disk seen as `/dev/vda` by the installer), and `scripts/try-iso.sh --disk` boots the installed system. `--fresh` starts again from an empty disk. Needs `qemu-system-amd64`, `qemu-img`, `edk2-ovmf` and the `kvm` group.

To rebuild and try a local ISO (the package cache of the host saves the downloads):

```
sudo XBPS_CACHE=/var/cache/xbps distro/build-iso.sh
scripts/try-iso.sh
```

The VM has a 3D virtual GPU (`virtio-vga-gl`: niri cannot drive a virtio GPU without 3D; `FILI_VM_GL=0` tries it anyway), a sound card played through the host's PipeWire, and a user-mode network (a cable for the guest, no Wi-Fi). `FILI_VM_RAM`, `FILI_VM_CPUS` and `FILI_VM_DISK` change its size. The QEMU monitor listens on `~/.local/share/filigrane/vm/monitor.sock` (`sendkey`, `mouse_move`); with the 3D GPU its `screendump` has no surface, so a capture is taken inside the guest: `niri msg action screenshot-screen --path /tmp/screen.png`.

## Limits of the prototype

- **Network required**: only the distribution's own packages are on the ISO; the ~650 Void packages are downloaded during installation.
- **Desktop live system untested on real hardware**: CI only boots it in QEMU (virtio GPU, software rendering).
- **Updates of the system files**: the packages come from the signed repository published in the `repo` release (`.github/workflows/repo.yml`, `DISTRO_REPO_URL`), but the dotfiles and settings still follow `git pull` then `./bootstrap.sh`.
- **Unused meta-packages**: `bootstrap.sh` still installs the lists one by one. The `fili-*` meta-packages are ready for the day the repository is published.
- **Repository copy without git history**: to follow updates, clone `DISTRO_GIT` instead.
- **x86_64 only** for the ISO, and UEFI only for installation, like `install-void.sh`.

## Publishing the repository

`.github/workflows/repo.yml` builds the packages in a Void container, signs them (`XBPS_PRIVKEY` secret) and uploads them to the assets of the GitHub release `repo`: only new versions are sent, the index goes last, old versions are removed. The address is `DISTRO_REPO_URL` in `distro.env`. Machines do not hard-code it: the `fili-repo` package (a dependency of `fili-base`) installs the `/etc/xbps.d/` configuration and the public signing key (`distro/repo/keys/`), so moving the repository to a domain name is one package update.

## Optional tools

`DISTRO_OPTIONAL_APPS` (`distro.env`) lists the tools that are built and published as packages of their own but are not required by
the `<distro>-apps` meta-package, so they are not installed by default. It is empty: Lia (`fili-ai`) and the extended display
(`fili-sidecar`) are installed with the rest.

A tool's `package.env` may set `REPLACES` (packages whose files the package takes over): `fili-ai` replaces the former packages
`fili-ai-daemon` and `fili-ai-session`, which avoids a file conflict on a machine that has them.
