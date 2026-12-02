#!/usr/bin/env bash
# Ownership contract of tests/stack.sh and the runner that uses it, with a fake
# `docker` first in PATH: a stack is changed only when its containers were
# listed and every one carries this checkout's owner label, only while the lock
# of the stack is free, and a failed removal stops the run before it starts the
# stack. The images under test have tags of this checkout. The fake docker
# records its calls; no stack is started.
#
# Usage: tests/stack-ownership.sh

set -uo pipefail
ROOT="$(dirname "$(dirname "$(realpath "$0")")")"
OWNER="$(printf '%s' "${ROOT}" | sha256sum | cut -c1-8)"
REPO=lam
STACK=lam-e2e
RUNNERS=(run-e2e.sh)
# the images of tests/images.sh run and the tags the contract receives
IMAGE_NAMES=(php-fpm nginx)
EXPECTED_ARGS="lam-e2e:php-fpm-${OWNER} lam-e2e:nginx-${OWNER} "
# the files of the test stack: no tag of the product image may stay in them
STACK_FILES=("${ROOT}/tests/e2e/docker-compose.yml")

PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

WORK=$(mktemp -d)
trap 'rm -rf "${WORK}"' EXIT
mkdir "${WORK}/bin"
cat > "${WORK}/bin/docker" << 'FAKE'
#!/usr/bin/env bash
echo "$* [project=${COMPOSE_PROJECT_NAME:-}]" >> "${FAKE_DOCKER_LOG}"
# compose refuses a file whose required variable ${VAR:?message} is unset or empty
if [[ "$1" == compose ]]; then
    previous=""
    for argument in "$@"; do
        if [[ "${previous}" == -f && -f "${argument}" ]]; then
            for required in $(grep -o -E '\$\{[A-Za-z_0-9]+:\?' "${argument}"); do
                required="${required#\$\{}"
                required="${required%:\?}"
                if [[ -z "${!required:-}" ]]; then
                    echo "required variable ${required} is missing a value" >&2
                    exit 1
                fi
            done
        fi
        previous="${argument}"
    done
fi
if [[ "$1" == ps ]]; then
    case "${FAKE_PS}" in
        fail) exit 1 ;;
        own) echo "a1 ${FAKE_OWNER}" ;;
        foreign) echo "a1 ffffffff" ;;
        unlabelled) echo "a1 " ;;
        mixed) echo "a1 ${FAKE_OWNER}"; echo "a2 ${FAKE_OWNER}"; echo "a3 " ;;
    esac
fi
if [[ " $* " == *" down "* ]]; then
    case "${FAKE_DOWN:-}" in
        fail) exit 1 ;;
        second) [[ $(grep -c ' down ' "${FAKE_DOCKER_LOG}") -ge 2 ]] && exit 1 ;;
    esac
fi
if [[ "$1 $2" == "image rm" && "${FAKE_RM:-}" == fail ]]; then
    exit 1
fi
if [[ "$1 $2" == "image ls" ]]; then
    case "${FAKE_LS:-}" in
        fail) exit 1 ;;
        absent) ;;
        *)
            if [[ -z "${FAKE_STATE:-}" ]]; then
                echo "0123456789ab"
            else
                # the images exist that a build created and a removal has not removed
                for argument in "$@"; do
                    if [[ "${argument}" == reference=* ]]; then
                        reference="${argument#reference=}"
                        if [[ -e "${FAKE_STATE}/${reference//[:\/]/_}" ]]; then
                            echo "0123456789ab"
                        fi
                    fi
                done
            fi
            ;;
    esac
fi
if [[ "$1 $2" == "image rm" && -n "${FAKE_STATE:-}" ]]; then
    rm -f "${FAKE_STATE}/${3//[:\/]/_}"
fi
# a build takes FAKE_BUILD_SLEEP seconds and creates the images of the stack
if [[ "$1" == compose && " $* " == *" build "* ]]; then
    if [[ -n "${FAKE_BUILD_SLEEP:-}" ]]; then
        sleep "${FAKE_BUILD_SLEEP}"
    fi
    if [[ -n "${FAKE_STATE:-}" ]]; then
        for variable in E2E_IMAGE E2E_IMAGE_PHP_FPM E2E_IMAGE_NGINX E2E_IMAGE_INOTIFY E2E_IMAGE_CRON E2E_IMAGE_OWN; do
            if [[ -n "${!variable:-}" ]]; then
                : > "${FAKE_STATE}/${!variable//[:\/]/_}"
            fi
        done
    fi
