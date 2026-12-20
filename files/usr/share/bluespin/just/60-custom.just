# bluespin's own ujust recipes, imported by the vendored entry justfile
# (files/usr/share/bluespin/just/justfile).

# Enroll bluespin's Secure Boot key - needed to boot the surface kernel with Secure Boot enabled
enroll-secureboot-key:
    #!/usr/bin/bash
    set -euo pipefail
    echo "This enrolls bluespin's Secure Boot signing key (MOK) so the signed"
    echo "kernel-surface boots with Secure Boot enabled."
    echo
    echo "mokutil will ask you to create a one-time password. At the next boot,"
    echo "the blue MOK manager appears (QWERTY layout): choose 'Enroll MOK',"
    echo "'Continue', 'Yes', and enter that password."
    sudo mokutil --import /usr/lib/pki/bluespin-secureboot.der

# Let your user drive Tailscale without sudo (sets you as the operator)
tailscale-operator:
    sudo tailscale set --operator="$USER"

# Install an opt-in flatpak set, per-user: extra or dx
install-flatpaks SET="prompt":
    #!/usr/bin/bash
    set -euo pipefail
    # Per-user on purpose: the preinstalled apps are system installations
    # owned by the image; these catalogs are a personal choice, need no
    # root, and uninstall without touching the OS-level set. uupd's flatpak
    # module updates both scopes.
    setname={{ SET }}
    if [ "${setname}" = "prompt" ]; then
        echo "Which set?"
        setname=$(cd /usr/share/bluespin/flatpaks && ls -- *.list | sed 's/\.list$//' | xargs ugum choose)
    fi
    file="/usr/share/bluespin/flatpaks/${setname}.list"
    if [ ! -f "${file}" ]; then
        echo "no such set '${setname}'; available:"
        ls /usr/share/bluespin/flatpaks/ | sed -e 's/\.list$//' -e 's/^/  /'
        exit 1
    fi
    flatpak remote-add --user --if-not-exists flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo
    grep -vE '^[[:space:]]*(#|$)' "${file}" | \
        xargs flatpak install --user -y --noninteractive --or-update flathub

# Remove everything an opt-in flatpak set installed (user scope only)
remove-flatpaks SET="prompt":
    #!/usr/bin/bash
    set -euo pipefail
    setname={{ SET }}
    if [ "${setname}" = "prompt" ]; then
        echo "Which set?"
        setname=$(cd /usr/share/bluespin/flatpaks && ls -- *.list | sed 's/\.list$//' | xargs ugum choose)
    fi
    file="/usr/share/bluespin/flatpaks/${setname}.list"
    if [ ! -f "${file}" ]; then
        echo "no such set '${setname}'; available:"
        ls /usr/share/bluespin/flatpaks/ | sed -e 's/\.list$//' -e 's/^/  /'
        exit 1
    fi
    while IFS= read -r app; do
        flatpak uninstall --user -y --noninteractive "${app}" 2>/dev/null \
            || echo "  ${app} was not installed, skipping"
    done < <(grep -vE '^[[:space:]]*(#|$)' "${file}")

# Create a swap file and switch from zram to zswap (btrfs /var; needs sudo)
setup-swapfile SIZE="":
    #!/usr/bin/bash
    set -euo pipefail
    # For a machine the first boot left on zram, or after remove-swapfile.
    # No SIZE: the first-boot size, RAM up to 32G and a tenth of the
    # filesystem. Switches without a reboot, never zram and zswap at once:
    # the file first, then zram off, then zswap on. See docs/memory-pressure.md.
    size="{{ SIZE }}"
    if [ -e /var/swap/swapfile ]; then
        echo "/var/swap/swapfile exists already:"
        swapon --show
        echo "run 'ujust remove-swapfile' first to change its size"
        exit 1
    fi
    sudo /usr/libexec/bluespin-swapfile-setup --force ${size:+--size "${size}"}
    sudo systemctl start var-swap-swapfile.swap
    echo "Turning zram off; its pages move to RAM or the file (slow if it is full)."
    sudo systemctl stop dev-zram0.swap systemd-zram-setup@zram0.service
    sudo systemctl restart bluespin-zswap.service
    swapon --show
    echo "zswap: $(cat /sys/module/zswap/parameters/enabled), $(cat /sys/module/zswap/parameters/compressor)"

# Remove the swap file and switch back to zram for good (needs sudo)
remove-swapfile:
    #!/usr/bin/bash
    set -euo pipefail
    # The stamp keeps the first-boot service from creating the file again;
    # setup-swapfile brings it back. See docs/memory-pressure.md.
    file=/var/swap/swapfile
    zswap=/sys/module/zswap/parameters/enabled
    if [ -e "${file}" ]; then
        echo N | sudo tee "${zswap}" >/dev/null
        echo "Moving the swap file's pages back to RAM."
        if ! sudo swapoff "${file}"; then
            echo Y | sudo tee "${zswap}" >/dev/null
            echo "Not enough free RAM for them; reboot and run this again first thing."
            exit 1
        fi
        sudo systemctl stop var-swap-swapfile.swap
        sudo rm -f "${file}"
        sudo btrfs subvolume delete /var/swap
    fi
    echo "removed by ujust remove-swapfile" | sudo install -Dm0644 /dev/stdin /var/lib/bluespin/swapfile-setup
    sudo systemctl start dev-zram0.swap
    sudo systemctl restart bluespin-zswap.service
    swapon --show
