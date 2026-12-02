#!/usr/bin/env bash
# Pipeline contract: `npm test` tests the images the build step of the
# reusable workflow built, and builds none of its own.
#
# No npm script named `test` or `test:*`, no pre or post script of one and no
# script one of them calls with `npm run` builds an image. A second build
# resolves the parent images again; when a parent was published in between, the
# cache misses and the whole image is built a second time.
#
# Usage: tests/pipeline-contract.sh [PROJECT_DIRECTORY]

set -uo pipefail
cd "${1:-$(dirname "$0")/..}" || exit 1

PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

echo "==> Pipeline contract: the tests build no image"

# every test script and every script it reaches, one per line as `name<TAB>command`
if REACHED=$(node -e '
const scripts = require(process.cwd() + "/package.json").scripts || {};
const seen = new Set();
const walk = (name) => {
  if (seen.has(name) || !(name in scripts)) return;
  seen.add(name);
  walk("pre" + name);
  walk("post" + name);
  const calls = /npm(?:\s+--?[\w-]+(?:[ =]\S+)?)*\s+(?:run(?:-script)?\s+([\w:.-]+)|(test|t|start|stop|restart)\b)/g;
  for (const match of scripts[name].matchAll(calls)) walk(match[1] || (match[2] === "t" ? "test" : match[2]));
};
for (const name of Object.keys(scripts)) if (name === "test" || name.startsWith("test:")) walk(name);
for (const name of seen) console.log(name + "\t" + scripts[name]);
' 2>&1); then
    BUILDS=$(echo "${REACHED}" | grep -E 'docker[ -]compose (.* )?(build|up .*--build|run .*--build)|docker (buildx |image )?build|buildx bake' | cut -f1 | tr '\n' ' ')
    if [[ -z "${REACHED}" ]]; then
        _fail "test_reads_built_image" "package.json has no test script"
    elif [[ -n "${BUILDS// /}" ]]; then
        _fail "test_reads_built_image" "the tests build the image in: ${BUILDS}"
    else
        _pass "test_reads_built_image"
    fi
else
    _fail "test_reads_built_image" "package.json cannot be read: ${REACHED}"
fi

echo ""
echo "==> Pipeline contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