fi
# the user of the image under test: its Config.User, and its /etc/passwd read from a container
if [[ "$1 $2" == "image inspect" ]]; then
    echo "somebody"
fi
if [[ "$1" == create ]]; then
    printf '%064d\n' 0
fi
if [[ "$1" == cp ]]; then
    tar -cf - -C "${FAKE_PASSWD_DIR}" passwd
fi
# the volumes and networks of the project, as the case sets them
if [[ "$1" == volume || "$1" == network ]] && [[ "$2" == ls ]]; then
    kind_var=FAKE_VOLUMES
    if [[ "$1" == network ]]; then
        kind_var=FAKE_NETWORKS
    fi
    # the query is by the compose project label or by the name; FAKE_VIA=label|name
    # lets only that query return the case, the other one returns an empty list
    query=name
    for argument in "$@"; do
        if [[ "${argument}" == label=* ]]; then
            query=label
        fi
    done
    state="${!kind_var:-}"
    if [[ -n "${FAKE_VIA:-}" && "${FAKE_VIA}" != "${query}" ]]; then
        state=""
    fi
    case "${state}" in
        fail) exit 1 ;;
        unrelated) if [[ "${query}" == name ]]; then echo "backup_${COMPOSE_PROJECT_NAME}_data ffffffff"; fi ;;
        own) echo "${COMPOSE_PROJECT_NAME}_r1 ${FAKE_OWNER}" ;;
        foreign) echo "${COMPOSE_PROJECT_NAME}_r1 ffffffff" ;;
        unlabelled) echo "${COMPOSE_PROJECT_NAME}_r1 " ;;
        mixed) echo "${COMPOSE_PROJECT_NAME}_r1 ${FAKE_OWNER}"; echo "${COMPOSE_PROJECT_NAME}_r2 " ;;
    esac
fi
# docker run ends with the status the case sets, as docker reports it for the program
if [[ "$1" == run && -n "${FAKE_RUN_STATUS:-}" ]]; then
    exit "${FAKE_RUN_STATUS}"
fi
exit 0
FAKE
chmod +x "${WORK}/bin/docker"
export PATH="${WORK}/bin:${PATH}"
export FAKE_DOCKER_LOG="${WORK}/docker.log"
export FAKE_OWNER="${OWNER}"
mkdir "${WORK}/etc"
printf 'somebody:x:100:101:somebody:/home/somebody:/bin/false\n' > "${WORK}/etc/passwd"
export FAKE_PASSWD_DIR="${WORK}/etc"
export E2E_LOCK_DIR="${WORK}/locks"

# a command of the fake log that changes a stack
_changed() { grep -q -E '^compose .* (down|up|run|build|create|rm|kill|start|restart|exec)' "${FAKE_DOCKER_LOG}"; }
# a command of the fake log that starts a stack
_started() { grep -q -E '^compose .* (up|run|build|create|start|exec)' "${FAKE_DOCKER_LOG}"; }

# _runner <listing> <runner> [down]: runs a runner of tests/ with the fake listing
_runner() {
    : > "${FAKE_DOCKER_LOG}"
    OUTPUT=$(FAKE_PS="$1" FAKE_DOWN="${3:-}" bash "${ROOT}/tests/$2" 2>&1)
    STATUS=$?
}

echo "==> Ownership contract: tests/stack.sh"

# the helper itself: the own stack is removed under the project of the checkout
: > "${FAKE_DOCKER_LOG}"
OUTPUT=$(FAKE_PS=own bash -c 'source "$1/tests/stack.sh"; stack_use "$2"; COMPOSE=(docker compose -f x.yml); stack_down' _ "${ROOT}" "${STACK}" 2>&1)
if [[ $? -eq 0 ]] && grep -q "^compose -f x.yml down --volumes --remove-orphans --rmi local \[project=${STACK}-${OWNER}\]" "${FAKE_DOCKER_LOG}"; then
    _pass "own_stack_is_removed_under_the_project_of_the_checkout"
