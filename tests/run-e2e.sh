#!/usr/bin/env bash
# Run the LAM e2e test suite: both images of this project in front of a real
# OpenLDAP server, on fresh volumes and on the volumes of an existing
# installation, without and with variables set.
# Usage: bash tests/run-e2e.sh [pytest-args...]
set -euo pipefail

cd "$(dirname "$0")/.."
# the stack belongs to the checkout (tests/stack.sh)
source tests/stack.sh
stack_use lam-e2e
COMPOSE=(docker compose -f tests/e2e/docker-compose.yml)

stack_down || exit 1
# the stack is removed at the end, also when the run failed; a removal that
# fails fails a successful run
trap stack_exit EXIT

echo "==> Building test stack..."
"${COMPOSE[@]}" build --quiet

# the seed and the test client run as the user and group that the image under
# test runs as, so they reach the volumes it owns without being root; the ids
# come from /etc/passwd of a container read and removed by the id that
# docker create printed
run_user=$(docker image inspect --format '{{.Config.User}}' "${E2E_IMAGE_PHP_FPM}") || exit 1
container=$(docker create --label "claude.machine-run=${PACTA_LOCK_HOLDER_MACHINE:-}" --label "lam.e2e-owner=${E2E_OWNER}" "${E2E_IMAGE_PHP_FPM}") || exit 1
if [[ ! "${container}" =~ ^[0-9a-f]{64}$ ]]; then
    echo "FAIL  docker create did not print the id of a container: ${container}"
    exit 1
fi
run_ids=$(docker cp "${container}:/etc/passwd" - | tar -xO | awk -F: -v user="${run_user%%:*}" '$1 == user || $3 == user {print $3 ":" $4}') || run_ids=""
if ! docker rm "${container}" > /dev/null; then
    echo "FAIL  the container ${container} could not be removed"
    exit 1
fi
if [[ ! "${run_ids}" =~ ^[0-9]+:[0-9]+$ || "${run_ids%%:*}" == 0 ]]; then
    echo "FAIL  the unprivileged user «${run_user}» of ${E2E_IMAGE_PHP_FPM} could not be read from its /etc/passwd"
    exit 1
fi
export E2E_USER="${run_ids}"

echo "==> Starting services..."
"${COMPOSE[@]}" up -d --remove-orphans openldap lam lam-proxy unconfigured unconfigured-proxy upgrade upgrade-proxy reconfigure reconfigure-proxy

echo "==> Writing the volumes of an existing installation..."
"${COMPOSE[@]}" run --rm --no-deps upgrade-seed
"${COMPOSE[@]}" run --rm --no-deps reconfigure-seed

echo "==> Running tests..."
EXIT=0
"${COMPOSE[@]}" run --rm test-runner "$@" || EXIT=$?

echo "==> Health check command of the php-fpm image..."
if "${COMPOSE[@]}" exec -T lam /usr/bin/php -r "exit(@fsockopen('127.0.0.1', 9000) ? 0 : 1);"; then
    echo "  PASS  healthcheck_command"
else
    echo "  FAIL  healthcheck_command"
    EXIT=1
fi

if [[ $EXIT -ne 0 ]]; then
    echo "==> Collecting logs on failure..."
    "${COMPOSE[@]}" logs 2>&1 | tail -200
fi

exit $EXIT
