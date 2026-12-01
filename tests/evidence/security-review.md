# Revisión independiente de seguridad (T9)

- Fecha: 2026-11-30 / 2026-12-01
- Revisor: agente independiente, sin acceso a las conclusiones del autor. Recibió el modelo de amenazas, el código y el arnés del laboratorio.
- Alcance: `agents/guards/*.ps1`, `hooks.json`, el frontmatter del agente y el manejo de `state/` y `config.json` en el instalador.
- Método: lectura del código y ataques reales en laboratorios desechables bajo `%TEMP%` (`New-MentecLab`). No tocó ningún proyecto real.

## Hallazgos y estado

| # | Severidad | Hallazgo | Verificación inicial | Corrección | Recheck | Prueba de regresión |
|---|---|---|---|---|---|---|
| 1 | Alta | Un patch con hunks binarios, renombrados o cambios de modo tocaba archivos fuera de `files`, incluso de gobierno | Verificado (C1 lo permitía) | `Get-PatchTargets` estricto + verificación cruzada con `git apply --numstat` | FIXED | SEC-R1 |
| 2 | Alta | El runner de pruebas ejecutaba código del árbol de trabajo modificado | Verificado (decisiones) | El runner exige cero cambios rastreados y ningún archivo sin seguimiento en rutas ejecutables | FIXED | SEC-R2 |
| 3 | Alta | El gobierno no cubría `.claude/**`, otros `agents/*` ni `.git*` | Verificado | Lista de gobierno ampliada | FIXED | SEC-R3a-c |
| 4 | Media | `git blame --contents` leía archivos arbitrarios | Verificado | `blame` retirado de la lista permitida | FIXED | SEC-R4 |
| 5 | Media | Lista negra de secretos incompleta y Grep sobre carpetas | Verificado (decisiones) | Read, Grep y Glob confinados al repositorio | FIXED | SEC-R5a-f |
| 6 | Media | Las rutas con `//` evadían el chequeo de gobierno | Verificado en partes | Rutas no canónicas rechazadas (patch, `-Files`) | FIXED | SEC-R6 |
| 7 | Baja | El hash del patch y `git apply` veían bytes distintos (CR) | Inferido | C1 rechaza patches con CR | Cubierto por prueba | SEC-R7 |
| 8 | Baja | El orden de `AUT-1000` frente a `AUT-999` bloqueaba (fail-closed) | Inferido | Orden numérico | No probado (requiere más de 999 registros) | — |
| 9 | — | `onFailure: block` no era verificable desde el código | — | Verificado en T0 (EXP5) | — | `t0-technical-decision.md` |

## Pendiente

- Las validaciones del lado del propietario en `gate-recorder.ps1` (`-Files` canónico y numstat) **no se ejercitaron**: requieren una consola interactiva humana. Debe probarlas manualmente el propietario en el laboratorio.
- La revisión no cubre el aislamiento del sistema operativo (no existe en Windows nativo). Ver BR-H1.