else
    _fail "own_stack_is_removed_under_the_project_of_the_checkout" "${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# every runner keeps a stack it cannot list, or one with a container of another owner or of none
for runner in "${RUNNERS[@]}"; do
    for listing in fail foreign unlabelled mixed; do
        _runner "${listing}" "${runner}"
        if [[ ${STATUS} -ne 0 ]] && ! _changed && [[ "${OUTPUT}" == *"could not be listed"* || "${OUTPUT}" == *"another owner"* ]]; then
            _pass "${runner%.sh}_keeps_the_stack_on_a_${listing}_listing"
        else
            _fail "${runner%.sh}_keeps_the_stack_on_a_${listing}_listing" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
        fi
    done
done

# a removal that fails at the start stops the run before it starts the stack
for runner in "${RUNNERS[@]}"; do
    _runner own "${runner}" fail
    if [[ ${STATUS} -ne 0 ]] && grep -q -E '^compose .* down ' "${FAKE_DOCKER_LOG}" && ! _started; then
        _pass "${runner%.sh}_does_not_start_after_a_failed_removal"
    else
        _fail "${runner%.sh}_does_not_start_after_a_failed_removal" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
    fi
done

# a removal that fails at the end fails the run, although every step before it passed
for runner in "${RUNNERS[@]}"; do
    _runner own "${runner}" second
    if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"could not be removed"* ]]; then
        _pass "${runner%.sh}_fails_when_the_final_removal_fails"
    else
        _fail "${runner%.sh}_fails_when_the_final_removal_fails" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
    fi
done

# the stack refers to the images under test by the tags of this checkout only
if ! grep -n -E "^\s*image: mwaeckerlin/${REPO}([:\" ]|$)" "${STACK_FILES[@]}" > /dev/null; then
    _pass "stack_uses_no_shared_tag_of_the_image_under_test"
