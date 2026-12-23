#!/bin/bash
# What build.sh supplies on a plain Fedora Silverblue base that a Universal
# Blue base would have shipped already (the 45 and rawhide legs). build.sh
# detects the base and calls these; nothing here is platform-specific.
set -xeuo pipefail

# uupd, the update daemon this image uses instead of rpm-ostreed-automatic
# (and instead of GNOME Software, which build.sh removes). From ublue's COPR:
# Universal Blue's images stop at Fedora 44 but their packages build for every
# release. Enable/install/disable so no COPR is left active in the shipped
# image: a live COPR lets a later `rpm-ostree install` resolve against it.
# The timer must be enabled by hand -- the RPM ships no preset, and an image
# whose one updater never runs would never update.
install_uupd() {
    dnf -y copr enable ublue-os/packages
    dnf -y install uupd
    dnf -y copr disable ublue-os/packages
    systemctl enable uupd.timer
}

# ujust: the `ujust` command, its helper libraries and the recipe library.
# This used to be ublue's ublue-os-just RPM plus build-time surgery -- stubs
# and awk strips for the recipes written for machinery this image does not
# have (their akmods signing key, kmod-wl builds, NVIDIA variant rebases, a
# zenity-dependent DaVinci installer, an apps.ini of NVIDIA containers). The
# pieces bluespin keeps are vendored under files/ instead, taken from
# ublue-os/packages (Apache-2.0): what ships is exactly what is in the tree,
# curation rather than subtraction, and upstream additions arrive by choice.
# The `just` binary itself is Fedora's, installed in build.sh; recipes that
# prompt do so through ugum, which prefers gum (also installed there).
install_ujust() {
    install -Dm0755 -t /usr/bin \
        /ctx/files/usr/bin/ujust /ctx/files/usr/bin/ugum
    install -Dm0644 -t /usr/lib/ujust /ctx/files/usr/lib/ujust/*.sh
    install -Dm0644 -t /usr/share/bluespin/just \
        /ctx/files/usr/share/bluespin/just/justfile \
        /ctx/files/usr/share/bluespin/just/*.just
    install -Dm0644 /ctx/files/usr/share/bash-completion/completions/ujust \
        /usr/share/bash-completion/completions/ujust
    install -Dm0644 -t /etc/distrobox /ctx/files/etc/distrobox/distrobox.ini
    # The motd travels with ujust: its toggle recipe, the profile.d hook that
    # runs it, the renderer and the tips it draws from
    install -Dm0644 /ctx/files/etc/profile.d/96-bluespin-motd.sh \
        /etc/profile.d/96-bluespin-motd.sh
    install -Dm0755 /ctx/files/usr/libexec/bluespin-motd \
        /usr/libexec/bluespin-motd
    install -Dm0644 /ctx/files/usr/share/bluespin/motd/tips.txt \
        /usr/share/bluespin/motd/tips.txt
}

# Flatpaks. Bluefin gets these via common's flatpak-preinstall.service; on a
# plain base neither the remote nor the unit exists, so supply both.
#
# The remote is declared in /etc rather than with `flatpak remote-add`, whose
# state lands in /var/lib/flatpak and is wiped by the /var cleanup at the end of
# every build script.
#
# Takes the .preinstall files to ship as arguments.
install_flathub_and_preinstall() {
    install -d /etc/flatpak/remotes.d
    curl -fsSL --retry 3 -o /etc/flatpak/remotes.d/flathub.flatpakrepo \
        https://flathub.org/repo/flathub.flatpakrepo
    # FlatPark and hyprlab's Hylki and Mote repos, vendored with their keys;
    # each points at a filter: the vendor repos expose only their stable app,
    # and FlatPark does not offer hyprlab's (docs/desktop-defaults.md, G).
    install -Dm0644 -t /etc/flatpak/remotes.d/ \
        /ctx/files/etc/flatpak/remotes.d/{flatpark,hylki,mote}.flatpakrepo
    install -Dm0644 -t /usr/share/bluespin/flatpak/ \
        /ctx/files/usr/share/bluespin/flatpak/{flatpark,hylki,mote}.filter
    install -Dm0644 -t /usr/share/flatpak/preinstall.d/ "$@"
    install -Dm0644 /ctx/files/usr/lib/systemd/system/bluespin-flatpak-preinstall.service \
        /usr/lib/systemd/system/bluespin-flatpak-preinstall.service
    install -Dm0755 /ctx/files/usr/libexec/bluespin-flatpak-preinstall-ready \
        /usr/libexec/bluespin-flatpak-preinstall-ready
    install -Dm0755 /ctx/files/usr/lib/NetworkManager/dispatcher.d/90-bluespin-flatpak-preinstall \
        /usr/lib/NetworkManager/dispatcher.d/90-bluespin-flatpak-preinstall
    install -Dm0644 /ctx/files/usr/lib/tmpfiles.d/bluespin-flatpak.conf \
        /usr/lib/tmpfiles.d/bluespin-flatpak.conf
    systemctl enable bluespin-flatpak-preinstall.service
    # Fedora's OCI remote is not one of ours: preinstall would take apps from
    # it over Flathub, and pulling from an OCI registry needs a session bus the
    # system service does not have. Masked, as first-boot presets re-enable a
    # merely disabled unit.
    systemctl mask flatpak-add-fedora-repos.service
}

# The multimedia stack Fedora cannot ship: full ffmpeg (H.264/H.265/AAC and
# friends), the freeworld VA-API/VDPAU mesa drivers -- Silverblue ships NO
# VA-API driver at all -- and the HEVC plugin for libheif. From RPMFusion,
# which unlike negativo17 (what the Bluefin base uses) publishes for every
# branch including rawhide, so the same function serves the whole matrix.
# Same enable/install/disable hygiene as the COPRs: the repos ship installed
# but disabled, one `dnf config-manager setopt` away for anyone layering.
install_multimedia_stack() {
    local relver
    relver="$(dnf --dump-variables 2>/dev/null | sed -n 's/^releasever = //p')"
    [[ -n "${relver}" ]]

    # A branched release's release rpms sit at a stable URL. Rawhide's no
    # longer do: the -rawhide.noarch.rpm links answer 403 (seen 2026-11-16),
    # and the packages live only in RPMFusion's rawhide tree, under a name
    # that changes with every bump (rpmfusion-free-release-46-0.4) -- so
    # look the current one up there. Either way the rpm is fetched over
    # https and installed from its URL, as before.
    local release_rpms=() part url
    for part in free nonfree; do
        if [[ "${relver}" == "rawhide" ]]; then
            url="$(dnf -q repoquery --latest-limit=1 --location \
                --repofrompath="rpmfusion-${part}-rawhide-tree,https://download1.rpmfusion.org/${part}/fedora/development/rawhide/Everything/$(uname -m)/os/" \
                --repo="rpmfusion-${part}-rawhide-tree" \
                "rpmfusion-${part}-release")"
            [[ "${url}" == https://*.rpm ]]
        else
            url="https://mirrors.rpmfusion.org/${part}/fedora/rpmfusion-${part}-release-${relver}.noarch.rpm"
        fi
        release_rpms+=("${url}")
    done
    dnf -y install "${release_rpms[@]}"

    # The repo files, wherever the release rpms put them: /etc/yum.repos.d
    # up to 44, dnf5's vendor directory /usr/share/dnf5/repos.d from 45 on
    # (RPMFusion's 45-2). Asked of rpm, so the next move cannot turn the
    # rawhide check below quietly false or the disable at the end into a
    # glob that matches nothing.
    local rpmfusion_repos
    mapfile -t rpmfusion_repos < <(rpm -ql rpmfusion-free-release rpmfusion-nonfree-release | grep '\.repo$')
    [[ ${#rpmfusion_repos[@]} -gt 0 ]]

    # One transaction each: swap cannot take unrelated packages, so the
    # full-ffmpeg swap (which drags the whole libav*-free set with
    # --allowerasing) runs first, the additions after.
    dnf -y swap --allowerasing ffmpeg-free ffmpeg
    dnf -y swap --allowerasing fdk-aac-free fdk-aac

    # No mesa-vdpau-drivers-freeworld: VDPAU is dead upstream and RPMFusion
    # stopped building it above F45. VA-API is the API that matters. No
    # ffmpegthumbnailer either: gst-thumbnailers is the one thumbnailer
    # (see the removals in build.sh).
    #
    # pipewire-codec-aptx (with libfreeaptx) is the aptX family for Bluetooth
    # headphones -- the one codec gap in the stock PipeWire stack, which
    # already has SBC, AAC (real, after the fdk-aac swap above), LDAC and
    # LC3. It is what negativo17's pipewire-libs-extra provided on the old
    # Bluefin base; RPMFusion packages it as a plugin instead.
    # intel-media-driver is Intel's VA-API driver and exists only for
    # x86_64: the aarch64 image (fp5) has no Intel media block to drive,
    # and RPMFusion builds no such package for it.
    local multimedia_extras=(
        libheif-freeworld
        pipewire-codec-aptx
    )
    if [[ "$(uname -m)" == "x86_64" ]]; then
        multimedia_extras+=(intel-media-driver)
    fi
    dnf -y install "${multimedia_extras[@]}"

    # The freeworld VA driver hard-requires the exact mesa version. On a
    # branched release that is stable, so it must succeed; on rawhide
    # RPMFusion routinely builds against a Koji mesa the compose has not
    # shipped yet, and that skew is neither ours nor actionable -- warn and
    # ship without hardware decode until the compose catches up. "Rawhide"
    # is decided by the repo the release rpms actually configured, not by
    # releasever: a pre-branch "45" base IS rawhide (releasever 46), and
    # only the repo id tells the truth for both.
    if grep -qs '^\[rpmfusion-free-rawhide\]' "${rpmfusion_repos[@]}"; then
        dnf -y install mesa-va-drivers-freeworld || \
            echo "::warning::mesa-va-drivers-freeworld does not resolve against this rawhide compose (RPMFusion built for a newer mesa); no VA-API hardware decode in this build"
    else
        dnf -y install mesa-va-drivers-freeworld
        rpm -q mesa-va-drivers-freeworld >/dev/null
    fi

    # Prove the swap took: a build where dnf quietly kept the -free stack
    # would ship crippled codecs under the same name. (An `!` alone would not
    # trip errexit -- SC2251 -- hence the explicit failure.)
    rpm -q ffmpeg >/dev/null
    if rpm -q ffmpeg-free >/dev/null 2>&1; then
        echo "ffmpeg-free survived the swap to RPMFusion ffmpeg" >&2
        return 1
    fi

    # Disable by file, not by repo id: the ids differ per branch (rpmfusion-free
    # and -free-updates on a branched release, rpmfusion-free-rawhide on
    # rawhide), and a named setopt quietly misses whichever set is absent.
    sed -i 's/^enabled=1/enabled=0/' "${rpmfusion_repos[@]}"
}

# End-of-build cleanup for a plain Silverblue base: /boot must be empty (the
# ostree deployment materialises it) and /var pruned for `bootc container lint`
# to pass, keeping only the caches the Containerfile mounts. find rather than
# globs so dotfiles go too.
cleanup_silverblue_image() {
    dnf clean all
    rm -rf /var/lib/dnf /var/log/dnf5.log
    find /boot -mindepth 1 -maxdepth 1 -exec rm -fr {} +
    find /var/* -maxdepth 0 -type d \! -name cache -exec rm -fr {} \;
    find /var/cache/* -maxdepth 0 -type d \! -name libdnf5 \! -name rpm-ostree -exec rm -fr {} \;
    mkdir -p /var/tmp /var/roothome
    chmod 1777 /var/tmp
}
