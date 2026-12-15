#!/usr/bin/env bash
# Elimina los contenedores de esta ejecución (por etiqueta). Nunca falla: se usa en pasos if: always().
set -uo pipefail

LABEL="plantilla.servicios-efimeros=${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}${NAME_SUFFIX:+-$NAME_SUFFIX}"
ids="$(docker ps -aq --filter "label=$LABEL" 2>/dev/null || true)"
if [ -n "$ids" ]; then
  # shellcheck disable=SC2086
  docker rm -fv $ids >/dev/null 2>&1 || true
fi
echo "Servicios efímeros eliminados (${LABEL})"
exit 0