else
    _fail "stack_uses_no_shared_tag_of_the_image_under_test" "$(grep -n -E "^\s*image: mwaeckerlin/${REPO}([:\" ]|$)" "${STACK_FILES[@]}")"
fi

# the image, config and module contracts check the images built under the tags of this checkout
if [[ "$(bash "${ROOT}/tests/images.sh" tag php-fpm)" == "lam-e2e:php-fpm-${OWNER}" \
    && "$(bash "${ROOT}/tests/images.sh" tag nginx)" == "lam-e2e:nginx-${OWNER}" ]] \
    && ! grep -q -E '"test:(image|config)":.*mwaeckerlin/' "${ROOT}/package.json"; then
    _pass "contracts_check_the_images_of_this_checkout"
else
    _fail "contracts_check_the_images_of_this_checkout" "tags: $(bash "${ROOT}/tests/images.sh" tag php-fpm) $(bash "${ROOT}/tests/images.sh" tag nginx); $(grep -E '"test:(image|config)"' "${ROOT}/package.json")"
fi

# the compose file needs its variables from the moment tests/stack.sh is sourced,
# before the first compose command; the fake compose refuses a missing one
: > "${FAKE_DOCKER_LOG}"
OUTPUT=$(env -u E2E_OWNER -u E2E_IMAGE -u E2E_IMAGE_PHP_FPM -u E2E_IMAGE_NGINX FAKE_PS=own docker compose -f "${STACK_FILES[0]}" down 2>&1)
if [[ $? -ne 0 && "${OUTPUT}" == *"is missing a value"* ]]; then
    _pass "fake_compose_refuses_a_missing_required_variable"
else
    _fail "fake_compose_refuses_a_missing_required_variable" "${OUTPUT}"
fi
: > "${FAKE_DOCKER_LOG}"
OUTPUT=$(env -u E2E_OWNER -u E2E_IMAGE -u E2E_IMAGE_PHP_FPM -u E2E_IMAGE_NGINX FAKE_PS=own bash -c 'source "$1/tests/stack.sh"; stack_use "$2"; COMPOSE=(docker compose -f "$3"); stack_down' _ "${ROOT}" "${STACK}" "${STACK_FILES[0]}" 2>&1)
if [[ $? -eq 0 ]] && grep -q ' down --volumes ' "${FAKE_DOCKER_LOG}"; then
    _pass "compose_variables_are_defined_when_stack_sh_is_sourced"
else
    _fail "compose_variables_are_defined_when_stack_sh_is_sourced" "${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# the EXIT trap of the runners: a green run fails when the removal fails, a red run keeps its status
_stack_exit() {
    : > "${FAKE_DOCKER_LOG}"
    FAKE_PS=own FAKE_DOWN="$2" FAKE_LS="${3:-}" bash -c 'source "$1/tests/stack.sh"; stack_use "$3"; COMPOSE=(docker compose -f x.yml); trap stack_exit EXIT; exit "$2"' _ "${ROOT}" "$1" "${STACK}" > /dev/null 2>&1
    STATUS=$?
}
_stack_exit 0 fail
if [[ ${STATUS} -ne 0 ]]; then _pass "stack_exit_fails_a_green_run_when_the_removal_fails"; else _fail "stack_exit_fails_a_green_run_when_the_removal_fails" "exit ${STATUS}"; fi
_stack_exit 7 fail
if [[ ${STATUS} -eq 7 ]]; then _pass "stack_exit_keeps_the_status_of_a_red_run"; else _fail "stack_exit_keeps_the_status_of_a_red_run" "exit ${STATUS}"; fi
_stack_exit 0 ""
if [[ ${STATUS} -eq 0 ]]; then _pass "stack_exit_passes_a_green_run_with_a_removed_stack"; else _fail "stack_exit_passes_a_green_run_with_a_removed_stack" "exit ${STATUS}"; fi

# tests/images.sh run builds the images of this checkout, gives their tags to
# the contract, removes them, and keeps the status of the contract
mkdir "${WORK}/contracts"
printf '#!/usr/bin/env bash\nprintf "%%s " "$@" > "${FAKE_ARGS}"\n' > "${WORK}/contracts/ok.sh"
printf '#!/usr/bin/env bash\nexit 7\n' > "${WORK}/contracts/red.sh"
export FAKE_ARGS="${WORK}/args" IMAGES_CONTRACT_DIR="${WORK}/contracts"
_images() {
    : > "${FAKE_DOCKER_LOG}"
    : > "${FAKE_ARGS}"
    OUTPUT=$(FAKE_PS=own FAKE_RM="${2:-}" FAKE_LS="${3:-}" bash "${ROOT}/tests/images.sh" run "$1" "${IMAGE_NAMES[@]}" 2>&1)
    STATUS=$?
}
_images ok
if [[ ${STATUS} -eq 0 && "$(< "${FAKE_ARGS}")" == "${EXPECTED_ARGS}" ]] && grep -q '^compose .* build ' "${FAKE_DOCKER_LOG}" && grep -q '^image rm ' "${FAKE_DOCKER_LOG}"; then
    _pass "images_run_builds_checks_and_removes_the_images_of_this_checkout"
else
    _fail "images_run_builds_checks_and_removes_the_images_of_this_checkout" "exit ${STATUS}, args «$(< "${FAKE_ARGS}")»: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi
_images red
if [[ ${STATUS} -eq 7 ]] && grep -q '^image rm ' "${FAKE_DOCKER_LOG}"; then
    _pass "images_run_keeps_the_status_of_a_failed_contract_and_removes_the_images"
else
    _fail "images_run_keeps_the_status_of_a_failed_contract_and_removes_the_images" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi
_images ok fail
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"could not be removed"* ]]; then
    _pass "images_run_fails_when_the_removal_fails"
else
    _fail "images_run_fails_when_the_removal_fails" "exit ${STATUS}: ${OUTPUT: -300}"
fi

# an image counts as absent only when the listing succeeded and printed nothing:
# a failed listing fails the cleanup, a red status stays, and an absent image needs no removal
_images ok "" fail
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"could not be looked up"* ]]; then
    _pass "images_run_fails_when_an_image_cannot_be_looked_up"
else
    _fail "images_run_fails_when_an_image_cannot_be_looked_up" "exit ${STATUS}: ${OUTPUT: -300}"
