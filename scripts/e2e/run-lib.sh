# shellcheck shell=bash
# Helpers for scripts/e2e/run.sh (issue #431). Sourced, never executed.
# Every e2e_* failure goes through e2e_die (stderr "e2e: <message>", exit 3).

# Print "e2e: <message>" to stderr and exit 3 (environment / preflight /
# backend failure).
e2e_die() {
  echo "e2e: $*" >&2
  exit 3
}

# Succeeds iff we run inside the docker/ dev container: ALLERGY_DEV_CONTAINER=1
# (set by docker/docker-compose.yml) or Docker's marker file exists.
e2e_in_dev_container() {
  [ "${ALLERGY_DEV_CONTAINER:-}" = "1" ] || [ -e "${E2E_DOCKERENV:-/.dockerenv}" ]
}
