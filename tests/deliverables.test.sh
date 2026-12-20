#!/bin/sh

set -u

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TEMP_DIR=$(mktemp -d)
CONTAINERS="front-client gateway back-server back-client"

cleanup() {
  if [ -x "$ROOT_DIR/scripts/cleanup.sh" ]; then
    "$ROOT_DIR/scripts/cleanup.sh" >/dev/null 2>&1 || true
  fi
  rm -rf "$TEMP_DIR"
}
trap cleanup EXIT INT TERM

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

[ -x "$ROOT_DIR/scripts/setup.sh" ] || fail "scripts/setup.sh is missing or not executable"
if ! "$ROOT_DIR/scripts/setup.sh"; then
  fail "scripts/setup.sh could not create the lab"
fi

snapshot_ids() {
  for container in $CONTAINERS; do
    docker container inspect --format '{{.Id}}' "$container" 2>/dev/null || printf 'missing\n'
  done
}

all_running() {
  for container in $CONTAINERS; do
    [ "$(docker container inspect --format '{{.State.Status}}' "$container" 2>/dev/null || true)" = running ] || return 1
  done
}

snapshot_ids >"$TEMP_DIR/ids-before"

verify_status=missing
: >"$TEMP_DIR/verify-output"
if [ -x "$ROOT_DIR/scripts/verify.sh" ]; then
  if "$ROOT_DIR/scripts/verify.sh" >"$TEMP_DIR/verify-output" 2>&1; then
    verify_status=passed
  else
    verify_status=failed
  fi
fi

snapshot_ids >"$TEMP_DIR/ids-after"

verification_result=missing
if [ "$verify_status" != missing ]; then
  ok_count=$(grep -c '^ok - ' "$TEMP_DIR/verify-output" 2>/dev/null || true)
  if [ "$verify_status" = passed ] && [ "$ok_count" -eq 3 ] &&
    grep -Fqx 'ok - Docker lab topology is correct and all containers are running' "$TEMP_DIR/verify-output" &&
    grep -Fqx 'ok - same-network communication works and direct cross-network access is blocked' "$TEMP_DIR/verify-output" &&
    grep -Fqx 'ok - gateway explicitly forwards to the isolated back-server' "$TEMP_DIR/verify-output"; then
    verification_result='3 ok'
  else
    verification_result="$verify_status ($ok_count ok)"
  fi
fi

if diff -q "$TEMP_DIR/ids-before" "$TEMP_DIR/ids-after" >/dev/null 2>&1; then
  ids_unchanged=yes
else
  ids_unchanged=no
fi

if all_running; then
  containers_running=yes
else
  containers_running=no
fi

readme_status=missing
if [ -f "$ROOT_DIR/README.md" ] &&
  grep -Eiq 'objetivo' "$ROOT_DIR/README.md" &&
  grep -Fq 'scripts/setup.sh' "$ROOT_DIR/README.md" &&
  grep -Fq 'scripts/verify.sh' "$ROOT_DIR/README.md" &&
  grep -Fq 'scripts/cleanup.sh' "$ROOT_DIR/README.md" &&
  grep -Eiq 'isolad[ao]s?' "$ROOT_DIR/README.md" &&
  grep -Eiq 'n[aã]o.*roteia.*automaticamente|n[aã]o.*roteamento autom[aá]tico' "$ROOT_DIR/README.md" &&
  grep -Eiq 'socat|encaminhamento expl[ií]cito' "$ROOT_DIR/README.md"; then
  readme_status=ok
fi

architecture_status=missing
if [ -f "$ROOT_DIR/architecture.md" ] &&
  grep -Fq 'lab_front' "$ROOT_DIR/architecture.md" &&
  grep -Fq 'lab_back' "$ROOT_DIR/architecture.md" &&
  grep -Fq 'front-client' "$ROOT_DIR/architecture.md" &&
  grep -Fq 'gateway' "$ROOT_DIR/architecture.md" &&
  grep -Fq 'back-server' "$ROOT_DIR/architecture.md" &&
  grep -Fq 'back-client' "$ROOT_DIR/architecture.md" &&
  grep -Eiq 'front-client.*gateway.*back-server' "$ROOT_DIR/architecture.md"; then
  architecture_status=ok
fi

dockerfiles_status=missing
if [ -f "$ROOT_DIR/client/Dockerfile" ] &&
  [ -f "$ROOT_DIR/gateway/Dockerfile" ] &&
  [ -f "$ROOT_DIR/server/Dockerfile" ]; then
  dockerfiles_status=ok
fi

syntax_status=missing
if [ -f "$ROOT_DIR/scripts/setup.sh" ] &&
  [ -f "$ROOT_DIR/scripts/verify.sh" ] &&
  [ -f "$ROOT_DIR/scripts/cleanup.sh" ] &&
  sh -n "$ROOT_DIR/scripts/setup.sh" "$ROOT_DIR/scripts/verify.sh" "$ROOT_DIR/scripts/cleanup.sh" \
    "$ROOT_DIR/tests/lab.test.sh" "$ROOT_DIR/tests/deliverables.test.sh"; then
  syntax_status=ok
fi

executables_status=missing
if [ -x "$ROOT_DIR/scripts/setup.sh" ] &&
  [ -x "$ROOT_DIR/scripts/verify.sh" ] &&
  [ -x "$ROOT_DIR/scripts/cleanup.sh" ] &&
  [ -x "$ROOT_DIR/tests/lab.test.sh" ] &&
  [ -x "$ROOT_DIR/tests/deliverables.test.sh" ]; then
  executables_status=ok
fi

verify_read_only_status=missing
if [ -f "$ROOT_DIR/scripts/verify.sh" ]; then
  if grep -Eq 'setup\.sh|cleanup\.sh|docker[[:space:]]+(build|run|rm)|docker[[:space:]]+network[[:space:]]+(create|rm)' "$ROOT_DIR/scripts/verify.sh"; then
    verify_read_only_status=no
  else
    verify_read_only_status=yes
  fi
fi

cat >"$TEMP_DIR/actual" <<EOF
verification results: $verification_result
container IDs unchanged: $ids_unchanged
containers still running: $containers_running
README delivery content: $readme_status
architecture diagram: $architecture_status
Dockerfiles present: $dockerfiles_status
shell syntax: $syntax_status
executables: $executables_status
verify is read-only: $verify_read_only_status
EOF

cat >"$TEMP_DIR/expected" <<'EOF'
verification results: 3 ok
container IDs unchanged: yes
containers still running: yes
README delivery content: ok
architecture diagram: ok
Dockerfiles present: ok
shell syntax: ok
executables: ok
verify is read-only: yes
EOF

if ! diff -u "$TEMP_DIR/expected" "$TEMP_DIR/actual"; then
  if [ -s "$TEMP_DIR/verify-output" ]; then
    printf '\nverify output:\n' >&2
    sed 's/^/  /' "$TEMP_DIR/verify-output" >&2
  fi
  fail "the delivery package is incomplete or verification changed the lab"
fi

printf 'ok - delivery package is complete and verification is read-only\n'
