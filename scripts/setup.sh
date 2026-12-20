#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
LABEL_KEY="edu.docker-network-lab"
LABEL_VALUE="true"
LABEL="$LABEL_KEY=$LABEL_VALUE"
CONTAINERS="front-client gateway back-server back-client"
NETWORKS="lab_front lab_back"
SETUP_COMPLETE=false
MUTATION_STARTED=false

container_label() {
  docker container inspect --format "{{ index .Config.Labels \"$LABEL_KEY\" }}" "$1" 2>/dev/null || true
}

network_label() {
  docker network inspect --format "{{ index .Labels \"$LABEL_KEY\" }}" "$1" 2>/dev/null || true
}

rollback_on_failure() {
  status=$?
  trap - EXIT INT TERM
  if [ "$status" -ne 0 ] && [ "$SETUP_COMPLETE" != true ] && [ "$MUTATION_STARTED" = true ]; then
    printf 'Setup failed; rolling back resources created by this lab.\n' >&2
    "$ROOT_DIR/scripts/cleanup.sh" >/dev/null 2>&1 || true
  fi
  exit "$status"
}
trap rollback_on_failure EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

command -v docker >/dev/null 2>&1 || {
  printf 'Docker is required but was not found.\n' >&2
  exit 1
}
docker info >/dev/null 2>&1 || {
  printf 'Docker is installed, but its daemon is not available.\n' >&2
  exit 1
}

for container in $CONTAINERS; do
  if docker container inspect "$container" >/dev/null 2>&1 &&
    [ "$(container_label "$container")" != "$LABEL_VALUE" ]; then
    printf 'Refusing to replace unowned container with reserved name: %s\n' "$container" >&2
    exit 1
  fi
done

for network in $NETWORKS; do
  if docker network inspect "$network" >/dev/null 2>&1 &&
    [ "$(network_label "$network")" != "$LABEL_VALUE" ]; then
    printf 'Refusing to replace unowned network with reserved name: %s\n' "$network" >&2
    exit 1
  fi
done

docker build --tag docker-network-lab-client:local "$ROOT_DIR/client"
docker build --tag docker-network-lab-gateway:local "$ROOT_DIR/gateway"
docker build --tag docker-network-lab-server:local "$ROOT_DIR/server"

MUTATION_STARTED=true
"$ROOT_DIR/scripts/cleanup.sh" >/dev/null

docker network create --driver bridge --label "$LABEL" lab_front >/dev/null
docker network create --driver bridge --label "$LABEL" lab_back >/dev/null

docker run --detach --name front-client --label "$LABEL" --network lab_front \
  docker-network-lab-client:local >/dev/null
docker create --name gateway --label "$LABEL" --network lab_front \
  docker-network-lab-gateway:local >/dev/null
docker network connect lab_back gateway
docker run --detach --name back-server --label "$LABEL" --network lab_back \
  docker-network-lab-server:local >/dev/null
docker run --detach --name back-client --label "$LABEL" --network lab_back \
  docker-network-lab-client:local >/dev/null

docker start gateway >/dev/null

SETUP_COMPLETE=true
printf 'Docker network lab is running.\n'
