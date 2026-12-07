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

In CI (`.github/workflows/distro.yml`, on `main` or a manual run with the kind of ISO): the published repository is downloaded (or built with `build_repo`), the ISO is built in a privileged Void container, then booted in QEMU. The desktop ISO must reach the niri session: a probe of `SERIAL=1` builds reports it on the serial port, and a screenshot (`screen.png`) is kept with the ISO for 7 days as an artifact.

## The desktop live system

`distro/live/postsetup.sh` runs inside the image (`mklive.sh -x`): it creates the live user (`anon`) and runs `bootstrap.sh` in a chroot with `IMAGE=1`, which configures the image exactly like an installed machine (services, autologin into niri, dotfiles, fili-shell, applications) without installing packages or touching the build machine (no sysctl, no firewall load). The packages are the meta-packages of a physical machine (`fili-base`, `fili-desktop`, `fili-baremetal`, the free Intel and AMD GPU drivers), `fili-niri`, `fili-apps`, Chromium and the shell tools of `dev.txt` (no compilers). Microcode and NVIDIA drivers need the nonfree repository and are left to the installation. Nothing is saved: the session lives in RAM. The password of `anon` and `root` is `voidlinux` (void-mklive), `sudo` asks for none.

## Installing from the ISO

Boot the ISO (the `anon` session opens automatically, into niri for the desktop ISO), connect the network (the network menu of the bar, or a cable), then open **Install Filigrane** in the launcher, or run `fili-install`. The installer asks for the disk, the user and the machine name, then runs `install-void.sh`, which erases the whole disk and asks you to type its path to confirm. Then `bootstrap.sh --user-layer none` runs in the chroot and installs `fili-apps` from the embedded repository.

## Trying it in a virtual machine

`scripts/try-iso.sh --fetch` downloads the ISO of the last successful CI run, `scripts/try-iso.sh` boots it in QEMU with a window (UEFI, 4 GiB, a 30 GB virtual disk seen as `/dev/vda` by the installer), and `scripts/try-iso.sh --disk` boots the installed system. `--fresh` starts again from an empty disk. Needs `qemu-system-amd64`, `edk2-ovmf` and the `kvm` group.

## Limits of the prototype

- **Network required**: only the distribution's own packages are on the ISO; the ~650 Void packages are downloaded during installation.
- **Desktop live system untested on real hardware**: CI only boots it in QEMU (virtio GPU, software rendering).
- **No published repository**: the repository is neither hosted nor signed (it would need an `XBPS_PRIVKEY` CI secret and hosting, for example GitHub Pages). Updates therefore go through `git pull` then `./bootstrap.sh`, not yet through `xbps-install -Su`.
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
