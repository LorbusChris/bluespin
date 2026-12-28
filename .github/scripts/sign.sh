#!/bin/bash
# sign.sh <name@digest>
#
# Sign an image digest twice -- keyed (what on-device policy enforces)
# and keyless (the workflow identity) -- and make sure that both
# signatures stay. A signature that is already there is not added again.
#
# cosign adds a signature by reading the image's list of signatures and
# writing it back. If the registry still serves the list from before the
# first signature, the second one replaces it. That happened on
# 2026-12-28: bluespin-fp5:45 kept only its keyless signature, and
# devices refused the update. So wait until a signature is visible before
# adding the next one, and check both at the end.
#
# Needs COSIGN_PRIVATE_KEY, and cosign.pub in the current directory.
set -uo pipefail

ref=$1
retry="$(dirname "$0")/retry.sh"
identity="https://github.com/${GITHUB_WORKFLOW_REF}"
issuer="https://token.actions.githubusercontent.com"
settle=${SIGN_SETTLE_SECONDS:-10}

has_keyed() {
    cosign verify --key cosign.pub "${ref}" > /dev/null 2>&1
}

has_keyless() {
    cosign verify --certificate-identity "${identity}" \
        --certificate-oidc-issuer "${issuer}" "${ref}" > /dev/null 2>&1
}

wait_for() { # wait_for <check>
    local i
    for ((i = 0; i < 6; i++)); do
        "$1" && return 0
        sleep "${settle}"
    done
    return 1
}

# Retried, for the Rekor reasons retry.sh explains
sign() { # sign [<cosign option>...]
    "${retry}" 3 30 \
        cosign sign -y --new-bundle-format=false --use-signing-config=false "$@" "${ref}"
}

if has_keyed && has_keyless; then
    echo "${ref} already signed; skipping"
    exit 0
fi

for round in 1 2 3; do
    has_keyed || { sign --key env://COSIGN_PRIVATE_KEY && wait_for has_keyed; }
    has_keyless || { sign && wait_for has_keyless; }

    # The checks above can be served an outdated list, too
    sleep "${settle}"
    if has_keyed && has_keyless; then
        echo "${ref}: both signatures verified"
        exit 0
    fi
    echo "::warning::${ref} lacks a signature after round ${round}"
done

echo "::error::${ref} is not fully signed; devices will refuse it"
exit 1