fi
_images red "" fail
if [[ ${STATUS} -eq 7 ]]; then
    _pass "images_run_keeps_the_status_of_a_failed_contract_when_an_image_cannot_be_looked_up"
else
    _fail "images_run_keeps_the_status_of_a_failed_contract_when_an_image_cannot_be_looked_up" "exit ${STATUS}: ${OUTPUT: -300}"
fi
_images ok "" absent
if [[ ${STATUS} -eq 0 ]] && ! grep -q '^image rm ' "${FAKE_DOCKER_LOG}"; then
    _pass "images_run_removes_nothing_that_is_absent"
else
    _fail "images_run_removes_nothing_that_is_absent" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi
: > "${FAKE_DOCKER_LOG}"
OUTPUT=$(FAKE_PS=own FAKE_LS=fail bash -c 'source "$1/tests/stack.sh"; stack_use "$2"; COMPOSE=(docker compose -f x.yml); stack_down' _ "${ROOT}" "${STACK}" 2>&1)
if [[ $? -ne 0 && "${OUTPUT}" == *"could not be looked up"* ]]; then
    _pass "stack_down_fails_when_an_image_cannot_be_looked_up"
else
    _fail "stack_down_fails_when_an_image_cannot_be_looked_up" "${OUTPUT}"
fi
_stack_exit 0 "" fail
if [[ ${STATUS} -ne 0 ]]; then _pass "stack_exit_fails_a_green_run_when_an_image_cannot_be_looked_up"; else _fail "stack_exit_fails_a_green_run_when_an_image_cannot_be_looked_up" "exit ${STATUS}"; fi
_stack_exit 7 "" fail
if [[ ${STATUS} -eq 7 ]]; then _pass "stack_exit_keeps_the_status_of_a_red_run_when_an_image_cannot_be_looked_up"; else _fail "stack_exit_keeps_the_status_of_a_red_run_when_an_image_cannot_be_looked_up" "exit ${STATUS}"; fi

# the test images run unprivileged: the last USER of every Dockerfile is not root,
# and the seed and the test client start as the user of the image under test
for dockerfile in "${ROOT}/tests/e2e/Dockerfile" "${ROOT}/tests/e2e/openldap/Dockerfile"; do
    user=$(grep -E '^\s*USER ' "${dockerfile}" | tail -n 1 | awk '{print $2}')
    name="${dockerfile#"${ROOT}"/tests/}"
    if [[ -n "${user}" && "${user}" != root* && "${user}" != 0 && "${user}" != 0:* ]]; then
        _pass "test_image_${name//\//_}_runs_unprivileged"
    else
        _fail "test_image_${name//\//_}_runs_unprivileged" "the last USER is «${user}»"
    fi
done
if [[ "$(grep -c 'user: "${E2E_USER:-}"' "${ROOT}/tests/e2e/docker-compose.yml")" -eq 3 ]]; then
    _pass "seeds_and_test_client_start_as_the_user_of_the_image_under_test"
else
    _fail "seeds_and_test_client_start_as_the_user_of_the_image_under_test" "$(grep -n 'user:' "${ROOT}/tests/e2e/docker-compose.yml")"
fi

# image-contract.sh takes only the status 127 of docker run as the proof that a
# program is absent; 0 means the program ran, 126 can be a file that exists but
# cannot be run, and 125 is a failure of docker itself
for status in 127 126 125 0; do
    OUTPUT=$(FAKE_PS=own FAKE_RUN_STATUS="${status}" bash "${ROOT}/tests/image-contract.sh" probe-image 2>&1)
    case "${status}" in
        127) expected="  PASS  probe-image_no_sh" ;;
        126|125) expected="  FAIL  probe-image_no_sh: docker run ended with status ${status}" ;;
        0) expected="  FAIL  probe-image_no_sh: /bin/sh exists" ;;
    esac
    if [[ "${OUTPUT}" == *"${expected}"* ]]; then
        _pass "image_contract_reads_status_${status}_of_docker_run_correctly"
    else
        _fail "image_contract_reads_status_${status}_of_docker_run_correctly" "${OUTPUT: -400}"
    fi
done

