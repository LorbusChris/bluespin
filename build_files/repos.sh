#!/bin/bash
# The image's third-party repos ship as files in dnf5's vendor directory,
# where Fedora's own live from 45 on, and disabled: /usr belongs to the image
# and every update replaces it, while a file in /etc/yum.repos.d stops getting
# the image's changes once anyone edits it. Builds enable a repo for one
# transaction (--enable-repo=<id>); a user turns one on with `dnf
# config-manager setopt <id>.enabled=1` (an override under /etc) or with `dnf
# copr enable`, whose same-named file in /etc masks the shipped one.

VENDOR_REPOS_DIR=/usr/share/dnf5/repos.d

# copr_repo <owner>/<project>: install the COPR's repo file, disabled, named
# and keyed as `dnf copr enable` would (repo id
# copr:copr.fedorainfracloud.org:<owner>:<project>, group_<name> for
# @<name>).
copr_repo() {
    local owner=${1%/*} project=${1#*/} releasever id file
    releasever="$(dnf --dump-variables 2>/dev/null | sed -n 's/^releasever = //p')"
    [[ -n "${releasever}" ]] || return 1
    id="copr:copr.fedorainfracloud.org:${owner/#@/group_}:${project}"
    file="${VENDOR_REPOS_DIR}/_${id}.repo"
    mkdir -p "${VENDOR_REPOS_DIR}"
    curl -fsSL --retry 3 -o "${file}" \
        "https://copr.fedorainfracloud.org/coprs/${owner/#@/g/}/${project}/repo/fedora-${releasever}/dnf.repo" ||
        return 1
    grep -qxF "[${id}]" "${file}" || return 1
    sed -i 's/^enabled=1$/enabled=0/' "${file}"
}

# End of a layer: every repo file the build added must be in the vendor
# directory. A `dnf copr enable` or a stray file in /etc/yum.repos.d would
# otherwise ship there again; packaged repo files stay where their package
# puts them.
assert_repo_files_in_usr() {
    local f stray=0
    for f in /etc/yum.repos.d/*.repo; do
        [[ -e "${f}" ]] || continue
        rpm -qf "${f}" >/dev/null 2>&1 && continue
        echo "::error::${f} belongs in ${VENDOR_REPOS_DIR} (see build_files/repos.sh)" >&2
        stray=1
    done
    return "${stray}"
}
