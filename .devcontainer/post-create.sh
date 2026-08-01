#!/usr/bin/env bash
# Runs once when the Codespace or dev container is created. Docker-in-Docker
# takes a moment to come up, so wait for it before reporting on the lab.
set -Eeuo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root_dir}"

chmod +x lab tests/*.sh 2>/dev/null || true

printf 'Waiting for the Docker daemon...\n'
for _ in $(seq 1 30); do
  if docker info >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

if ! docker info >/dev/null 2>&1; then
  printf 'The Docker daemon did not come up in time. Run ./lab doctor once it does.\n'
  exit 0
fi

./lab doctor || true

cat <<'EOF'

Observability Practical Lab is ready.

  ./lab up       prepare the labelled workspace
  ./lab status   see what exists
  ./lab help     the full command list

EOF