# the container that the runner creates to read the user of the image carries
# the queue label and the owner label of this checkout, so a killed run leaves
# an attributable container
: > "${FAKE_DOCKER_LOG}"
OUTPUT=$(FAKE_PS=own PACTA_LOCK_HOLDER_MACHINE=machine-42 bash "${ROOT}/tests/run-e2e.sh" 2>&1)
if grep -q -E "^create --label claude.machine-run=machine-42 --label lam.e2e-owner=${OWNER} lam-e2e:php-fpm-${OWNER} " "${FAKE_DOCKER_LOG}"; then
    _pass "run-e2e_labels_the_container_that_reads_the_user_of_the_image"
else
    _fail "run-e2e_labels_the_container_that_reads_the_user_of_the_image" "$(grep '^create ' "${FAKE_DOCKER_LOG}")"
fi

# an idle project without containers: `compose down --volumes` removes its
# volumes and networks, so each of them has to carry exactly this checkout's owner
_idle() {
    : > "${FAKE_DOCKER_LOG}"
    OUTPUT=$(FAKE_PS=empty FAKE_VOLUMES="$1" FAKE_NETWORKS="$2" bash -c 'source "$1/tests/stack.sh"; stack_use "$2"; COMPOSE=(docker compose -f x.yml); stack_down' _ "${3:-${ROOT}}" "${STACK}" 2>&1)
    STATUS=$?
}
for kind in volumes networks; do
    for state in unlabelled foreign mixed fail; do
        if [[ "${kind}" == volumes ]]; then _idle "${state}" own; else _idle own "${state}"; fi
        if [[ ${STATUS} -ne 0 ]] && ! grep -q -E '^compose .* down ' "${FAKE_DOCKER_LOG}" \
            && [[ "${OUTPUT}" == *"could not be listed"* || "${OUTPUT}" == *"another owner"* ]]; then
            _pass "idle_stack_with_a_${state}_${kind%s}_listing_keeps_everything"
        else
            _fail "idle_stack_with_a_${state}_${kind%s}_listing_keeps_everything" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
        fi
    done
done
_idle own own
if [[ ${STATUS} -eq 0 ]] && grep -q -E '^compose .* down --volumes ' "${FAKE_DOCKER_LOG}"; then
    _pass "idle_stack_with_owned_volumes_and_networks_is_removed"
else
    _fail "idle_stack_with_owned_volumes_and_networks_is_removed" "exit ${STATUS}: ${OUTPUT: -300}"
fi
_idle "" ""
if [[ ${STATUS} -eq 0 ]] && grep -q -E '^compose .* down --volumes ' "${FAKE_DOCKER_LOG}"; then
    _pass "idle_stack_without_resources_is_removed"
else
    _fail "idle_stack_without_resources_is_removed" "exit ${STATUS}: ${OUTPUT: -300}"
fi
# each query alone: the list of the other query is empty and successful, so a
# resource that only one of the two queries finds is still checked
for via in label name; do
    export FAKE_VIA="${via}"
    for kind in volumes networks; do
        for state in unlabelled foreign mixed fail; do
            if [[ "${kind}" == volumes ]]; then _idle "${state}" own; else _idle own "${state}"; fi
            if [[ ${STATUS} -ne 0 ]] && ! grep -q -E '^compose .* down ' "${FAKE_DOCKER_LOG}" \
                && [[ "${OUTPUT}" == *"could not be listed"* || "${OUTPUT}" == *"another owner"* ]]; then
                _pass "idle_stack_with_a_${state}_${kind%s}_found_by_the_${via}_query_only_keeps_everything"
            else
                _fail "idle_stack_with_a_${state}_${kind%s}_found_by_the_${via}_query_only_keeps_everything" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
            fi
        done
    done
done
# a resource of another project whose name only contains this project's name does not block
unset FAKE_VIA
for kind in volumes networks; do
    if [[ "${kind}" == volumes ]]; then _idle unrelated own; else _idle own unrelated; fi
    if [[ ${STATUS} -eq 0 ]] && grep -q -E '^compose .* down --volumes ' "${FAKE_DOCKER_LOG}"; then
        _pass "an_unrelated_${kind%s}_with_the_project_name_inside_its_name_does_not_block"
    else
        _fail "an_unrelated_${kind%s}_with_the_project_name_inside_its_name_does_not_block" "exit ${STATUS}: ${OUTPUT: -300}"
    fi
