#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TEMP_DIR=$(mktemp -d)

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

"$ROOT_DIR/scripts/setup.sh"

network_members() {
  docker network inspect --format '{{range .Containers}}{{println .Name}}{{end}}' "$1" |
    sed '/^$/d' |
    sort |
    paste -sd ',' -
}

{
  printf 'lab containers: %s\n' "$(docker ps -a --filter label=edu.docker-network-lab=true --format '{{.Names}}' | sort | paste -sd ',' -)"
  printf 'lab networks: %s\n' "$(docker network ls --filter label=edu.docker-network-lab=true --format '{{.Name}}' | sort | paste -sd ',' -)"
  printf 'lab_front driver: %s\n' "$(docker network inspect --format '{{.Driver}}' lab_front)"
  printf 'lab_front members: %s\n' "$(network_members lab_front)"
  printf 'lab_back driver: %s\n' "$(docker network inspect --format '{{.Driver}}' lab_back)"
  printf 'lab_back members: %s\n' "$(network_members lab_back)"
  for container in back-client back-server front-client gateway; do
    printf '%s state: %s\n' "$container" "$(docker inspect --format '{{.State.Status}}' "$container")"
  done
} >"$TEMP_DIR/actual"

cat >"$TEMP_DIR/expected" <<'EOF'
lab containers: back-client,back-server,front-client,gateway
lab networks: lab_back,lab_front
lab_front driver: bridge
lab_front members: front-client,gateway
lab_back driver: bridge
lab_back members: back-client,back-server,gateway
back-client state: running
back-server state: running
front-client state: running
gateway state: running
EOF

if ! diff -u "$TEMP_DIR/expected" "$TEMP_DIR/actual"; then
  fail "the Docker lab topology differs from the expected structure"
fi

printf 'ok - Docker lab topology is correct and all containers are running\n'

ping_status() {
  container=$1
  target=$2
  if ! docker exec "$container" sh -c 'command -v ping >/dev/null 2>&1'; then
    printf 'tool-missing'
  elif docker exec "$container" ping -c 1 -W 1 "$target" >/dev/null 2>&1; then
    printf 'reachable'
  else
    printf 'blocked'
  fi
}

http_status() {
  container=$1
  target=$2
  attempts=${3:-1}
  if ! docker exec "$container" sh -c 'command -v curl >/dev/null 2>&1'; then
    printf 'tool-missing'
    return
  fi
  attempt=1
  while [ "$attempt" -le "$attempts" ]; do
    if docker exec "$container" curl --silent --show-error --fail \
      --connect-timeout 2 --max-time 2 "$target" >/dev/null 2>&1; then
      printf 'reachable'
      return
    fi
    attempt=$((attempt + 1))
    [ "$attempt" -gt "$attempts" ] || sleep 1
  done
  printf 'blocked'
}

back_server_ip=$(docker container inspect --format '{{(index .NetworkSettings.Networks "lab_back").IPAddress}}' back-server)

{
  printf 'front-client -> gateway: %s\n' "$(ping_status front-client gateway)"
  printf 'back-client -> back-server: %s\n' "$(http_status back-client http://back-server 5)"
  printf 'front-client -> back-server by name: %s\n' "$(http_status front-client http://back-server 1)"
  printf 'front-client -> back-server by IP: %s\n' "$(http_status front-client "http://$back_server_ip" 1)"
} >"$TEMP_DIR/connectivity-actual"

cat >"$TEMP_DIR/connectivity-expected" <<'EOF'
front-client -> gateway: reachable
back-client -> back-server: reachable
front-client -> back-server by name: blocked
front-client -> back-server by IP: blocked
EOF

if ! diff -u "$TEMP_DIR/connectivity-expected" "$TEMP_DIR/connectivity-actual"; then
  fail "same-network communication or cross-network isolation differs from the expected behavior"
fi

printf 'ok - same-network communication works and direct cross-network access is blocked\n'

gateway_forwarder_status() {
  command_line=$(docker exec gateway sh -c "tr '\\000' ' ' </proc/1/cmdline" 2>/dev/null |
    tr -s ' ' |
    sed 's/^ //; s/ $//')
  case "$command_line" in
    *socat*TCP-LISTEN:8080*TCP:back-server:80*)
      printf 'socat TCP-LISTEN:8080 -> back-server:80'
      ;;
    *)
      printf 'not-configured (%s)' "$command_line"
      ;;
  esac
}

forwarded_body() {
  if ! docker exec front-client sh -c 'command -v curl >/dev/null 2>&1'; then
    printf 'tool-missing'
    return
  fi
  attempt=1
  last_body='unavailable'
  while [ "$attempt" -le 5 ]; do
    if body=$(docker exec front-client curl --silent --show-error --fail \
      --connect-timeout 2 --max-time 2 http://gateway:8080 2>/dev/null); then
      last_body=$(printf '%s' "$body" | tr -d '\r\n')
      if [ "$last_body" = 'BACK_SERVER_OK' ]; then
        printf '%s' "$last_body"
        return
      fi
    fi
    attempt=$((attempt + 1))
    [ "$attempt" -gt 5 ] || sleep 1
  done
  printf '%s' "$last_body"
}

{
  printf 'gateway forwarder: %s\n' "$(gateway_forwarder_status)"
  printf 'front-client -> gateway:8080 body: %s\n' "$(forwarded_body)"
  printf 'front-client -> back-server by IP after forwarding: %s\n' \
    "$(http_status front-client "http://$back_server_ip" 1)"
} >"$TEMP_DIR/forwarding-actual"

cat >"$TEMP_DIR/forwarding-expected" <<'EOF'
gateway forwarder: socat TCP-LISTEN:8080 -> back-server:80
front-client -> gateway:8080 body: BACK_SERVER_OK
front-client -> back-server by IP after forwarding: blocked
EOF

if ! diff -u "$TEMP_DIR/forwarding-expected" "$TEMP_DIR/forwarding-actual"; then
  fail "explicit gateway forwarding differs from the expected behavior"
fi

printf 'ok - gateway explicitly forwards to the isolated back-server\n'
