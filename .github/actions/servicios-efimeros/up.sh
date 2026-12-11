#!/usr/bin/env bash
# Levanta Postgres, Valkey/Redis y servicios opcionales; exporta la conexión a $GITHUB_ENV.
set -euo pipefail

SUFFIX="${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}${NAME_SUFFIX:+-$NAME_SUFFIX}"
LABEL="plantilla.servicios-efimeros=${SUFFIX}"
DEADLINE_S="${WAIT_TIMEOUT:-60}"

if [ -f /.dockerenv ]; then
  # Runner dentro de contenedor (DooD): los servicios comparten su red y los puertos son los nativos.
  DOOD=1
  HOST_NAME="$(hostname)"
else
  DOOD=0
fi
# 127.0.0.1 y no localhost: Node 18+ resuelve localhost a ::1 y los servicios solo escuchan en IPv4.
HOST=127.0.0.1

export_env() { echo "$1=$2" >> "$GITHUB_ENV"; }

# start <nombre> <puerto-contenedor> <args docker...> -- <imagen y args>; deja el puerto efectivo en $PORT
start() {
  local name="$1" cport="$2"; shift 2
  if [ "$DOOD" = 1 ]; then
    # En DooD todos los servicios comparten la red del runner y usan el puerto nativo: dos usos en el mismo job chocan.
    if docker ps -q --filter "name=^${name}$" | grep -q . || (exec 3<>"/dev/tcp/127.0.0.1/${cport}") 2>/dev/null; then
      echo "::error::El puerto ${cport} (${name}) ya está en uso en la red del runner: hay otro servicio efímero vivo en este job. En modo DooD (runner en contenedor) cada servicio necesita su puerto nativo; no se pueden levantar dos usos de la acción con el mismo servicio en el mismo job."; exit 1
    fi
  fi
  docker rm -fv "$name" >/dev/null 2>&1 || true
  if [ "$DOOD" = 1 ]; then
    docker run -d --name "$name" --label "$LABEL" --network "container:${HOST_NAME}" "$@" >/dev/null || { echo "::error::No se pudo arrancar $name (imagen inexistente o inaccesible, o puerto ocupado)"; exit 1; }
    PORT="$cport"
  else
    docker run -d --name "$name" --label "$LABEL" -p "127.0.0.1::${cport}" "$@" >/dev/null || { echo "::error::No se pudo arrancar $name (imagen inexistente o inaccesible)"; exit 1; }
    PORT="$(docker port "$name" "${cport}/tcp" | head -1 | sed 's/.*://')"
    if [ -z "$PORT" ]; then echo "::error::No se pudo leer el puerto publicado de $name"; docker logs "$name" 2>&1 | tail -20; exit 1; fi
  fi
}

# wait_for <nombre> <comando sh dentro del contenedor>
wait_for() {
  local name="$1" cmd="$2" end=$(( SECONDS + DEADLINE_S ))
  until timeout 10 docker exec "$name" sh -c "$cmd" >/dev/null 2>&1; do
    if ! docker ps -q --filter "name=^${name}$" | grep -q .; then
      echo "::error::El contenedor $name terminó antes de estar listo"; docker logs "$name" 2>&1 | tail -30; exit 1
    fi
    if [ "$SECONDS" -ge "$end" ]; then
      echo "::error::$name no estuvo listo en ${DEADLINE_S}s"; docker logs "$name" 2>&1 | tail -30; exit 1
    fi
    sleep 1
  done
}

if [ -n "${PG_IMAGE:-}" ]; then
  PG_NAME="postgres-${SUFFIX}"
  PGPASS="${PG_PASSWORD:-}"
  if [ -z "$PGPASS" ]; then PGPASS="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"; fi
  echo "::add-mask::${PGPASS}"
  args=(-e "POSTGRES_USER=${PG_USER}" -e "POSTGRES_PASSWORD=${PGPASS}" -e "POSTGRES_DB=${PG_DB}")
  if [ -n "${PG_SHM:-}" ]; then args+=(--shm-size "$PG_SHM"); fi
  read -r -a pg_extra <<< "${PG_ARGS:-}"
  start "$PG_NAME" 5432 "${args[@]}" "$PG_IMAGE" "${pg_extra[@]}"
  # -h 127.0.0.1: por TCP solo responde el servidor definitivo, no el temporal de initdb (que usa socket).
  wait_for "$PG_NAME" "pg_isready -h 127.0.0.1 -U '${PG_USER}' -d '${PG_DB}'"
  if [ -n "${PG_INIT_SQL:-}" ]; then
    sql="${WORKDIR:-.}/${PG_INIT_SQL}"
    if [ ! -f "$sql" ]; then echo "::error::No existe postgres-init-sql: $sql"; exit 1; fi
    docker exec -i "$PG_NAME" psql --set ON_ERROR_STOP=1 -U "$PG_USER" -d "$PG_DB" < "$sql"
  fi
  export_env PGHOST "$HOST"
  export_env PGPORT "$PORT"
  export_env PGUSER "$PG_USER"
  export_env PGPASSWORD "$PGPASS"
  export_env PGDATABASE "$PG_DB"
  export_env DATABASE_URL "postgresql://${PG_USER}:${PGPASS}@${HOST}:${PORT}/${PG_DB}"
  echo "Postgres listo: ${PG_NAME} en ${HOST}:${PORT}"
fi

if [ -n "${VALKEY_IMAGE:-}" ]; then
  VK_NAME="valkey-${SUFFIX}"
  start "$VK_NAME" 6379 "$VALKEY_IMAGE"
  wait_for "$VK_NAME" 'valkey-cli ping 2>/dev/null || redis-cli ping' 
  export_env REDIS_HOST "$HOST"
  export_env REDIS_PORT "$PORT"
  export_env REDIS_URL "redis://${HOST}:${PORT}"
  echo "Valkey listo: ${VK_NAME} en ${HOST}:${PORT}"
fi

count="$(printf '%s' "${EXTRA_SERVICES:-[]}" | jq 'length')"
for i in $(seq 0 $(( count - 1 ))); do
  svc="$(printf '%s' "$EXTRA_SERVICES" | jq -c ".[$i]")"
  s_name="$(jq -r '.name' <<< "$svc")"
  s_image="$(jq -r '.image' <<< "$svc")"
  s_port="$(jq -r '.port' <<< "$svc")"
  s_wait="$(jq -r '."wait-cmd" // ""' <<< "$svc")"
  s_args="$(jq -r '.args // ""' <<< "$svc")"
  if ! [[ "$s_name" =~ ^[a-z][a-z0-9-]*$ ]] || ! [[ "$s_port" =~ ^[0-9]+$ ]] || [ -z "$s_image" ] || [ "$s_image" = null ]; then
    echo "::error::extra-services[$i] inválido: hacen falta name ([a-z0-9-]), image y port numérico"; exit 1
  fi
  eargs=()
  while IFS= read -r kv; do eargs+=(-e "$kv"); done < <(jq -r '(.env // {}) | to_entries[] | "\(.key)=\(.value)"' <<< "$svc")
  read -r -a s_extra <<< "$s_args"
  start "${s_name}-${SUFFIX}" "$s_port" "${eargs[@]}" "$s_image" "${s_extra[@]}"
  if [ -n "$s_wait" ]; then wait_for "${s_name}-${SUFFIX}" "$s_wait"; fi
  upper="$(printf '%s' "$s_name" | tr 'a-z-' 'A-Z_')"
  export_env "${upper}_HOST" "$HOST"
  export_env "${upper}_PORT" "$PORT"
  echo "Servicio ${s_name} listo en ${HOST}:${PORT}"
done
