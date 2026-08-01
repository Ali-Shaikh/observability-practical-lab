#!/usr/bin/env bash
# Scaffold smoke: proves the wrapper contract and, above all, that reset
# removes only labelled resources. The decoy assertions are the reason this
# lab is safe to run on someone's own daemon, so they are not optional.
set -Eeuo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root_dir}"

run_id="opl-smoke-$$-$(date +%s)"
readonly run_id

fail() {
  printf '\nSMOKE FAIL: %s\n' "$*" >&2
  exit 1
}

step() { printf '\n=== %s\n' "$*"; }

# Track only the decoys this run created, by exact name, so cleanup can never
# reach a resource that belonged to someone else.
created_containers=()
created_networks=()
created_volumes=()

cleanup() {
  local name
  for name in "${created_containers[@]:-}"; do
    if [[ -n "${name}" ]]; then
      docker container rm --force "${name}" >/dev/null 2>&1 || true
    fi
  done
  for name in "${created_networks[@]:-}"; do
    if [[ -n "${name}" ]]; then
      docker network rm "${name}" >/dev/null 2>&1 || true
    fi
  done
  for name in "${created_volumes[@]:-}"; do
    if [[ -n "${name}" ]]; then
      docker volume rm "${name}" >/dev/null 2>&1 || true
    fi
  done
}
trap cleanup EXIT

docker info >/dev/null 2>&1 || fail 'the Docker daemon is not reachable'

step 'version and help'
[[ -n "$(bash ./lab version)" ]] || fail 'lab version printed nothing'
bash ./lab help >/dev/null || fail 'lab help failed'

step 'reserved verbs refuse clearly'
for reserved in check incident incidents resolve; do
  if bash ./lab "${reserved}" >/dev/null 2>&1; then
    fail "reserved verb '${reserved}' should not succeed in this alpha"
  fi
  # Capture before matching: the verb is expected to exit non-zero, and under
  # pipefail a pipeline would inherit that failure however the grep went.
  reserved_output="$(bash ./lab "${reserved}" 2>&1 || true)"
  printf '%s' "${reserved_output}" | grep -q 'reserved' \
    || fail "reserved verb '${reserved}' did not explain itself"
done

step 'unknown verb fails'
if bash ./lab definitely-not-a-verb >/dev/null 2>&1; then
  fail 'an unknown verb should not succeed'
fi

step 'doctor and up'
bash ./lab doctor >/dev/null || fail 'doctor reported blocking problems'
bash ./lab up >/dev/null || fail 'lab up failed'
docker network inspect opl-net >/dev/null 2>&1 || fail 'opl-net was not created'
[[ "$(docker network inspect --format '{{index .Labels "cloudsprocket.lab"}}' opl-net)" == 'observability' ]] \
  || fail 'opl-net is missing the ownership label'

step 'status runs'
bash ./lab status >/dev/null || fail 'lab status failed'

step 'create unlabelled decoys that reset must not touch'
decoy_container="${run_id}-container"
decoy_network="${run_id}-network"
decoy_volume="${run_id}-volume"

docker network create "${decoy_network}" >/dev/null \
  && created_networks+=("${decoy_network}")
docker volume create "${decoy_volume}" >/dev/null \
  && created_volumes+=("${decoy_volume}")
docker run -d --name "${decoy_container}" --network "${decoy_network}" \
  alpine:3 sleep 600 >/dev/null \
  && created_containers+=("${decoy_container}")

step 'reset'
bash ./lab reset >/dev/null || fail 'lab reset failed'

step 'the decoys survived'
docker container inspect "${decoy_container}" >/dev/null 2>&1 \
  || fail 'reset removed an unlabelled container'
[[ "$(docker container inspect --format '{{.State.Running}}' "${decoy_container}")" == 'true' ]] \
  || fail 'reset stopped an unlabelled container'
docker network inspect "${decoy_network}" >/dev/null 2>&1 \
  || fail 'reset removed an unlabelled network'
docker volume inspect "${decoy_volume}" >/dev/null 2>&1 \
  || fail 'reset removed an unlabelled volume'

step 'reset rebuilt the labelled baseline'
docker network inspect opl-net >/dev/null 2>&1 || fail 'reset did not recreate opl-net'

printf '\nObservability Practical Lab smoke test passed (scaffold + decoy safety).\n'
