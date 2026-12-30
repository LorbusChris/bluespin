# bluespin

Custom [bootc](https://bootc-dev.github.io/bootc/) desktop images built on
[Fedora Silverblue](https://fedoraproject.org/atomic-desktops/silverblue/),
taking some configuration and plenty of inspiration from
[Bluefin](https://projectbluefin.io/) — without building on it. Everything
layered on top of the base is a recorded decision in this repo; the desktop
ones live in [docs/desktop-defaults.md](docs/desktop-defaults.md).

## Variants

| Image | Purpose |
| --- | --- |
| `ghcr.io/lorbuschris/bluespin` | Fedora Silverblue plus full multimedia, curated GNOME apps, shell extensions and desktop defaults. `bluespin:45` is a multi-arch manifest: x86, and a generic aarch64 UEFI image that is not device-specific |
| `ghcr.io/lorbuschris/bluespin-dx` | Adds the developer layer ([dx.sh](build_files/dx.sh)): virtualisation, containers, tracing and packaging tools |
| `ghcr.io/lorbuschris/bluespin-surface` | Replaces the kernel with a [linux-surface](https://github.com/linux-surface/linux-surface)-patched kernel + `iptsd`, built in our [@mobility/surface](https://copr.fedorainfracloud.org/coprs/g/mobility/surface/) COPR, for Microsoft Surface devices |
| `ghcr.io/lorbuschris/bluespin-fp5` | The phone (aarch64): the [pocketblue](https://github.com/pocketblue/pocketblue) device layer for the Fairphone 5, the [@mobility/gnome-mobile](https://copr.fedorainfracloud.org/coprs/g/mobility/gnome-mobile/) shell and the [@mobility/sc7280](https://copr.fedorainfracloud.org/coprs/g/mobility/sc7280/) kernel, plus telephony ([fp5.sh](build_files/fp5.sh)) -- the device layer on the generic aarch64 bluespin image |
| `ghcr.io/lorbuschris/bluespin-server` | The headless one, on Fedora's own [bootc base](https://quay.io/repository/fedora/fedora-bootc) rather than Silverblue: file sharing, IMAP, UPS monitoring, backups, RAID and disk health, firewalld and Cockpit ([server.sh](build_files/server.sh)). amd64 only |

Each platform is built per Fedora branch, and the branch is the tag:
`bluespin:45`, `bluespin-dx:rawhide`. Three channel aliases follow
Fedora's lifecycle: `latest` points at the stable branch (45), `next`
at the branched pre-release -- also 45 until 46 branches from rawhide,
since between a release and the next branching there is none -- and
`rolling` at rawhide. Every branch builds on Fedora's own Silverblue.
Pushes and the nightly build exactly what ships -- x86 and the variants
on 44 and 45, arm and fp5 on 45; 44, the previous stable, keeps
building under its own tag while Fedora supports it -- while rawhide
legs are opt-in (a ci label or a dispatch): they exist to find out what
breaks on the next GNOME before it ships, when someone asks.

Pull requests build nothing by default: CI legs are opted in per PR with
labels following the grammar

```
ci[-variant][-arm][-rawhide][-installer|-disk]
```

pick a platform (`ci`, `ci-dx`, `ci-surface`, `ci-arm`, `ci-fp5` -- the
phone is arm by nature), pick a branch (stable by default -- 45 on both
architectures -- or the `-rawhide` form), and optionally ask for the leg's
install medium (`-installer` for a live ISO, `-disk` for the phone's
flashable image). Everything but dx has an install medium: the
developer layer is something you rebase to from a running bluespin, not
something anyone installs onto bare metal. Every flag implies exactly the legs it needs --
`ci-fp5-rawhide-disk` alone builds the rawhide arm bluespin, the rawhide
phone on top of it, and the flashable artifact. Attaching a label starts
the widened run immediately. The full table lives in
[build.yml](.github/workflows/build.yml)'s header.

To build a leg by hand, dispatch
[`Build`](.github/workflows/build.yml) with the branches and the
platforms you want -- `dx` alone rebuilds just the developer layer
against the already-published bluespin image it layers on:

```bash
gh workflow run Build -f fedora_branches='["45"]' -f platforms=dx
```

Dispatch `Build`, not `Build OCI` directly: signing, scanning and the
rest fire on `Build`'s completion and read the plan it publishes, so a
leg built any other way would publish unsigned.

## What the images carry

- **Full multimedia** from RPMFusion: real `ffmpeg` and `fdk-aac`, VA-API
  hardware decode, HEIC, and aptX for Bluetooth audio. The repos ship
  installed but disabled — enabled only for the build's own transactions.
- **A curated GNOME desktop**: fonts, keybindings, app-grid folders, Ptyxis
  defaults and a per-platform extension set. Every choice against Fedora's
  and Bluefin's defaults is recorded in
  [docs/desktop-defaults.md](docs/desktop-defaults.md).
- **Flatpaks in two tiers**: one preinstalled system set, opt-in per-user
  catalogs for the rest (see below).
- **`ujust`** with a vendored, curated recipe library at
  `/usr/share/bluespin/just` (from
  [ublue-os/packages](https://github.com/ublue-os/packages), Apache-2.0) —
  only recipes that actually work on these images.
- **Updates via [uupd](https://github.com/ublue-os/uupd)** — system image,
  flatpaks in both scopes, distrobox. GNOME Software is removed rather than
  left racing it; `ujust toggle-updates` turns the timer on and off.
- **Shell and login**: the [starship](https://starship.rs/) prompt for bash
  (checksum-pinned upstream binary), and a small motd — banner plus one tip
  in the first shell of a session, kernel/uptime/disk on every SSH login;
  `ujust toggle-user-motd` hides it.
- **Tailscale**, with `tailscaled` enabled but idle until `tailscale up`;
  `ujust tailscale-operator` lets your user drive it without sudo.
- **Memory headroom**: a swap file with zswap in front of it, created on
  first boot on SSD/NVMe btrfs installs; zram everywhere else (half of RAM
  above 16 GB, capped at 16 GB, zstd), never both, switchable with
  `ujust setup-swapfile` / `ujust remove-swapfile`; and on dx a memory box
  around VS Code so a runaway indexer or agent session is killed inside it
  rather than freezing the desktop. The incident, the numbers, and what Fedora, Bluefin
  and Bazzite do instead are in
  [docs/memory-pressure.md](docs/memory-pressure.md).
- **A signed `v4l2loopback`** virtual camera on every platform and branch,
  built from the vendored submodule in a throwaway Containerfile stage.
- **Containerized CLIs** as shell functions over digest-pinned images,
  pulled only on first use and always yielding to a real binary on `PATH`
  ([97-bluespin-container-clis.sh](files/etc/profile.d/97-bluespin-container-clis.sh)):
  `oras` on every edition, since install media is published as OCI
  artifacts and Fedora packages no oras, plus the developer set
  (`kubectl`, `helm`, `k9s`, `flux`, `argocd`, `grype`, `syft`).

## The server image

`bluespin-server` shares no layers with the desktop images: it builds on
`quay.io/fedora/fedora-bootc` (`FEDORA_<BRANCH>_SERVER_BASE_IMAGE` in
[bluespin.env](bluespin.env)), and only on 45 and rawhide. The CI label is
`ci-server`.

- **Packages:** Samba, Dovecot, NUT, restic, cifs-utils, msmtp and s-nail for
  alert mail, mdadm and smartmontools, firewalld, zram, and Cockpit with its
  Podman, storage, network, SELinux and ostree pages.
- **Enabled in the image:** Cockpit (port 9090) and firewalld. The base
  already enables `bootc-fetch-apply-updates.timer`; a host sets its update
  window with a drop-in. Everything else (smb, dovecot, nut, smartd,
  mdmonitor, backups) is the host's to enable, from its own `/etc`.
- **SSH:** keys only. Password and keyboard-interactive logins are off, and
  root may log in by key only.
- **`/var`:** the image ships it empty. The state directories the packages
  need are created at boot from a generated tmpfiles.d file.
- **`/usr/local`:** a link to `/var/usrlocal`, as on Silverblue and Fedora
  CoreOS, so a host can keep its own scripts there. fedora-bootc ships it as
  read-only image content.
- **Group memberships:** a package that adds its user to one of the base's
  system groups (NUT to `dialout` and `tty`) gets that membership as a
  systemd userdb drop-in in `/usr/lib/userdb`. `systemd-sysusers` can't add
  it to `/usr/lib/group`, where those groups live.

Install it with `bootc install to-disk` or `to-filesystem`, or switch an
existing bootc system with `bootc switch ghcr.io/lorbuschris/bluespin-server:45`.

## Secure Boot

Two things in these images are signed with bluespin's own MOK key, and one
enrolment covers both:

- **`v4l2loopback`** (the virtual camera OBS and friends use), on every
  platform and branch. It is built from
  [upstream's sources](https://github.com/v4l2loopback/v4l2loopback) —
  vendored as a submodule — against the exact kernel each image ships, and
  signed in the Containerfile's `kernel-builder` stage; the private key is
  only ever mounted into that throwaway stage, never one that ships.
- **The `bluespin-surface` kernel**, whose `vmlinuz` is re-signed after
  coming from our own
  [`@mobility/surface`](https://copr.fedorainfracloud.org/coprs/g/mobility/surface/)
  COPR (COPR can only sign with Red Hat's test keys, which shim rejects).

Enroll the certificate once:

```bash
ujust enroll-secureboot-key   # wraps: sudo mokutil --import /usr/lib/pki/bluespin-secureboot.der
```

mokutil asks for a one-time password; at the next boot, the MOK manager
appears — choose "Enroll MOK" and enter it.

Without enrolling, `bluespin` and `bluespin-dx` still boot normally — their
kernels carry Fedora's own signature, which shim already trusts — and only
the virtual camera stays unavailable. `bluespin-surface` needs the enrolment
to boot with Secure Boot on at all, since its kernel is ours.

Images built without the signing key (a fork's pull request, a local
`just build` without `SECUREBOOT_KEY_FILE`) ship the module unsigned and the
surface kernel with its COPR test-key signature; both say so in the build
log, and both work with Secure Boot disabled.

## Installing

Install media live on [GitHub releases](https://github.com/LorbusChris/bluespin/releases):
publishing a release builds the live installer ISOs (bluespin on x86
and aarch64, and bluespin-surface) and the Fairphone 5 flashable disk
image, and attaches them there. The daily builds publish only the OCI
images below -- existing installs update from those; nobody reinstalls
to update.

### Cutting a release

Releases are cut per channel with the
[`Release`](.github/workflows/release.yml) workflow: dispatch it from
the Actions tab, pick `latest`, `next` or `rolling`, done. It cuts a
**draft** release tagged `<branch>.<date>.<serial>` (`45.20260825.1`),
builds the channel's entire media set onto it, and publishes only when
every media job is green -- nothing is visible before that, and a
failed run leaves only an invisible draft (which holds no tag): re-run
the failed jobs (uploads overwrite) and publication follows, or delete
the draft and dispatch anew.

What publishing means is the channel's grade: `latest` becomes a full
release and claims the *latest* mark; `next` publishes as a **(beta)**
pre-release and `rolling` as an **(alpha)** pre-release -- those two
stay pre-releases forever, that is their grade, not a pending
promotion.

Which media a release gets is the registry's call: one bluespin ISO
per architecture the branch index serves (x86 and arm for 45; 44 has no
arm image), dx and surface ISOs where their tags exist, and the
FP5 disk image only on the branch `bluespin-fp5` publishes. A
`rolling` release works the moment on-demand builds have published
rawhide's images, and fails visibly before.

The same flow works by hand, because the media build *after* the
release event fires: publish as a **pre-release** first and promote
once the assets have landed -- promotion fires no `published` event,
so nothing rebuilds:

```bash
gh release create 45.20261116.1 --prerelease --generate-notes --title "bluespin 45.20261116.1"
# wait for the "Build Installer" and "Build Disk"
# runs to attach their assets; re-run a failed leg (re-runs overwrite
# their assets), then:
gh release edit 45.20261116.1 --prerelease=false --latest
```

Promote (and mark `--latest`) only the stable branch's releases; a
next or rolling release keeps its pre-release flag.

## Switching to bluespin

From an existing bootc/atomic Fedora system:

```bash
sudo bootc switch ghcr.io/lorbuschris/bluespin:latest
```

Images are signed with [cosign](https://github.com/sigstore/cosign); the public
key is [`cosign.pub`](cosign.pub). The image ships a
`/etc/containers/policy.json` that requires a valid signature for anything
from `ghcr.io/lorbuschris` and leaves every other source exactly as
permissive as it was. Its default is `reject` rather than
`insecureAcceptAnything` for a specific reason: ostree refuses a signed
pull outright when the default is permissive, reading the default and
nothing else, so a scoped rule alone would leave `bootc switch
--enforce-container-sigpolicy` and `rpm-ostree rebase
ostree-image-signed:` failing with *"specifies a default of
`insecureAcceptAnything`; refusing usage"*. To rebase onto the verified
transport:

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/lorbuschris/bluespin-dx:latest
# or: sudo rpm-ostree rebase ostree-image-signed:docker://ghcr.io/lorbuschris/bluespin-dx:latest
```

To verify manually:

```bash
cosign verify --key cosign.pub ghcr.io/lorbuschris/bluespin:latest
```

Every floating bluespin tag -- the branches `44` and `45`, the
channels `latest`/`next`/`rolling` (stable, branched, rawhide), their
dated aliases, and `rawhide` once an on-demand build has published it
-- serves a manifest index, multi-arch (x86_64 + aarch64) on 45, arm's
stable branch. The per-arch images and the index
over them are each cosign-signed -- verification holds whether a client
resolves the index or an instance -- and `bootc switch` on an aarch64
UEFI machine simply gets the arm image.

Every published digest additionally carries a **keyless** signature bound
to the OIDC identity of the workflow that actually signs -- that is
[sign.yml](.github/workflows/sign.yml), the dedicated signing workflow
(GitHub mints the token for the workflow file running the job; digests
published before the pipeline split carry earlier identities such as
`build-image.yml`). On-device verification keeps enforcing the key; the
keyless signature exists so a later switch is a policy change rather than
a re-signing campaign. To verify it:

```bash
cosign verify \
  --certificate-identity-regexp 'https://github.com/LorbusChris/bluespin/\.github/workflows/sign\.yml@.*' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/lorbuschris/bluespin:latest
```

## Flatpak curation

Flatpaks come in two tiers. The system set — one
[desktop.preinstall](files/usr/share/flatpak/preinstall.d/desktop.preinstall)
for every platform — ships as [flatpak preinstall](https://docs.flatpak.org/en/latest/flatpak-command-reference.html#flatpak-preinstall)
entries, the same mechanism current Bluefin uses. Everything else is an
opt-in per-user catalog under
[files/usr/share/bluespin/flatpaks/](files/usr/share/bluespin/flatpaks/):
`extra` (general desktop: GNOME Circle and community apps) and `dx`
(developer GUIs), installed with `ujust install-flatpaks <set>` and removed
with `ujust remove-flatpaks <set>` — per-user on purpose, so opting in
needs no root and never touches the OS-level set.

Deliberately excluded from Bluefin's sets:

- `org.mozilla.firefox` — Firefox is installed as an RPM instead
- `org.gnome.clocks` — Clocks is installed as an RPM instead, as a flatpak
  cannot wake up the device for an alarm

Mission Center (`io.missioncenter.MissionCenter`) is the system monitor, as
on Bluefin; the `gnome-system-monitor` RPM is removed. The `nethogs` RPM is
installed for Mission Center's per-app network usage. It has to run without
root, which takes file capabilities on the binary, so `/usr/bin/nethogs` is
made executable by `wheel` only — its members already hold root through
sudo, whereas world-executable capabilities would hand every local account
packet capture and unrestricted file reads. See the note in
[build.sh](build_files/build.sh).

Note that removing a preinstall entry uninstalls the app from users'
systems; apps installed before the preinstall migration (or by the user) are
never removed automatically. The `Validate Flatpaks` workflow checks every
entry — preinstalls and catalogs — against Flathub on PRs, and fails on
end-of-life or renamed apps.

## GNOME Shell extensions

Every extension we enable comes from a source we control, installed the same
way on every branch. The ones Fedora does not package — or packages behind
the shell we ship — are pinned by repository and exact commit in
[extensions.sh](build_files/extensions.sh) and fetched at build time as
forge tarballs — no git in the build and no submodules to keep in step.
Renovate follows each pin's branch (most are our forks, patched on their
default branch for the GNOME we ship) and also watches each fork's
*upstream*, so a PR appears both when a fork moves and when upstream lands
support for the next GNOME — the moment a fork can be rebased or retired:

| Extension | Source | Upstream | Why vendored |
| --- | --- | --- | --- |
| AppIndicator | [ubuntu/gnome-shell-extension-appindicator](https://github.com/ubuntu/gnome-shell-extension-appindicator) | *is* upstream | upstream, pinned by us |
| Bazaar Companion | [LorbusChris/bazaar-companion](https://github.com/LorbusChris/bazaar-companion) | [bazaar-org/bazaar-companion](https://github.com/bazaar-org/bazaar-companion) | not packaged by Fedora |
| Caffeine | [LorbusChris/gnome-shell-extension-caffeine](https://github.com/LorbusChris/gnome-shell-extension-caffeine) | [eonpatapon/gnome-shell-extension-caffeine](https://github.com/eonpatapon/gnome-shell-extension-caffeine) | fork declaring the current shell |
| Gradia Capture | [LorbusChris/gradia-capture](https://github.com/LorbusChris/gradia-capture) | [AlexanderVanhee/gradia-capture](https://github.com/AlexanderVanhee/gradia-capture) | not packaged by Fedora |
| Search Light | [LorbusChris/search-light](https://github.com/LorbusChris/search-light) | [icedman/search-light](https://github.com/icedman/search-light) | fork declaring the current shell |
| Weather or Not | [gitlab.gnome.org/lorbus](https://gitlab.gnome.org/lorbus/gnome-shell-extension-weather-or-not) | [somepaulo/weather-or-not](https://gitlab.gnome.org/somepaulo/weather-or-not) | dropped from Fedora after F43 |
| Mosaic WM | [CleoMenezesJr/MosaicWM](https://github.com/CleoMenezesJr/MosaicWM), pinned twice (`main` for GNOME 50, `gnome-51` for 51) | *is* upstream | not packaged anywhere |
| System Monitor | [gitlab.gnome.org/lorbus](https://gitlab.gnome.org/lorbus/gnome-shell-extensions) | [GNOME/gnome-shell-extensions](https://gitlab.gnome.org/GNOME/gnome-shell-extensions) | Fedora's build only opens GNOME System Monitor; the fork prefers Mission Center and adds CPU, GPU and disk temperature readouts |

Network Displays comes as an RPM from our own
[lorbus/network-displays](https://copr.fedorainfracloud.org/coprs/lorbus/network-displays/)
COPR (upstream:
[GNOME/gnome-network-displays](https://gitlab.gnome.org/GNOME/gnome-network-displays)),
and Screen Rotate is Fedora's `gnome-shell-extension-screen-autorotate`
(upstream:
[shyzus/gnome-shell-extension-screen-autorotate](https://github.com/shyzus/gnome-shell-extension-screen-autorotate)).

What is enabled by default is one table, `enabled_extensions_for_platform`
in [extensions.sh](build_files/extensions.sh), rendered into
`zz2-bluespin-extensions.gschema.override` at build time:

| Enabled on | Extensions |
| --- | --- |
| every platform | AppIndicator, Bazaar Companion, Caffeine, Gradia Capture, Network Displays |
| `bluespin`, `bluespin-dx`, `bluespin-surface` | Search Light, Weather or Not (both need a keyboard or a landscape bar the phone lacks) |
| `bluespin-dx` | System Monitor, Mosaic WM |

Screen Rotate ships installed on every platform but is enabled nowhere for
now: Fedora's RPM does not yet declare GNOME 51, and an enabled extension
that cannot load is a warning on every 51 leg.

Enabled means successfully enabled: the build fails if an extension of ours
that a platform enables does not declare the shell the image ships (an
extension that does not is silently left off at login); for Fedora's it
warns. Everything vendored is installed on every platform regardless, so an
extension a platform does not enable is one toggle away. Bluefin's
`blur-my-shell`, `dash-to-dock`, `gsconnect` and `logomenu` are deliberately
left off, as are `just-perfection` and the Fedora default (GNOME Classic)
set. GSettings overrides replace the key rather than merging, so this table
is the complete enabled set.

System Monitor is GNOME's own top-bar indicator from `gnome-shell-extensions`,
replacing Fedora's `gnome-shell-extension-system-monitor` RPM. The stock
extension hides itself when `org.gnome.SystemMonitor.desktop` is not found —
and that RPM is removed here — so it would never show; the fork looks for
Mission Center first. Upstream renders its `metadata.json` with meson, so
the build does the equivalent substitution itself, declaring the shell the
image ships — the extension's code is identical between upstream's
`gnome-50` branch and `main`, so one pin serves both the 44 and the rawhide
legs.

Mosaic WM is the tiling extension, replacing Tiling Shell. It is plain
JavaScript, so it needs no build step. Upstream develops each shell on its
own branch — `main` declares `["50"]`, `gnome-51` declares `["51"]` — and
the two have diverged too far for one pin, so both branches are pinned and
the build fetches the one for the shell the image ships. A shell with no
pin fails the build.

The one submodule left in this repo is the v4l2loopback kernel module under
[kmods/](kmods/) — clone with `--recurse-submodules` to build locally.
Extension pins bump via Renovate, or by editing the commit in
[extensions.sh](build_files/extensions.sh).

## Trash launcher

[trash.desktop](files/usr/share/applications/trash.desktop) adds a "Trash"
entry to the app grid that opens `trash:///` in Files. Its name and comment
are the strings of GTK's own sidebar Trash entry, so the build localises it
from the image's `gtk40` catalogs with
[desktop-translations.py](build_files/desktop-translations.py) rather than
keeping a copy of the translations here.

## The developer layer

The two non-dx images carry no developer tooling — that alone is roughly
half the uncompressed size of a dx image. [dx.sh](build_files/dx.sh) builds
the developer layer for `bluespin-dx` only: virtualisation
(libvirt/qemu/virt-manager), incus/LXC, Cockpit, podman extras, tracing and
perf tools, ROCm, the C toolchain, Fedora packaging tools, VS Code from
Microsoft's repo (shipped disabled, like every external repo here), and the
Kubernetes CLIs — kubectl, helm, k9s, flux, argocd, grype, syft — as
digest-pinned podman functions
([97-bluespin-container-clis.sh](files/etc/profile.d/97-bluespin-container-clis.sh))
rather than installed binaries: nothing on the host, every tool pinned like
the rest of this repo, and a real binary of the same name always wins.

**Docker is deliberately omitted** — no `docker-ce`, no `docker.socket`, and
none of its docker-in-docker plumbing. Podman is in the base and
`podman.socket` is enabled.

Two units come with it, since neither exists on the non-dx base:
`libvirt-workaround.service` relabels libvirt's `/var` directories at boot
(a bootc image has no `/var`, so they come up without the SELinux contexts
the RPM would have applied), and `bluespin-dx-groups.service` adds wheel
members to `libvirt` and `incus-admin`.

VS Code also comes boxed: two user-manager drop-ins cap the cgroups it runs
in at 75% and 25% of RAM, with `OOMPolicy=continue` so that a kill inside
the box takes one process rather than the editor. Why, and what the numbers
were, is in [docs/memory-pressure.md](docs/memory-pressure.md).

## Building locally

Requires `just` and `podman`.

```bash
just build bluespin              # the default branch; or bluespin-dx / bluespin-surface
just build bluespin-dx rawhide   # any platform on any branch in bluespin.env
just build bluespin-fp5 45 arm64 # the phone; cross-builds via qemu-user-static
NO_CACHE=1 just build bluespin   # force a full rebuild (see the caveat below)
just rechunk bluespin 44         # optional: split into update-friendly layers
```

Every image comes from the one [Containerfile](Containerfile), as a
layered family selected by `--target`:

```
base (Silverblue) → bluespin → dx
                             → surface
                             → fp5 (aarch64)
```

[build.sh](build_files/build.sh) builds the **bluespin** layer — everything
the platforms share, with
[silverblue_base.sh](build_files/silverblue_base.sh) supplying what a plain
Silverblue base lacks (the updater, ujust, Flathub and the preinstall
service, the multimedia stack). The variants are thin deltas on top:
[dx.sh](build_files/dx.sh), [surface.sh](build_files/surface.sh) or
[fp5.sh](build_files/fp5.sh), then a
shared [variant-finish.sh](build_files/variant-finish.sh) that stamps the
variant's identity and per-platform desktop/extension set. The fp5 layer
works because the `bluespin.env` base pins are multi-arch OCI indexes: the
same pinned digest resolves to aarch64, so the phone builds the very same
bluespin stage on its architecture. Two throwaway
**kernel-builder** flavors (stock and surface) do everything that must
install tooling in order to build something — gcc and kernel-devel for the
v4l2loopback module, sbsigntools for the surface vmlinuz — and are the only
stages the Secure Boot key is ever mounted into. The branch's base comes in
as `BASE_IMAGE` from [bluespin.env](bluespin.env), where the digests are
pinned and Renovate tracks them.

Locally and on pull requests a variant build chains from the bluespin stage
inside the Containerfile (self-contained). On pushes to `main`, CI builds
and publishes the bluespin image first and the variant jobs then build
`FROM` that published digest (`BLUESPIN_IMAGE`), so dx and surface never
rebuild the bluespin content
(see [`build.yml`](.github/workflows/build.yml) calling
[`build-oci.yml`](.github/workflows/build-oci.yml)). Every published
image is then rechunked with [chunkah](https://github.com/coreos/chunkah),
so a client update downloads only the chunks whose packages changed. CI
builds the matrix daily and on every push to `main`.

One local-only caveat: podman keys the build cache on the base image and the
`RUN` command, but **not** on the contents of the `ctx` stage the build
scripts are bind-mounted from, nor on build secrets. A local rebuild can
silently reuse a layer built from older scripts — `NO_CACHE=1` exists for
exactly that. CI runners start cold, so they are unaffected.

## Provenance

Everything in a shipped image that is not from Fedora's own repos:

| Source | What |
| --- | --- |
| RPMFusion (repos shipped disabled) | `ffmpeg`, `fdk-aac`, `libheif-freeworld`, `mesa-va-drivers-freeworld`, `intel-media-driver`, `pipewire-codec-aptx` |
| [ublue-os/packages](https://copr.fedorainfracloud.org/coprs/ublue-os/packages/) COPR | `uupd`, `ublue-os-udev-rules`, `oversteer-udev` |
| [lorbus/network-displays](https://copr.fedorainfracloud.org/coprs/lorbus/network-displays/) COPR | `gnome-network-displays` + extension |
| [lorbus/gnome-clocks](https://copr.fedorainfracloud.org/coprs/lorbus/gnome-clocks/) COPR | `gnome-clocks` with alarms that wake up the device, replacing the flatpak |
| [lorbus/calls](https://copr.fedorainfracloud.org/coprs/lorbus/calls/) COPR (dx, fp5) | `calls` |
| [lorbus/NetworkManager](https://copr.fedorainfracloud.org/coprs/lorbus/NetworkManager/) COPR (dx, fp5) | `NetworkManager`, replacing Fedora's |
| [lorbus/libcamera](https://copr.fedorainfracloud.org/coprs/lorbus/libcamera/) COPR (fp5) | `libcamera` with software ISP autofocus, `pipewire` rebuilt against it |
| [lorbus/modemmanager](https://copr.fedorainfracloud.org/coprs/lorbus/modemmanager/) COPR (fp5) | `ModemManager`, replacing Fedora's |
| [@mobility/surface](https://copr.fedorainfracloud.org/coprs/g/mobility/surface/) COPR (surface) | the surface `kernel`, `iptsd` |
| [@mobility/sc7280](https://copr.fedorainfracloud.org/coprs/g/mobility/sc7280/) COPR (fp5) | the sc7280 `kernel` |
| [@mobility/gnome-mobile](https://copr.fedorainfracloud.org/coprs/g/mobility/gnome-mobile/) COPR (fp5) | the mobile `gnome-shell`, `mutter`, `gnome-settings-daemon` and `gnome-initial-setup`, replacing Fedora's |
| [@mobility/common](https://copr.fedorainfracloud.org/coprs/g/mobility/common/) COPR (fp5) | `hexagonrpc`, `libssc`, `blob-wrangler`, `dummystreamhack`, `iio-sensor-proxy` replacing Fedora's |
| [pocketblue/sc7280](https://copr.fedorainfracloud.org/coprs/pocketblue/sc7280/) COPR (fp5) | `alsa-ucm-conf-qcom-sc7280` |
| [pocketblue/common](https://copr.fedorainfracloud.org/coprs/pocketblue/common/) COPR (fp5) | `usb-network`, `make-dynpart-mappings` |
| packages.microsoft.com (dx, repo shipped disabled) | `code` |
| pkgs.tailscale.com (repo shipped disabled) | `tailscale` |
| Upstream GitHub release, sha256-pinned | `starship` |
| Vendored in this repo | `v4l2loopback` (submodule, built + signed in the kernel-builder stage), the ujust library and recipes, the FP5 device layer from pocketblue ([devices/](devices/)) |
| Pinned repo + commit, fetched at build | the GNOME Shell extensions ([extensions.sh](build_files/extensions.sh)) |

No third-party repo or COPR is left enabled in a shipped image: each ships
disabled and is enabled only for its own transaction, so nothing on the
running system resolves against them unless the user turns one on. Their
repo files live in `/usr/share/dnf5/repos.d`, as Fedora's own do, so every
image update keeps them current ([repos.sh](build_files/repos.sh));
`dnf config-manager setopt <id>.enabled=1` turns one on with an override in
`/etc`. RPMFusion's stay where its release packages put them. Flatpaks all
come from Flathub, validated in CI.

## ISOs

Live installer ISOs are built with
[Titanoboa](https://github.com/ublue-os/titanoboa) — the same mechanism
Bluefin and Bazzite use. Publishing a release builds them onto that
release (see [Cutting a release](#cutting-a-release)); a hand-dispatch
of the [`Build Installer`](.github/workflows/build-installer.yml)
workflow names any image tag and produces the same ISOs (with
checksums) as workflow artifacts only.

Titanoboa builds an ISO out of a container image that satisfies the
[container-native ISO contract](https://github.com/ondrejbudai/bootc-isos):
an installer, the livesys session, an initramfs that can boot a
squashfs, and `/usr/lib/bootc-image-builder/iso.yaml` describing the
ISO. Bluefin bakes all of that into the images it publishes; bluespin
does not, because an installer has no business on a machine that only
ever updates — least of all on a phone. Instead the
[`live`](Containerfile) stage layers it onto the image the medium
installs (`just live-image`, [live.sh](build_files/live.sh)), and that
layer is itself published and signed as
`ghcr.io/lorbuschris/<platform>-live:<branch>-<arch>`: install media in
container form, with the same provenance chain as everything else here,
verified before it becomes an ISO. Nothing updates from a `-live` tag —
`bootc switch` targets stay the images in the table above.

The ISO is published to the registry rather than attached to the
release: a release asset must be under 2 GiB and these are 3-5, and
compressing them buys 0.6% (the payload is an already-zstd-19
squashfs). It is an OCI artifact like everything else here, signed with
the same key, and the release carries its checksum and this:

The images ship `oras` for exactly this (see above), so on bluespin it is
just:

```bash
oras pull ghcr.io/lorbuschris/bluespin-iso:45-amd64
sha256sum -c bluespin-45-live-amd64.iso-CHECKSUM
cosign verify --key cosign.pub ghcr.io/lorbuschris/bluespin-iso:45-amd64
```

Installing from that ISO runs Anaconda, which pulls the **channel
alias** for the branch it was cut from — so a machine installed from
stable's media follows `latest` across the next Fedora branch on its
own, without a rebase. The first thing the installed system does is
switch to enforcing the signature policy, and it offers the bluespin
MOK certificate for enrolment on the way out. The installer asks for no
account: GNOME Initial Setup creates it on first boot.
