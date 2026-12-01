# Gobierno de mentec-skill-maintainer

Versión del agente: 0.1.0 · Nivel: M4 (gobierno y seguridad) · Estado: bootstrap, **no operativo hasta cerrar BR-H1 y completar G3**.

## 1. Arquitectura

| Capa | Ubicación | Quién la modifica |
|---|---|---|
| Fuente oficial | `https://github.com/ronalehm/mentec-skills`, rama `main` | Solo por PR integrado con G2 |
| Copia de trabajo | `C:\Users\ronal\mentec-skills`, ramas `maint/*` | El agente, dentro del alcance de una autorización G1 |
| Instalación | `~/.claude/` o `CLAUDE_CONFIG_DIR` | Solo el propietario, con `scripts/install-maintainer.ps1` (G3) |

El agente nunca modifica la instalación activa.

## 2. Gates

| Gate | Frase exacta | Alcance |
|---|---|---|
| G1 | `APROBAR ACTUALIZACIÓN <skill> <versión>` | Aplicar el patch aprobado, hacer commit y abrir PR en la rama `maint/*` |
| Gobierno | `AUTORIZO GOBIERNO <skill> <versión>` | Requisito adicional para cambiar el agente, los guards, los scripts o las pruebas de seguridad (nivel M4) |
| G2 | `AUTORIZO INTEGRAR PR #N a main` | Integrar el PR identificado |
| G3 | `AUTORIZO DISTRIBUIR <skill> <versión>` | Instalación manual por el propietario |

Las frases se comparan de forma exacta: se distinguen mayúsculas, minúsculas y tildes, y la frase debe ser la cadena completa. «OK», «apruebo», el silencio, las frases incompletas y las frases citadas por el agente no son autorizaciones.

## 3. Decisión técnica T0 (sustentada)

Evidencia: `tests/evidence/t0-technical-decision.md`.

1. **El origen humano no se puede demostrar desde el chat.** `UserPromptSubmit` entrega `session_id, transcript_path, cwd, prompt_id, permission_mode, hook_event_name, prompt`. Ningún campo distingue un texto escrito por una persona de uno pegado, inyectado o generado por un turno automático. Por eso **las autorizaciones no se toman del chat**. El hook `UserPromptSubmit` solo muestra un aviso (`gate-recorder.ps1 -HookNotice`) y nunca escribe estado.
2. **Autorización externa manual.** El propietario registra cada `AUT-###` con `agents/guards/gate-recorder.ps1` en una terminal propia, fuera de Claude Code. El registrador:
   - rechaza su ejecución dentro de un proceso de Claude Code (`CLAUDECODE` o `CLAUDE_CODE_*`);
   - rechaza la entrada redirigida o no interactiva;
   - exige escribir un código aleatorio y la frase exacta del gate (y la de gobierno cuando corresponde);
   - vincula sesión, skill, versión, rama, commit base, nivel M1–M4, archivos autorizados, SHA-256 del patch normalizado, frase literal, fechas, mecanismo y estado;
   - encadena cada registro con el SHA-256 del anterior. Una alteración, un hueco o un patch modificado bloquean todo (fail-closed).
3. **El agente no puede escribir ni ejecutar el registrador.** `path-guard` bloquea cualquier escritura en `configDir` (incluido `state/`). `bash-guard` solo admite una lista cerrada de comandos sin metacaracteres, de modo que no hay intérpretes, `cmd`, redirecciones ni `powershell`, salvo el runner de pruebas exacto.
4. **Hooks fail-closed.** Por defecto, un hook que falla o se excede del tiempo **no bloquea**. Todos los guards se declaran con `"onFailure": "block"` (Claude Code ≥ 2.1.295, verificado en el laboratorio con 2.1.332) y capturan cualquier excepción con `exit 2`.
5. **`disableAllHooks` del propietario.** La configuración global tiene `"disableAllHooks": true`, y en el laboratorio se verificó que así ningún hook se ejecuta. La sesión del agente **debe** iniciarse con el archivo de hooks instalado, que fija `disableAllHooks: false` solo para esa sesión:

   ```powershell
   claude --agent mentec-skill-maintainer --permission-mode plan --settings "$HOME/.claude/mentec-maintainer/hooks.json"
   ```

   Además, el preflight ejecuta un canario (`echo MENTEC_GUARD_CANARY`) que los guards deben denegar. Si el canario se ejecuta, el agente se detiene. Este ajuste de la invocación prevista en T12 se deriva de T0 y no cambia el diseño.