done
# the same cases against a copy of the helper without the resource check: it
# removes the stack with a foreign volume, so the cases above can fail
mkdir -p "${WORK}/mutant/tests"
sed 's/^    stack_resources_owned .*$/    true/' "${ROOT}/tests/stack.sh" > "${WORK}/mutant/tests/stack.sh"
_idle foreign own "${WORK}/mutant"
if [[ ${STATUS} -eq 0 ]] && grep -q -E '^compose .* down --volumes ' "${FAKE_DOCKER_LOG}"; then
    _pass "negative_copy_without_the_resource_check_removes_a_foreign_volume"
else
    _fail "negative_copy_without_the_resource_check_removes_a_foreign_volume" "exit ${STATUS}: ${OUTPUT: -300}"
fi

# a copy of the helper without the name query removes a stack whose foreign
# volume only the name query finds, so the cases of that query can fail
mkdir -p "${WORK}/mutant-label/tests"
sed 's/ "name=${COMPOSE_PROJECT_NAME}_"; do/; do/' "${ROOT}/tests/stack.sh" > "${WORK}/mutant-label/tests/stack.sh"
export FAKE_VIA=name
_idle foreign own "${WORK}/mutant-label"
unset FAKE_VIA
if [[ ${STATUS} -eq 0 ]] && grep -q -E '^compose .* down --volumes ' "${FAKE_DOCKER_LOG}"; then
    _pass "negative_copy_without_the_name_query_removes_a_volume_that_only_the_name_query_finds"
else
    _fail "negative_copy_without_the_name_query_removes_a_volume_that_only_the_name_query_finds" "exit ${STATUS}: ${OUTPUT: -300}"
fi

# without E2E_LOCK_DIR the lock lives in the build directory of the checkout,
# which git ignores; a copy of the helper stands for the checkout
mkdir -p "${WORK}/lockroot/tests"
cp "${ROOT}/tests/stack.sh" "${WORK}/lockroot/tests/stack.sh"
env -u E2E_LOCK_DIR bash -c 'source "$1/tests/stack.sh"; stack_use "$2"' _ "${WORK}/lockroot" "${STACK}" > /dev/null 2>&1
if [[ -f "${WORK}/lockroot/build/e2e-${STACK}.lock" ]] && grep -q -x 'build/' "${ROOT}/.gitignore"; then
    _pass "lock_lives_in_the_ignored_build_directory_of_the_checkout"
else
    _fail "lock_lives_in_the_ignored_build_directory_of_the_checkout" "$(ls -R "${WORK}/lockroot" 2>&1); $(grep -n build "${ROOT}/.gitignore" 2>&1)"
fi

# an interrupt: `timeout --preserve-status -s TERM` ends the wrapper while its
# build or its contract runs; the signal waits for that child, then the images
# are removed under the lock, and the status stays the one of the signal
printf '#!/usr/bin/env bash\nsleep 1\n' > "${WORK}/contracts/slow.sh"
_interrupt() {
    # $1 contract, $2 seconds of the build, $3 FAKE_RM, $4 FAKE_LS, $5 root of images.sh, $6 timeout in seconds
    rm -rf "${WORK}/state"
    mkdir "${WORK}/state"
    : > "${FAKE_DOCKER_LOG}"
    OUTPUT=$(FAKE_PS=own FAKE_STATE="${WORK}/state" FAKE_BUILD_SLEEP="$2" FAKE_RM="${3:-}" FAKE_LS="${4:-}" \
        timeout --preserve-status -s TERM "${6:-0.5}" bash "${5:-${ROOT}}/tests/images.sh" run "$1" "${IMAGE_NAMES[@]}" 2>&1)
    STATUS=$?
    LEFT=$(ls -A "${WORK}/state")
}
_interrupt ok 1
if [[ ${STATUS} -eq 143 && -z "${LEFT}" ]]; then
    _pass "images_run_interrupted_during_the_build_removes_the_images_and_keeps_the_signal_status"
