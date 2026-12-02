#!/usr/bin/env bash
# The images that the image, module and config contracts check. They are built
# from the project under tags of this checkout (tests/stack.sh), the same tags
# that the end-to-end stack runs, so no other checkout can replace an image
# between its build and its check. A run holds the lock of the end-to-end stack
# of this checkout from the build to the removal of the images, so it excludes
# an end-to-end run of the checkout and the other way round.
#
# Usage: tests/images.sh run <contract> <name>...   builds the images, runs
#            tests/<contract>.sh with their tags, removes them, and exits with
#            the status of the contract; a failed build or removal fails too
#        tests/images.sh tag <name>                 prints the tag of the image
#            <name>: php-fpm or nginx
set -euo pipefail

cd "$(dirname "$0")/.."
source tests/stack.sh

_tag() {
    case "$1" in
        php-fpm) echo "${E2E_IMAGE_PHP_FPM}" ;;
        nginx) echo "${E2E_IMAGE_NGINX}" ;;
        *) echo "usage: tests/images.sh tag php-fpm|nginx" >&2; return 2 ;;
    esac
}

case "${1:-}" in
    run)
        contract="${2:?usage: tests/images.sh run <contract> <name>...}"
        shift 2
        tags=()
        for name in "$@"; do
            tags+=("$(_tag "${name}")")
        done
        stack_use lam-e2e
        # the private images are removed on every way out, an interrupt included:
        # a signal waits for the running build or contract to end, then the EXIT
        # trap removes the images under the lock and the exit status stays
        # that of the signal; a failed lookup or removal turns a green run red
        _images_exit() {
            local code=$?
            trap '' INT TERM
            if ! stack_images_down; then
                echo "FAIL  the test images of this checkout could not be removed" >&2
                if [[ ${code} -eq 0 ]]; then
                    code=1
                fi
            fi
            exit "${code}"
        }
        trap _images_exit EXIT
        trap 'exit 143' TERM
        trap 'exit 130' INT
        status=0
        docker compose -f tests/e2e/docker-compose.yml build --quiet lam lam-proxy > /dev/null || status=$?
        if [[ ${status} -eq 0 ]]; then
            bash "${IMAGES_CONTRACT_DIR:-tests}/${contract}.sh" "${tags[@]}" || status=$?
        fi
        exit "${status}"
        ;;
    tag)
        _tag "${2:-}"
        ;;
    *)
        echo "usage: tests/images.sh run <contract> <name>... | tag <name>" >&2
        exit 2
        ;;
esac
