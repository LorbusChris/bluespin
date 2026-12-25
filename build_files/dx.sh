#!/bin/bash
# The developer layer for bluespin-dx.
#
# Every platform builds on plain Fedora Silverblue, so nothing carries
# developer tooling by default and the two non-dx images stay small. This is
# the developer layer for the one platform that wants it, adapted from
# Bluefin's build_files/dx/00-dx.sh.
#
# The one deliberate omission is Docker: no docker-ce, docker-ce-cli,
# containerd.io, buildx/compose/model plugins, no docker.socket, no
# iptable_nat module-load or IP-forwarding sysctl for docker-in-docker.
# Podman is already in the base and podman.socket is enabled below.
set -xeuo pipefail

# shellcheck source=build_files/repos.sh
source /ctx/build_files/repos.sh

DX_PACKAGES=(
    # Virtualisation. Deliberately no `qemu` and no `libvirt`: both are
    # metapackages that drag in every architecture's emulator and every
    # hypervisor and storage driver -- Xen, LXC and the gluster/rbd/iscsi
    # cluster backends included, none of which a desktop KVM host runs.
    # What one does run is spelled out instead: the x86 KVM core, the
    # spice/virtio pieces the tools below actually drive, and libvirt's
    # qemu driver with the dir/disk storage backends. The matching
    # --exclude on the install below keeps virt-manager's recommend of
    # the fat metas from undoing this.
    edk2-ovmf
    gtksourceview4 # virt-manager's XML editor (its recommend)
    libvirt-client
    libvirt-daemon
    libvirt-daemon-config-network
    libvirt-daemon-driver-interface
    libvirt-daemon-driver-network
    libvirt-daemon-driver-nodedev
    libvirt-daemon-driver-nwfilter
    libvirt-daemon-driver-qemu
    libvirt-daemon-driver-secret
    libvirt-daemon-driver-storage-core
    libvirt-nss
    qemu-audio-spice
    qemu-char-spice
    qemu-device-display-virtio-gpu
    qemu-device-display-virtio-vga
    qemu-device-usb-redirect
    qemu-img
    qemu-system-x86-core
    qemu-ui-spice-core
    qemu-user-binfmt
    qemu-user-static
    virt-manager
    virt-v2v
    virt-viewer

    # System containers
    incus
    incus-agent
    lxc

    # Cockpit
    cockpit-bridge
    cockpit-machines
    cockpit-networkmanager
    cockpit-ostree
    cockpit-podman
    cockpit-selinux
    cockpit-storaged
    cockpit-system

    # Podman extras
    podman-compose
    podman-machine
    podman-tui

    # Tracing and performance
    bcc
    bpftop
    bpftrace
    iotop
    nicstat
    numactl
    sysprof
    tiptop
    trace-cmd

    # Command line. Most of this is the set Bluefin's bluefin-cli recipe
    # fetches from Homebrew, as Fedora packages instead; starship is
    # installed separately for every platform (build_files/starship.sh).
    bat
    chezmoi
    direnv
    fd-find
    gh
    git
    git-credential-libsecret
    git-subtree
    git-svn
    glab
    ripgrep
    # tldr rather than tealdeer, Bluefin's pick: rust-tealdeer was retired
    # from Fedora before 45 branched, and tldr is the same command from the
    # Python client, on every branch.
    tldr
    trash-cli
    uutils-coreutils
    vim-enhanced
    yq
    zoxide

    # The C toolchain, as product. (The v4l2loopback build needs one too, but
    # that happens in the Containerfile's kernel-builder stage and never
    # touches this image -- see build_files/kernel-builder.sh.)
    binutils
    gcc
    gcc-c++
    gdb
    glibc-devel
    kernel-headers
    libstdc++-devel
    libxcrypt-devel
    make
    setools-console

    # Packaging and image building
    copr-cli
    fedora-packager
    fedora-packager-kerberos
    flatpak-builder
    genisoimage
    git-evtag
    osbuild-selinux
    udica

    # Network diagnostics
    net-tools
    tcpdump
    traceroute
    usbip
    waypipe
    wireshark

    # Low-level hardware probing
    evtest
    fxload
    i2c-tools
    igt-gpu-tools
    lshw
    tio

    # Camera and capture
    dvb-tools
    libcamera-gstreamer
    libcamera-tools
    v4l-utils

    # Phones. Mobile messaging plumbing included: the MMS daemon and the
    # libpurple SMS plugin that Chatty (dx catalog) drives over D-Bus when a
    # modem is attached.
    android-tools
    feedbackd
    mmsd-tng
    pmbootstrap
    purple-mm-sms

    # Odds and ends
    cascadia-code-fonts
    dbus-x11
    nextcloud-client-nautilus
    p7zip
    p7zip-plugins
    util-linux-script
    wtype
    ydotool
)

# --exclude: virt-manager Recommends (libvirt-daemon-kvm or
# libvirt-daemon-qemu), and either alternative re-imports the meta world
# the list above exists to avoid (the full storage-driver set, gluster
# included, and libvirt-daemon-qemu even requires the bare qemu meta).
# Excluded, the weak dependency is unsatisfiable and dnf skips it.
dnf -y install \
    --exclude=libvirt-daemon-kvm \
    --exclude=libvirt-daemon-qemu \
    "${DX_PACKAGES[@]}"

# ROCm does not play well with the nvidia driver; this image has no nvidia
# variant today, but keep the guard so adding one does not break it
if [[ ! "${IMAGE_NAME}" =~ nvidia ]]; then
    dnf -y install rocm-hip rocm-opencl rocm-smi rocminfo
fi

