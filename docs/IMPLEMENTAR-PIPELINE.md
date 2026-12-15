# Implementar Pipeline CI/CD — Guía de Ejecución

> **Para líderes técnicos:** este documento explica qué hace el pipeline, qué esperar como resultado, y cómo pedirle a una IA que lo implemente. No es necesario leer la guía técnica completa para usar este archivo.
>
> **Para IAs:** las secciones marcadas con 🤖 contienen el prompt listo para ejecutar. Leer todo el documento antes de empezar.
>
> **⚠️ Regla de la org (dic-2026): todo pipeline corre en los runners propios.** Los runners de GitHub (`ubuntu-latest`) consumen una cuota compartida de 3.000 min/mes para **toda** la organización; cuando un proyecto la agota, se caen los CI y los despliegues de todos los demás (pasó el 11-dic-2026). `ubuntu-latest` solo con aprobación de DevOps. Los cambios en `.github/workflows/` los aprueban Camilo, Ivan o Jhonatan Segura. Ver [Caso 5](#caso-5--runners-propios-de-la-organización-obligatorio).

---

## ¿Qué hace el pipeline?

Cada vez que se abre un Pull Request, el pipeline ejecuta automáticamente tres análisis y publica los resultados directamente en la pestaña **Summary** del PR:

| Análisis | Herramienta | Qué revisa | ¿Bloquea el merge? |
|---|---|---|---|
| Unit Tests | pytest + JUnit | Tests pasando / fallando | Sí, si `has-tests: true` |
| Calidad de código | SonarQube | Cobertura ≥ 80%, bugs, vulnerabilidades, duplicaciones | Sí, si Quality Gate falla |
| Vulnerabilidades en dependencias | Trivy | CVEs CRITICAL/HIGH/MEDIUM con fix disponible | No — solo informativo |

El resultado visible en el PR se ve así:

```
🔍 SonarQube — ✅ PASSED

| Métrica          | Valor  | Umbral     |
|------------------|--------|------------|
| Quality Gate     | ✅ PASSED | —        |
| Coverage         | 87.3%  | ≥ 80%     |
| Duplicaciones    | 1.2%   | ≤ 3%      |
| Bugs             | 0      | 0 críticos |
| Vulnerabilidades | 0      | 0 críticas |
| Code Smells      | 4      | —          |

🛡️ SCA — Trivy — ✅ Sin vulnerabilidades CRITICAL/HIGH
```

---

## Prerequisitos — verificar antes de empezar

Estas configuraciones ya existen en la organización `trycore-co`. Solo confirmar que el repo está dentro de la org:

- [x] `SONAR_TOKEN` — secret de organización (no configurar por repo)
- [x] `SONAR_HOST_URL` — variable de organización (no configurar por repo)
- [x] Reusable workflow Python en `trycore-co/.github` (`reusable-pr-check-python.yml`)
- [x] Reusable workflow Node/React en `trycore-co/.github` (`reusable-pr-check-node.yml`)

Si el repo es de una org diferente a `trycore-co`, ver §16.1 de la [Guía de Buenas Prácticas](BUENAS-PRACTICAS-PIPELINE.md) para configurar los secrets antes de continuar.

---

## Caso 1 — Repo nuevo sin pipeline existente

**Para el líder:** pide esto cuando el repo no tiene ningún archivo en `.github/workflows/`.

**Para la IA 🤖 — copiar y pegar esto en el chat:**

---

Necesito que implementes el pipeline de CI/CD en este repositorio siguiendo los estándares de la organización `trycore-co`.

Antes de generar cualquier archivo, lee la guía oficial completa en:
https://github.com/trycore-co/.github/blob/main/docs/BUENAS-PRACTICAS-PIPELINE.md

**Lo que ya existe y NO debes configurar:**
- `SONAR_TOKEN` ya es secret de organización
- `SONAR_HOST_URL` ya es variable de organización
- El reusable workflow Python ya existe en `trycore-co/.github/.github/workflows/reusable-pr-check-python.yml@main`
- El reusable workflow Node/React ya existe en `trycore-co/.github/.github/workflows/reusable-pr-check-node.yml@main`

**Lo que debes hacer:**
1. Explorar el repo e identificar: qué servicios/directorios existen, si cada uno tiene `tests/unit/` (Python) o `src/**` (Node), y qué versión de lenguaje usan
2. Por cada servicio, crear `.github/workflows/pr-check-<nombre-servicio>.yml` usando el wrapper de §16.4 de la guía
3. Cada archivo debe tener ~25 líneas con esta estructura:

```yaml
name: PR Check — <Nombre Servicio>

on:
  workflow_dispatch:
  pull_request:
    branches:
      - develop
      - main
      - 'release/**'
    paths:
      - '<service-dir>/**'

jobs:
  check:
    uses: trycore-co/.github/.github/workflows/reusable-pr-check-python.yml@main
    permissions:
      checks: write
      contents: read
      security-events: write
      actions: read
    with:
      service-dir: <service-dir>
      sonar-project-key: <service-dir>
      sonar-project-name: <Nombre Legible>
      python-version: '3.11'
      has-tests: true         # false si no existe tests/unit/
      tests-continue-on-error: false
    secrets: inherit
```

4. Después de crear los archivos, hacer commit y push a una rama feature
5. Ejecutar `gh workflow run pr-check-<nombre>.yml --ref <rama>` para cada servicio
6. Confirmar que el resultado sea `in_progress` o `success` — si aparece `startup_failure` en menos de 5 segundos, leer §16.6.1 de la guía antes de continuar

**⚠️ El bloque `permissions:` en el job es obligatorio.** Sin él, GitHub rechaza el workflow con `startup_failure` sin mostrar ningún log de error.

**⚠️ Python con `pyproject.toml` — crear `requirements-dev.txt`.**
El reusable ejecuta `pip install -r <requirements-file>`. Si el proyecto usa `pyproject.toml` (sin `requirements.txt` propio), crear el archivo `backend/requirements-dev.txt` con una sola línea:
```
-e .[dev]
```
Y en el wrapper pasar `requirements-file: requirements-dev.txt`. Sin este archivo el pipeline falla con `FileNotFoundError`.

**⚠️ Python — los tests deben estar en `tests/unit/`.**
El reusable ejecuta `pytest tests/unit/` de forma fija. Si los tests están en `tests/` directamente, moverlos a `tests/unit/` y actualizar `testpaths` en `pyproject.toml`:
```toml
[tool.pytest.ini_options]
testpaths = ["tests/unit"]
```
Sin esta estructura el reusable reporta 0 tests sin error visible.

---

## Caso 2 — Repo con pipeline inline existente (migración)

**Para el líder:** pide esto cuando el repo ya tiene archivos `.github/workflows/pr-check-*.yml` con 100–200 líneas cada uno. El objetivo es reducirlos a ~25 líneas sin perder ningún informe ni funcionalidad.

**Para la IA 🤖 — copiar y pegar esto en el chat:**

---

Necesito que migres los workflows de CI/CD de este repositorio al estándar de reusable workflows de la organización `trycore-co`.

Antes de tocar cualquier archivo, lee la guía oficial en:
https://github.com/trycore-co/.github/blob/main/docs/BUENAS-PRACTICAS-PIPELINE.md

Lee específicamente **§16.7** (Migración de repo existente) y **§16.6.1** (startup_failure).

**Lo que ya existe y NO debes configurar:**
- `SONAR_TOKEN` ya es secret de organización
- `SONAR_HOST_URL` ya es variable de organización
- El reusable workflow Python ya existe en `trycore-co/.github/.github/workflows/reusable-pr-check-python.yml@main`
- El reusable workflow Node/React ya existe en `trycore-co/.github/.github/workflows/reusable-pr-check-node.yml@main`

**Lo que debes hacer:**

**Paso 1 — Inventariar** (§16.7.1): leer cada `.github/workflows/pr-check-*.yml` existente y extraer estos valores por servicio:

| Parámetro | Dónde mirarlo |
|---|---|
| `service-dir` | `working-directory:` en los steps `run:` |
| `sonar-project-key` | `-Dsonar.projectKey=` o `sonar-project.properties` |
| `sonar-project-name` | `-Dsonar.projectName=` |
| `python-version` | `python-version:` en setup-python |
| `has-tests` | ¿Hay un step de pytest? |
| `tests-continue-on-error` | ¿El step de pytest tiene `continue-on-error: true`? |

**Paso 2 — Reemplazar** cada archivo por el wrapper de §16.4, conservando exactamente los mismos parámetros del inventario. El archivo debe quedar con ~25 líneas.

**Paso 3 — Verificar** que cada wrapper incluye el bloque `permissions:` en el job. Es **obligatorio** — sin él GitHub falla con `startup_failure` sin logs (§16.6.1).

**Paso 4 — Validar**: commit, push a rama feature, ejecutar `gh workflow run` para cada servicio migrado. Confirmar que el resultado es `in_progress` o `success`, nunca `startup_failure` en menos de 5 segundos.

**Paso 5 — Limpieza**: si `SONAR_TOKEN` existía como secret a nivel de repo, eliminarlo después de confirmar que el de organización funciona.

**No cambiar lógica ni agregar features** — solo reemplazar el contenido inline por el wrapper. Los informes generados (JUnit, SonarQube, Trivy) son idénticos al workflow anterior. Ver §16.7.3 para saber exactamente qué esperar ver en el Summary después de la migración.

---

## Caso 3 — Stack sin reusable existente

**Para el líder:** pide esto cuando el repo usa un stack para el que **no existe todavía** un reusable workflow en `trycore-co/.github`.

> **Reusable workflows disponibles actualmente (junio 2026):**
> - **Python** → `reusable-pr-check-python.yml` → usar **Caso 1**
> - **Node.js / React / Vite / Vitest** → `reusable-pr-check-node.yml` → usar **Caso 1**
> - **Java/Maven / JHipster** → `reusable-pr-check-maven.yml` → usar **Caso 1**
> - **Angular** → `reusable-pr-check-angular.yml` → usar **Caso 1**
> - **Rust** → `reusable-pr-check-rust.yml` → usar **Caso 1** (ver §16.8 de la guía; sin SonarQube)
>
> **Este caso aplica solo para stacks que NO están en la lista anterior** — por ejemplo Go, .NET, Ruby, etc.

**Diferencia con los casos anteriores:** aquí hay que crear el reusable workflow primero en el repo de la org, y luego sí crear el wrapper en el repo del proyecto. Son dos repos distintos.

**Para la IA 🤖 — copiar y pegar esto en el chat:**

---

Necesito implementar el pipeline de CI/CD para este repositorio. El stack es **[indicar el stack — asegurarse primero que no existe ya un reusable en la lista de Caso 3]**.

Antes de generar cualquier archivo, lee la guía oficial completa en:
https://github.com/trycore-co/.github/blob/main/docs/BUENAS-PRACTICAS-PIPELINE.md

**Lo que ya existe y NO debes configurar:**
- `SONAR_TOKEN` ya es secret de organización en `trycore-co`
- `SONAR_HOST_URL` ya es variable de organización en `trycore-co`
- El reusable workflow para Python ya existe — **no lo toques**
- El reusable workflow para Node.js ya existe — **no lo toques**
- El reusable workflow para Java/Maven ya existe — **no lo toques**
- El reusable workflow para Angular ya existe — **no lo toques**

**Lo que debes hacer — en orden:**

**Fase 1 — Crear el reusable workflow en `trycore-co/.github`**

1. Clonar `git@github.com:trycore-co/.github.git`
2. Crear `.github/workflows/reusable-pr-check-<stack>.yml` basándote en el template del stack correspondiente de la guía (§4 Java, §6 React/Vite, §7 Angular) pero adaptado a `workflow_call` con los mismos inputs que tiene `reusable-pr-check-python.yml` (ver §16.3 como referencia de estructura)
3. El reusable workflow debe:
   - Declarar `on: workflow_call:` con inputs para: `service-dir`, `sonar-project-key`, `sonar-project-name`, y los que apliquen al stack
   - Declarar `secrets: SONAR_TOKEN: required: true`
   - Usar `working-directory: ${{ inputs.service-dir }}` en cada step `run:` individualmente — **nunca** en `defaults.run.working-directory` (ver §16.6.1)
   - Incluir los tres bloques de informes: tests, SonarQube summary y Trivy (ver §3 de la guía para los patrones de cada bloque)
4. Commit y push a `main` de `trycore-co/.github`

**Fase 2 — Crear el wrapper en este repo**

5. Crear `.github/workflows/pr-check-<nombre>.yml` con ~25 líneas:

```yaml
name: PR Check — <Nombre>

on:
  workflow_dispatch:
  pull_request:
    branches:
      - develop
      - main
      - 'release/**'
    paths:
      - '<service-dir>/**'    # omitir paths si es repo de un solo servicio

jobs:
  check:
    uses: trycore-co/.github/.github/workflows/reusable-pr-check-<stack>.yml@main
    permissions:
      checks: write
      contents: read
      security-events: write
      actions: read
    with:
      service-dir: <service-dir>
      sonar-project-key: <project-key>
      sonar-project-name: <Nombre Legible>
      # inputs adicionales según el stack
    secrets: inherit
```

**⚠️ El bloque `permissions:` en el job caller es obligatorio** — sin él GitHub falla con `startup_failure` antes de crear cualquier job (§16.6.1).

**⚠️ Regla al escribir el reusable workflow — env vars:** no agregar `env:` con valores específicos de tu proyecto en ningún step del reusable. Todo lo que pongas ahí se inyecta en **todos** los repos de la org que usen ese workflow. Si tu proyecto necesita variables de entorno para los tests, defínelas como GitHub repository variables en el repo del proyecto — no en el reusable. Ver §16.6.2 de la guía.

**⚠️ Regla al escribir el reusable workflow — Quality Gate:** no poner `continue-on-error: true` en el step de Quality Gate dentro del reusable. Ese flag impide que el QG bloquee PRs en **todos** los repos de la org sin excepción — nadie puede contrarrestarlo desde su wrapper. Si un proyecto necesita desbloquear temporalmente el QG, debe ajustar los umbrales en el servidor SonarQube. Ver §16.6.3 de la guía y la tabla de responsabilidades §16.6.4.

**Fase 3 — Documentar**

6. En `trycore-co/.github/docs/BUENAS-PRACTICAS-PIPELINE.md`, agregar:
   - Una subsección en §16.2 mencionando el nuevo archivo en la estructura del repo org
   - Una nueva sección §16.X con el reusable workflow completo del nuevo stack, siguiendo el mismo formato que §16.3
   - Una fila en la tabla de reusable workflows disponibles (si existe)

7. Actualizar la nota al inicio de `BUENAS-PRACTICAS-PIPELINE.md` indicando que el reusable workflow para el nuevo stack ya existe

**Fase 4 — Validar**

8. Ejecutar `gh workflow run pr-check-<nombre>.yml --ref <rama>` desde el repo del proyecto
9. Confirmar que el resultado es `in_progress` o `success` — nunca `startup_failure` en menos de 5 segundos
10. Verificar que los tres bloques de informes aparecen en el Step Summary (ver §16.7.3)

---

## ¿Cuál caso aplica a mi proyecto?

```
¿Qué stack tiene el repo?
│
├── Python / FastAPI / pytest
│     │
│     └── ¿Tiene archivos en .github/workflows/?
│           ├── No  → Caso 1  (repo nuevo Python)
│           └── Sí  → ¿Más de 50 líneas?
│                     ├── Sí → Caso 2  (migración Python)
│                     └── No → Ya usa el wrapper — no hacer nada
│
├── React / Vite / Vitest / Node.js
│     │
│     └── ¿Tiene archivos en .github/workflows/?
│           ├── No  → Caso 1  (repo nuevo Node — uses: reusable-pr-check-node.yml)
│           └── Sí  → ¿Más de 50 líneas?
│                     ├── Sí → Caso 2  (migración Node)
│                     └── No → Ya usa el wrapper — no hacer nada
│
└── Java / Angular / otro
      │
      └── ¿Existe reusable-pr-check-<stack>.yml en trycore-co/.github?
            ├── Sí → Caso 1 o 2 adaptando el uses: al stack correcto
            └── No → Caso 3  (crear reusable nuevo + wrapper)
```

---

## Caso 4 — Crear el job de despliegue en Jenkins

**Para el líder:** una vez que el repo tiene `Jenkinsfile` en la raíz, hacer esto una sola vez en Jenkins para activar el despliegue automático a `develop`.

**Prerequisito:** el `Jenkinsfile` ya debe existir en el repo (si no existe, pedirle a una IA que lo genere siguiendo la [política Jenkins](jenkins-cicd-policy.md)).

### Paso a paso en la UI de Jenkins

1. Entrar a Jenkins (`http://<servidor>:8013` o la URL de la org)
2. Navegar al **folder del proyecto** (ej: `Trycore → AI-hub`)
3. Click en **"New Item"** (esquina superior izquierda)
4. Escribir el nombre del job (ej: `deploy-ia-hub`) y seleccionar **"Pipeline"** → OK
5. En la configuración del job:
   - **Description:** breve descripción del proyecto
   - **Build Triggers:** marcar **"Poll SCM"** y en el campo de cron escribir `H/2 * * * *`
   - **Pipeline → Definition:** seleccionar **"Pipeline script from SCM"**
   - **SCM:** Git
   - **Repository URL:** URL HTTPS del repo de GitHub (ej: `https://github.com/trycore-co/<repo>.git`)
   - **Credentials:** seleccionar la credencial de GitHub (ver §3.2 de la [política Jenkins](jenkins-cicd-policy.md) para el ID)
   - **Branches to build:** `*/develop` (añadir `*/release/*` y `*/main` si aplica)
   - **Script Path:** `Jenkinsfile`
6. Click en **Save**
7. Ir al job recién creado → **"Build with Parameters"** → ejecutar el primer build manualmente para verificar

> ⚠️ **No agregar `triggers { pollSCM }` en el Jenkinsfile** si ya configuraste Poll SCM en la UI — causa builds duplicados. El Jenkinsfile solo debe declarar la lógica de stages, no el trigger.

### Credencial de Google Chat (webhook)

El `Jenkinsfile` de cada proyecto usa una credencial tipo **Secret Text** para enviar notificaciones. Crearla antes del primer build:

**Para la IA 🤖 — si necesitas crear la credencial desde curl:**

La creación de credenciales en Jenkins por API tiene una trampa: el **CSRF token (crumb) es de sesión** — si lo obtienes en un request y lo usas en otro sin compartir las cookies, Jenkins devuelve 403 o 500 sin mensaje útil.

La forma más confiable desde curl:

```bash
# 1. Obtener crumb guardando las cookies en archivo
curl -s -u "admin:PASSWORD"   -c /tmp/jenkins-cookies.txt   "http://<jenkins>/crumbIssuer/api/json"
# Tomar el valor de "crumb" de la respuesta

# 2. Crear la credencial usando LAS MISMAS cookies
curl -s -u "admin:PASSWORD"   -b /tmp/jenkins-cookies.txt   -c /tmp/jenkins-cookies.txt   -H "Jenkins-Crumb: <CRUMB-DEL-PASO-1>"   -X POST "http://<jenkins>/credentials/store/system/domain/_/createCredentials"   --data-urlencode 'json={
    "": "0",
    "credentials": {
      "scope": "GLOBAL",
      "id": "gchat-webhook-<proyecto>",
      "secret": "https://chat.googleapis.com/...",
      "description": "Google Chat webhook <proyecto>",
      "$class": "org.jenkinsci.plugins.plaincredentials.impl.StringCredentialsImpl"
    }
  }'
```

**Alternativa sin curl — Script Console de Groovy** (más confiable, no tiene problemas de CSRF):

1. Jenkins → **Manage Jenkins → Script Console**
2. Ejecutar:

```groovy
import com.cloudbees.plugins.credentials.*
import com.cloudbees.plugins.credentials.domains.*
import org.jenkinsci.plugins.plaincredentials.impl.StringCredentialsImpl
import hudson.util.Secret

def cred = new StringCredentialsImpl(
    CredentialsScope.GLOBAL,
    'gchat-webhook-<proyecto>',
    'Google Chat webhook <proyecto>',
    Secret.fromString('https://chat.googleapis.com/...')
)
SystemCredentialsProvider.getInstance()
    .getStore()
    .addCredentials(Domain.global(), cred)
println "Credencial creada OK"
```

---


---

## Caso 5 — Runners propios de la organización (obligatorio)

**Para el líder:** todos los workflows de la org corren en los runners propios. Los runners de GitHub (`ubuntu-latest`) quedan solo para casos aprobados por DevOps (p. ej. un despliegue que lo necesite), porque consumen la cuota de minutos de toda la org.

| Host | Runners | Etiquetas | Notas |
|---|---|---|---|
| `.104` sandbox2 (Ubuntu) | `sandbox2-1..4` | `self-hosted, Linux, X64, gitworkd, docker, chrome, sandbox2` | El más rápido (CPU y disco). Para builds de imágenes y versiones de Python fuera de 3.11–3.13 usar `sandbox2`. |
| `.99` gitworkd (Arch Linux) | `gitworkd-1..6` | `self-hosted, Linux, X64, gitworkd, docker, chrome` | Más lento (hasta 3x GitHub en suites pesadas). `setup-python` solo tiene 3.11–3.13; no hay `pip` de sistema. |
| `.100` jarvis (respaldo) | `jarvis-dyn-*` (dinámicos) | `self-hosted, Linux, X64` | Solo cuando los dedicados están ocupados. Son contenedores: no sirven para `services:` ni montajes del repo. |

#### Opción A — Reusable workflows de la org

Todos los reusables (Python, Node, Maven, Angular, Rust) ya usan los runners propios **por defecto**: no hay que agregar nada. Para dejarlo explícito:

```yaml
    with:
      runner: self-hosted
```

#### Opción B — Workflow directo (no reusable)

**Para la IA 🤖 — copiar y pegar esto en el chat:**

---

Configura este workflow para los runners propios de la org `trycore-co`:

1. `runs-on: [self-hosted, gitworkd, docker]` en cada job (nunca `ubuntu-latest`). Si el job construye imágenes Docker o necesita una versión de Python distinta de 3.11–3.13: `runs-on: [self-hosted, sandbox2, docker]`.
2. Varios jobs comparten máquina: en `services:` usar puertos dinámicos (`ports: ["5432"]`) y leer el puerto con `${{ job.services.postgres.ports['5432'] }}` (escribirlo a `GITHUB_ENV`, no en el `env:` del job). Si se levanta una pila con puertos fijos, usar una base **por debajo de 32768** y única por run/shard.
3. Postgres de pruebas: `options: --tmpfs /var/lib/postgresql/data` (la BD es desechable y no depende del disco).
4. Caches de `setup-*`: `cache: ${{ runner.environment == 'github-hosted' && 'npm' || '' }}` (en los runners propios ya están en disco).
5. Sin `sudo apt-get`: si falta una herramienta en el runner, pedirla a DevOps.
6. Para Python usar `uv` o `actions/setup-python`, nunca `python3 -m pip install` sobre el Python del sistema (PEP 668).
7. `timeout-minutes` en cada job y `concurrency` con `cancel-in-progress: true` por PR.

---

**¿Necesitas `ubuntu-latest`?** Pídelo a DevOps (Camilo, Ivan o Jhonatan Segura) antes de abrir el PR. Los cambios a `.github/workflows/` requieren su aprobación.

**Referencia técnica:** §18 de la [Guía de Buenas Prácticas](BUENAS-PRACTICAS-PIPELINE.md#18-runners-propios-de-la-org)


## Caso 6 — Implementar auditoría documental automática (3 capas de conocimiento)

**Para el líder:** este caso agrega al repo el sistema de *Código como Conocimiento* — tres capas de auditoría automática que aseguran que el código y la documentación se mantengan sincronizados. Ver [CODIGO-COMO-CONOCIMIENTO.md](CODIGO-COMO-CONOCIMIENTO.md) para la descripción completa.

> **Cuándo aplicar:** en cualquier proyecto que ya tenga el pipeline de PR Check (Casos 1–3) y que también tenga documentación en `docs/`. Se puede implementar junto con el pipeline o después.

**Para la IA 🤖 — copiar y pegar esto en el chat:**

---

Necesito implementar el sistema de auditoría documental automática (3 capas de conocimiento) en este repositorio, siguiendo los estándares de la organización `trycore-co`.

Antes de generar cualquier archivo, lee la guía oficial completa en:
https://github.com/trycore-co/.github/blob/main/docs/CODIGO-COMO-CONOCIMIENTO.md

Y las plantillas de scripts en:
https://github.com/trycore-co/.github/blob/main/docs/plantillas/README.md

**Lo que ya existe y NO debes configurar:**
- `ANTHROPIC_API_KEY` ya es secret de organización — todos los repos lo heredan con `secrets: inherit`
- Los 3 reusable workflows ya existen en `trycore-co/.github`:
  - `reusable-docs-coverage.yml` (Capa 1)
  - `reusable-docs-merge-audit.yml` (Capa 2)
  - `reusable-docs-scheduled-audit.yml` (Capa 3)

**Lo que debes hacer — en orden:**

**Paso 1 — Crear los labels** (una vez por repo, correr desde la raíz del repo):
```bash
gh label create "knowledge-drift" --color "d93f0b" --description "Drift documental detectado en merge"
gh label create "knowledge-audit"  --color "e4e669" --description "Audit trimestral de conocimiento"
gh label create "automated"        --color "0075ca" --description "Issue generado automáticamente"
gh label create "quarterly"        --color "cfd3d7" --description "Revisión trimestral"
```

**Paso 2 — Crear los scripts en `scripts/ci/`**

Copiar los 3 scripts de plantilla desde `docs/plantillas/` en el repo `trycore-co/.github`, renombrarlos y adaptar las variables marcadas con `# ADAPTAR:`:

| Plantilla | Destino | Qué adaptar |
|-----------|---------|-------------|
| `docs-coverage-check.python-fastapi.py` | `scripts/ci/docs-coverage-check.py` | `CODE_ZONES`, `DOC_ZONES`, `ROUTER_PATTERN` según el stack |
| `merge-audit.python-fastapi.py` | `scripts/ci/merge-audit.py` | `CODE_ZONES`, `DOC_ZONES`, prompt de Claude con descripción del proyecto |
| `scheduled-audit.python-fastapi.py` | `scripts/ci/scheduled-audit.py` | Rutas de HUs, directorio de endpoints, prompt de Claude |

**Paso 3 — Crear los 3 workflows en `.github/workflows/`**

Usar exactamente estos wrappers (ajustar `code_zones` y `doc_zones`):

```yaml
# .github/workflows/docs-coverage-check.yml
name: Doc Coverage — PR Gate (Capa 1)
on:
  pull_request:
    branches: [develop, main, 'release/**']
    paths:
      - 'app/**'     # ajustar al stack: app/ | src/ | src/main/
      - 'docs/**'
  workflow_dispatch:
    inputs:
      base_ref: {description: 'Rama base', default: 'develop'}
jobs:
  doc-coverage:
    uses: trycore-co/.github/.github/workflows/reusable-docs-coverage.yml@main
    permissions:
      contents: read
      pull-requests: write
    with:
      runner: self-hosted
      base_ref: ${{ inputs.base_ref || 'develop' }}
      code_zones: 'app/'     # ajustar
      doc_zones: 'docs/'     # ajustar
    secrets: inherit
```

```yaml
# .github/workflows/merge-audit.yml
name: Merge Audit + Knowledge Snapshot (Capa 2)
on:
  push:
    branches: [main]
  workflow_dispatch:
    inputs:
      dry_run: {type: boolean, default: false}
      base_ref: {default: 'develop'}
jobs:
  merge-audit:
    uses: trycore-co/.github/.github/workflows/reusable-docs-merge-audit.yml@main
    permissions:
      contents: read
      issues: write
    with:
      runner: self-hosted
      dry_run: ${{ inputs.dry_run || false }}
      base_ref: ${{ inputs.base_ref || 'develop' }}
    secrets: inherit
```

```yaml
# .github/workflows/scheduled-audit.yml
name: Scheduled Audit Trimestral (Capa 3)
on:
  schedule:
    - cron: '0 9 1 1,4,7,10 *'
  workflow_dispatch:
    inputs:
      scope:
        type: choice
        options: [all, hus-only, routers-only]
        default: all
jobs:
  scheduled-audit:
    uses: trycore-co/.github/.github/workflows/reusable-docs-scheduled-audit.yml@main
    permissions:
      contents: read
      issues: write
    with:
      runner: self-hosted
      scope: ${{ inputs.scope || 'all' }}
    secrets: inherit
```

**Paso 4 — Validar**

Validar cada capa en orden:

1. **Capa 1**: `gh workflow run docs-coverage-check.yml --ref <rama>` → ver que el Summary muestra tabla con estado 🟢/🟡/🔴
2. **Capa 2**: `gh workflow run merge-audit.yml --ref <rama>` → ver que el Summary muestra el análisis y que se generó el artefacto `knowledge-snapshot-<sha>`
3. **Capa 3**: `gh workflow run scheduled-audit.yml --ref <rama>` → ver que el Summary muestra la tabla de HUs y routers, y que se generó el artefacto `scheduled-audit-report-<run_id>`

Si la Capa 2 o 3 genera issues automáticos en el repo, es el comportamiento esperado — cerrarlos como "primera ejecución".

**⚠️ Errores frecuentes:**
- El artefacto de Capa 3 no se sube: verificar que el script escriba `scripts/ci/last-scheduled-audit.json` **sin punto inicial** — `actions/upload-artifact` ignora archivos ocultos.
- `startup_failure` en el workflow: verificar que el job tenga el bloque `permissions:` (ver §16.6.1 de la guía).
- La Capa 1 no detecta cambios: verificar que `paths:` en el trigger `pull_request` incluya las carpetas correctas del stack.

---

**Activar Capa 1 como required check** (hacerlo después de la primera ejecución exitosa):

En GitHub → Settings → Branches → Branch protection rules → `develop` y `main`:
- Activar "Require status checks to pass before merging"
- Buscar y agregar el check `doc-coverage`

---

## Referencia

- [Guía completa de Buenas Prácticas CI/CD](BUENAS-PRACTICAS-PIPELINE.md) — referencia técnica detallada
- [§16.3](BUENAS-PRACTICAS-PIPELINE.md#163-reusable-workflow--python-todo-en-uno) — estructura del reusable workflow Python (modelo para otros stacks)
- [§16.6.1](BUENAS-PRACTICAS-PIPELINE.md#1661-lección-aprendida--startup_failure-por-permissions-en-reusable-workflows) — diagnóstico de `startup_failure`
- [§16.7](BUENAS-PRACTICAS-PIPELINE.md#167-migración-de-un-repo-existente-al-wrapper-reusable) — guía de migración paso a paso
- [Código como Conocimiento](CODIGO-COMO-CONOCIMIENTO.md) — sistema de auditoría documental (3 capas)
- [Plantillas de scripts CI](plantillas/README.md) — scripts de referencia para copiar y adaptar
