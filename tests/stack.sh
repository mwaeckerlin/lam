# Sourced by the runners of tests/: every compose stack of a runner belongs to
# the checkout. Its project name carries the hash of the path of the checkout,
# each of its containers carries that hash as the label lam.e2e-owner and the
# run of the machine queue as claude.machine-run, one command of a stack runs at
# a time under its flock, and a stack is removed only after its containers were
# listed and every one of them carries this checkout; a listing that fails keeps
# the stack. The images under test are built by the stack under tags of this
# checkout, so no other checkout can replace them.

STACK_ROOT="$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")"
E2E_OWNER="$(printf '%s' "${STACK_ROOT}" | sha256sum | cut -c1-8)"
export E2E_OWNER
E2E_LABEL="lam.e2e-owner"
# the images under test, built by tests/e2e/docker-compose.yml
export E2E_IMAGE_PHP_FPM="lam-e2e:php-fpm-${E2E_OWNER}"
export E2E_IMAGE_NGINX="lam-e2e:nginx-${E2E_OWNER}"
# the images this checkout builds for a test stack and removes with it
STACK_IMAGES=("${E2E_IMAGE_PHP_FPM}" "${E2E_IMAGE_NGINX}")

# stack_use <name>: the project of the stack <name> of this checkout, under its lock
stack_use() {
    export COMPOSE_PROJECT_NAME="$1-${E2E_OWNER}"
    local lock="${E2E_LOCK_DIR:-${STACK_ROOT}/build}/e2e-$1.lock"
    mkdir -p "$(dirname "${lock}")"
    exec 9> "${lock}"
    if ! flock -n 9; then
        echo "FAIL  another command of the stack $1 of this checkout runs"
        exit 1
    fi
}

# stack_owned: the containers of the stack were listed, and every one carries
# the owner label of this checkout; an empty listing counts as empty only after
# a successful `docker ps`
stack_owned() {
    local listing line
    if ! listing=$(docker ps -a --filter "label=com.docker.compose.project=${COMPOSE_PROJECT_NAME}" --format "{{.ID}} {{.Label \"${E2E_LABEL}\"}}"); then
        echo "the containers of the stack ${COMPOSE_PROJECT_NAME} could not be listed, so the stack stays" >&2
        return 1
    fi
    while IFS= read -r line; do
        if [[ -z "${line}" ]]; then
            continue
        fi
        if [[ "${line}" != *" "* || "${line#* }" != "${E2E_OWNER}" ]]; then
            echo "the stack ${COMPOSE_PROJECT_NAME} holds a container of another owner, or of none, and stays" >&2
            return 1
        fi
    done <<< "${listing}"
    stack_resources_owned volume || return 1
    stack_resources_owned network || return 1
    return 0
}

# stack_resources_owned <volume|network>: every volume or network of the project
# was listed, by the compose project label and by the name prefix of the
# project, and carries exactly the owner label of this checkout; a failed
# listing keeps the stack, and so does a resource without or with another owner
# (`compose down --volumes` would remove it with the project)
stack_resources_owned() {
    local kind="$1" filter listing line
    for filter in "label=com.docker.compose.project=${COMPOSE_PROJECT_NAME}" "name=${COMPOSE_PROJECT_NAME}_"; do
        if ! listing=$(docker "${kind}" ls --filter "${filter}" --format "{{.Name}} {{.Label \"${E2E_LABEL}\"}}"); then
            echo "the ${kind}s of the stack ${COMPOSE_PROJECT_NAME} could not be listed, so the stack stays" >&2
            return 1
        fi
        while IFS= read -r line; do
            if [[ -z "${line}" ]]; then
                continue
            fi
            # the name filter matches a substring: only a name that starts with
            # the project and an underscore belongs to the project
            if [[ "${filter}" == name=* && "${line}" != "${COMPOSE_PROJECT_NAME}_"* ]]; then
                continue
            fi
            if [[ "${line}" != *" "* || "${line#* }" != "${E2E_OWNER}" ]]; then
                echo "the stack ${COMPOSE_PROJECT_NAME} holds a ${kind} of another owner, or of none, and stays: ${line%% *}" >&2
                return 1
            fi
        done <<< "${listing}"
    done
    return 0
}

# stack_images_down: removes the images of STACK_IMAGES that exist; an image is
# absent only when the listing succeeded and printed nothing, so a failed
# listing and a failed removal both fail
stack_images_down() {
    local image listing
    for image in "${STACK_IMAGES[@]}"; do
        if ! listing=$(docker image ls --quiet --filter "reference=${image}"); then
            echo "the image ${image} could not be looked up, so it stays" >&2
            return 1
        fi
        if [[ -n "${listing}" ]]; then
            docker image rm "${image}" > /dev/null || return 1
        fi
    done
    return 0
}

# stack_down: removes the stack of COMPOSE with its volumes and the images it
# built, when it is this checkout's; fails when the removal fails
stack_down() {
    stack_owned || return 1
    "${COMPOSE[@]}" down --volumes --remove-orphans --rmi local || return 1
    stack_images_down
}

# stack_exit: the EXIT trap of a runner; removes the stack, keeps the status of
# a failed run, and fails a successful run when the removal fails
stack_exit() {
    local status=$?
    if ! stack_down > /dev/null 2>&1; then
        echo "FAIL  the test stack of this checkout could not be removed" >&2
        if [[ ${status} -eq 0 ]]; then
            status=1
        fi
    fi
    exit "${status}"
}