# Calls from our own COPR. The check fails once Fedora's version sorts
# higher.
calls_copr=copr:copr.fedorainfracloud.org:lorbus:calls
copr_repo lorbus/calls
dnf -y install --enable-repo="${calls_copr}" calls
[[ "$(dnf -q repoquery --installed --qf '%{from_repo}' calls)" == "${calls_copr}" ]]
# Its daemon handles incoming calls. The autostart entry is hidden under the
# systemd-managed session and no preset enables the user unit instead, so
# until Calls was opened once, a call rang only in ModemManager.
systemctl --global enable calls-daemon.service

# NetworkManager from our own COPR, replacing the base's: only its own
# packages come from the COPR. Fail if Fedora's is still installed, which
# the upgrade leaves in place once Fedora's version sorts higher.
nm_copr=copr:copr.fedorainfracloud.org:lorbus:NetworkManager
copr_repo lorbus/NetworkManager
dnf -y upgrade --enable-repo="${nm_copr}" --from-repo="${nm_copr}" 'NetworkManager*'
[[ "$(dnf -q repoquery --installed --qf '%{from_repo}' NetworkManager)" == "${nm_copr}" ]]

# cosign, to verify the very images and attestations this machine runs and
# lets its owner build. Fedora does not package it; sigstore publishes RPMs
# with every release, pinned here the way starship.sh pins its binary:
# exact version, exact checksum. Renovate bumps both together (manager in
# renovate.json5, hash read from the release's cosign_checksums.txt), on a
# PR of its own that builds dx.
# renovate: datasource=github-releases depName=sigstore/cosign
COSIGN_VERSION=v3.1.7
COSIGN_RPM_SHA256=8165d643c96301b28e9afc93ef1d4f5c700dfae2ff82b397c913c9ce64a5f801
cosign_rpm="$(mktemp -d)/cosign.rpm"
curl -fsSL --retry 3 -o "${cosign_rpm}" \
    "https://github.com/sigstore/cosign/releases/download/${COSIGN_VERSION}/cosign-${COSIGN_VERSION#v}-1.x86_64.rpm"
cosign_got="$(sha256sum "${cosign_rpm}" | cut -d' ' -f1)"
if [[ "${cosign_got}" != "${COSIGN_RPM_SHA256}" ]]; then
    echo "::error::cosign ${COSIGN_VERSION} x86_64 rpm hashes to ${cosign_got}, expected ${COSIGN_RPM_SHA256}" >&2
    exit 1
fi
dnf -y install "${cosign_rpm}"
rm -f "${cosign_rpm}"

# VS Code from Microsoft's repo, shipped disabled (repos.sh) and enabled only
# for this transaction
mkdir -p "${VENDOR_REPOS_DIR}"
tee "${VENDOR_REPOS_DIR}/vscode.repo" << 'EOF'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=0
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
dnf -y install --enablerepo=code code

# VS Code in a memory box: what runs away inside it -- a C/C++ indexer, an
# agent session, a build in the integrated terminal -- is reclaimed and, at
# the wall, killed inside VS Code rather than freezing the desktop. The
# incident and the numbers are in docs/memory-pressure.md. Two user-manager
# drop-ins, applied by dash-truncated name to the transient scopes VS Code
# runs in: Electron's own app-com.microsoft.VSCode-<pid>.scope (main
# process, extension hosts and everything they spawn) and gnome-shell's
# app-gnome-com.microsoft.VSCode-<pid>.scope (renderers, GPU process).
# Both names follow the desktop file's id, so prove the id the directories
# are named after is the one this VS Code ships -- upstream renamed it once
# already, from code.desktop, and a rename would otherwise leave the box
# silently empty.
[[ -f /usr/share/applications/com.microsoft.VSCode.desktop ]]
install -Dm0644 /ctx/files/usr/lib/systemd/user/app-com.microsoft.VSCode-.scope.d/90-bluespin-memory-cap.conf \
    /usr/lib/systemd/user/app-com.microsoft.VSCode-.scope.d/90-bluespin-memory-cap.conf
install -Dm0644 /ctx/files/usr/lib/systemd/user/app-gnome-com.microsoft.VSCode-.scope.d/90-bluespin-memory-cap.conf \
    /usr/lib/systemd/user/app-gnome-com.microsoft.VSCode-.scope.d/90-bluespin-memory-cap.conf

# VFIO in the initramfs, for GPU passthrough to guests
install -Dm0644 /ctx/files/usr/lib/dracut/dracut.conf.d/80-vfio.conf \
    /usr/lib/dracut/dracut.conf.d/80-vfio.conf

# Relabel libvirt's /var directories at boot, and make sure the log directory
# exists to be relabelled
install -Dm0644 /ctx/files/usr/lib/systemd/system/libvirt-workaround.service \
    /usr/lib/systemd/system/libvirt-workaround.service
install -Dm0644 /ctx/files/usr/lib/tmpfiles.d/libvirt-workaround.conf \
    /usr/lib/tmpfiles.d/libvirt-workaround.conf

# Put wheel members in the groups the tooling needs
install -Dm0755 /ctx/files/usr/bin/bluespin-dx-groups /usr/bin/bluespin-dx-groups
install -Dm0644 /ctx/files/usr/lib/systemd/system/bluespin-dx-groups.service \
    /usr/lib/systemd/system/bluespin-dx-groups.service

systemctl enable podman.socket
systemctl enable libvirt-workaround.service
systemctl enable bluespin-dx-groups.service

# dx's own preinstalled flatpaks, next to the system set the base installs
# (PhotoCraft, CadCraft, SolidCraft). The base's preinstall unit picks them up.
install -Dm0644 -t /usr/share/flatpak/preinstall.d/ \
    /ctx/files/usr/share/flatpak/preinstall.d/dx.preinstall