else
    _fail "images_run_interrupted_during_the_build_removes_the_images_and_keeps_the_signal_status" "exit ${STATUS}, left «${LEFT}»: ${OUTPUT: -300}"
fi
_interrupt slow ""
if [[ ${STATUS} -eq 143 && -z "${LEFT}" ]]; then
    _pass "images_run_interrupted_during_the_contract_removes_the_images_and_keeps_the_signal_status"
else
    _fail "images_run_interrupted_during_the_contract_removes_the_images_and_keeps_the_signal_status" "exit ${STATUS}, left «${LEFT}»: ${OUTPUT: -300}"
fi
_interrupt slow "" fail
if [[ ${STATUS} -eq 143 && -n "${LEFT}" && "${OUTPUT}" == *"could not be removed"* ]]; then
    _pass "images_run_interrupted_with_a_failing_removal_reports_it_and_keeps_the_signal_status"
else
    _fail "images_run_interrupted_with_a_failing_removal_reports_it_and_keeps_the_signal_status" "exit ${STATUS}, left «${LEFT}»: ${OUTPUT: -300}"
fi
_interrupt slow "" "" fail
if [[ ${STATUS} -eq 143 && "${OUTPUT}" == *"could not be looked up"* ]]; then
    _pass "images_run_interrupted_with_a_failing_lookup_reports_it_and_keeps_the_signal_status"
else
    _fail "images_run_interrupted_with_a_failing_lookup_reports_it_and_keeps_the_signal_status" "exit ${STATUS}: ${OUTPUT: -300}"
fi
_interrupt ok "" "" "" "${ROOT}" 20
if [[ ${STATUS} -eq 0 && -z "${LEFT}" ]]; then
    _pass "images_run_leaves_no_image_after_a_green_run"
else
    _fail "images_run_leaves_no_image_after_a_green_run" "exit ${STATUS}, left «${LEFT}»: ${OUTPUT: -300}"
fi
_interrupt red "" "" "" "${ROOT}" 20
if [[ ${STATUS} -eq 7 && -z "${LEFT}" ]]; then
    _pass "images_run_leaves_no_image_after_a_red_run"
else
    _fail "images_run_leaves_no_image_after_a_red_run" "exit ${STATUS}, left «${LEFT}»: ${OUTPUT: -300}"
fi
# a copy of the wrapper without the traps leaves the images behind on an interrupt
mkdir -p "${WORK}/notrap/tests"
cp "${ROOT}/tests/stack.sh" "${WORK}/notrap/tests/stack.sh"
sed '/^        trap /d' "${ROOT}/tests/images.sh" > "${WORK}/notrap/tests/images.sh"
_interrupt slow "" "" "" "${WORK}/notrap"
if [[ -n "${LEFT}" ]]; then
    _pass "negative_copy_without_the_traps_leaves_the_images_after_an_interrupt"
else
    _fail "negative_copy_without_the_traps_leaves_the_images_after_an_interrupt" "exit ${STATUS}, nothing left"
fi

# the lock of a stack is held: no runner of that stack touches it
mkdir -p "${E2E_LOCK_DIR}"
exec 8> "${E2E_LOCK_DIR}/e2e-${STACK}.lock"
flock -n 8
for runner in "${RUNNERS[@]}"; do
    _runner own "${runner}"
    if [[ ${STATUS} -ne 0 ]] && [[ ! -s "${FAKE_DOCKER_LOG}" ]] && [[ "${OUTPUT}" == *"another command of the stack ${STACK}"* ]]; then
        _pass "${runner%.sh}_changes_nothing_while_the_lock_is_held"
    else
        _fail "${runner%.sh}_changes_nothing_while_the_lock_is_held" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
    fi
done
_images ok
if [[ ${STATUS} -ne 0 ]] && [[ ! -s "${FAKE_DOCKER_LOG}" ]] && [[ "${OUTPUT}" == *"another command of the stack ${STACK}"* ]]; then
    _pass "images_run_changes_nothing_while_the_lock_is_held"
else
    _fail "images_run_changes_nothing_while_the_lock_is_held" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi
exec 8>&-

echo ""
echo "==> Ownership contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