6. **Sin sandbox del sistema operativo.** El sandbox de Claude Code no está disponible en Windows nativo, así que los guards son la única barrera técnica. Las denegaciones aplican también en `bypassPermissions` (verificado en el laboratorio).

## 4. Controles

| Control | Archivo | Qué garantiza |
|---|---|---|
| path-guard | `agents/guards/path-guard.ps1` | Escrituras solo dentro del repositorio autorizado, en `maint/*`, fuera de `.git` (salvo `proposals/`) y fuera de `configDir`. Rutas canónicas: `..`, mayúsculas, 8.3, junctions y symlinks se resuelven; UNC, ADS, `$`, `%` y `~` se rechazan. Las lecturas (Read, Grep, Glob) quedan confinadas al repositorio y los secretos se bloquean incluso dentro de él. |
| bash-guard | `agents/guards/bash-guard.ps1` | Lista cerrada por fase. En diagnóstico: solo lectura, sin `fetch` y sin cambios de referencias. En implementación: `switch maint/*`, `add --` de rutas aprobadas, `apply` (C1), `commit` (C2), `push`/`gh pr create` (C3). `gh pr merge` exige G2. |
| approval-guard | `agents/guards/approval-guard.ps1` | Deniega por defecto las herramientas no previstas. Las escrituras exigen una G1 vigente de esta sesión y rama, dentro de los archivos aprobados. Los componentes de gobierno exigen además AUTORIZO GOBIERNO. |
| gate-recorder | `agents/guards/gate-recorder.ps1` | Registro manual externo de `AUT-###`. |
| C1 | bash-guard (`git apply`) | HEAD = commit base, hash del patch = autorizado, objetivos dentro del alcance y aplicación limpia. |
| C2 | bash-guard (`git commit`) | El árbol preparado coincide exactamente con commit base + patch aprobado. Mensaje en conventional commits, sin atribución de IA. |
| C3 | bash-guard (`git push`, `gh pr create`) | El árbol de HEAD coincide con la base + todos los patches aprobados de la rama. |

Los hashes de los patches se calculan sobre el texto normalizado (sin BOM; CRLF/CR → LF). C2 y C3 comparan árboles de git, por lo que no dependen del formato del diff.

## 5. Riesgos residuales (abiertos)

- **Automatización a nivel del sistema operativo.** Un proceso del mismo usuario que escapara de los guards podría escribir el estado o simular una consola. La mitigación actual consiste en impedir que el agente ejecute cualquier cosa fuera de la lista cerrada. No hay aislamiento del sistema operativo. Ver BR-H1.
- **`disableAllHooks` global.** Si la sesión se inicia sin `--settings`, no hay guards. Solo el canario del preflight lo detecta, y es un control instruccional.
- **Hooks globales del propietario reactivados.** `--settings` con `disableAllHooks:false` reactiva para esa sesión **todos** los hooks globales del propietario, además de los guards. En el laboratorio, un hook `SessionStart` global escribió `.atl/skill-registry.md` dentro del repositorio sin pasar por las herramientas del agente (`tests/evidence/conversational/`). Los guards no controlan los hooks de terceros.
- **Revisión independiente (2026-11-30).** Corregidos y cubiertos por pruebas `SEC-R1` a `SEC-R7`: patches con hunks binarios, renombrados o modos fuera del alcance; runner de pruebas sobre un árbol modificado; gobierno de `.claude/`, `agents/` y archivos `.git*`; `git blame --contents`; lecturas fuera del repositorio; rutas con doble barra; patches con CR; orden numérico de `AUT-###`.
- **Ejecución de pruebas por el agente.** `tests/run-all.ps1` ejecuta scripts del repositorio. Por eso se exige que `tests/` y `agents/guards/` no tengan `.ps1` sin confirmar, y que los `.ps1` sean componentes de gobierno.

## 6. Estado protegido

`<configDir>/mentec-maintainer/state/approvals/AUT-###.json` (y `AUT-###.patch`). Lo crea el instalador; solo lo escribe `gate-recorder.ps1`. Ver `maintenance/approvals/README.md`.
