#!/bin/sh

set -eu

LABEL_KEY="edu.docker-network-lab"
LABEL_VALUE="true"
CONTAINERS="front-client gateway back-server back-client"
NETWORKS="lab_front lab_back"

container_is_owned() {
  [ "$(docker container inspect --format "{{ index .Config.Labels \"$LABEL_KEY\" }}" "$1" 2>/dev/null || true)" = "$LABEL_VALUE" ]
}

network_is_owned() {
  [ "$(docker network inspect --format "{{ index .Labels \"$LABEL_KEY\" }}" "$1" 2>/dev/null || true)" = "$LABEL_VALUE" ]
}

for container in $CONTAINERS; do
  if docker container inspect "$container" >/dev/null 2>&1; then
    if container_is_owned "$container"; then
      docker container rm --force "$container" >/dev/null
    else
      printf 'Skipping unowned container with reserved name: %s\n' "$container" >&2
    fi
  fi
done

for network in $NETWORKS; do
  if docker network inspect "$network" >/dev/null 2>&1; then
    if network_is_owned "$network"; then
      docker network rm "$network" >/dev/null
    else
      printf 'Skipping unowned network with reserved name: %s\n' "$network" >&2
    fi
  fi
done

printf 'Docker network lab resources removed.\n'
