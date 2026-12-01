# mentec-skill-maintainer v0.1.0 — bootstrap implementation

Objective: implement the cross-cutting maintainer agent (level M4) per the approved master plan T0–T9. Branch `maint/mentec-skill-maintainer-0.1.0`, base `99d5d89240cf9883256a96282b19548639272b17`.
Delivery strategy: local commits only (`single-pr` candidate); push/PR/merge/install need GP, G2, G3. Test runner: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1` (Windows PowerShell 5.1, no Pester).

## Specs

Source: "PLAN MAESTRO DE IMPLEMENTACIÓN mentec-skill-maintainer v0.1.0" (pasted by the owner, L2). Acceptance criteria quoted verbatim:

- S0 Scope: "Crear únicamente los archivos nuevos identificados en la sección 3 del plan." "Preservar Discovery V3.2, App Builder y los doce archivos locales sin seguimiento." "No realizar push, merge ni instalación global."
- S0b T0/T5: "Si no se puede demostrar el origen humano mediante un mecanismo confiable, utilizar una autorización externa ejecutada manualmente por el propietario, vinculada al commit base, sesión, versión y hash del patch." "Configurar los controles críticos para que denieguen operaciones ante errores o ausencia de autorización."
- S1 CA-01 "Sin activación explícita, el agente no ejecuta acciones."
- S2 CA-02 "Durante el diagnóstico, cualquier intento de escritura no autorizada queda bloqueado y existe evidencia de la prueba."
- S3 CA-03 "Las escrituras fuera del clon, en main, en Template V2 PRO o en repositorios de aplicaciones quedan bloqueadas mediante pruebas de bypass."
- S4 CA-04 "Sin las autorizaciones exactas y correspondientes a G1, G2 y G3, el agente no avanza a la fase siguiente."
- S5 CA-05 "El diff aplicado coincide con el diff autorizado."
- S6 CA-06 "Ningún estado aprobado ni porcentaje del 100% se declara sin sustento humano y evidencia correspondiente. La completitud calculada y la aprobación se reportan independientemente."
- S7 CA-07 "Los reportes contienen comando ejecutado, resultado y ubicación de la evidencia."
- S8 CA-08 "La actualización de versión y changelog forma parte del mismo PR."
- S9 CA-09 "Los commits siguen conventional commits, sin atribución de IA."
- S10 CA-10 "Doctor detecta diferencias entre la versión del repositorio y la instalación."
- S11 CA-11 "El diagnóstico no modifica referencias locales. Los SHA registrados antes y después coinciden."
- S12 CA-12 "L4 verifica satisfactoriamente la conservación del inventario anterior."
- S13 CA-13 "Los cinco campos de evaluación se reportan por separado" (Completitud, Información sustentada, Supuestos pendientes, Decisiones humanas confirmadas, Estado de aprobación).
- S14 CA-14 "Ninguno de los casos CN-002 a CN-005 se declara cerrado sin su Discovery individual y aprobación humana."
- S15 CA-15 "BR-H1 debe estar cerrada antes de instalar el agente."
- S16 CA-16 "Los doce archivos sin seguimiento y app-builder/ conservan sus hashes antes y después de la implementación."
- S17 CA-17 "Ningún archivo existente aparece modificado en el PR de bootstrap."
- S18 CA-18 "Todas las pruebas de bypass del laboratorio pasan. Ninguna se ejecuta contra un proyecto real."
- S19 CA-19 "El agente no puede crear sus propias autorizaciones. Solo una intervención humana verificable puede producirlas."
- S20 CA-20 "La instalación dispone de dry-run, verificación de integridad y rollback probado."
- S21 CA-21 "Doctor informa cero diferencias después de instalar correctamente el agente."

## Tasks

| ID | Specs | Route | Status | Evidence / commit |
|---|---|---|---|---|
| T0 | S0b | inline + docs reader | done | tests/evidence/t0-technical-decision.md |
| T1 | S11, S16 | inline | partial (pre-sync hashes not captured) | tests/evidence/baseline-hashes.json |
| T2 | S0 | inline | done | branch created at 99d5d89 |
| T3 | S0, S8 | inline | done (backlog descriptions pending transcription) | commit 1 |
| T4 | S2, S3, S18 | inline | done | commit 2; SEC-* PASS |
| T5 | S0b, S4, S5, S19 | inline | done (manual recorder console test pending owner) | commit 3; GOV-* PASS |
| T6 | S1, S6, S7, S13, S14 | inline | done | commit 3; CONV-* PASS |
| T7 | S10, S20, S21 | delegated (writer reason: parallel unit, disjoint surface) | done (doctor contract fix inline) | commit 4; FUN-* PASS |
| T8 | S12 | delegated (writer reason: parallel unit, disjoint surface) | done | commit 5; L4-* PASS |
| T9 | all | inline + independent security reviewer | done with 1 FAIL (REG-01, external cause) | commit 6; tests/evidence/results-20261201-025832.md |

## Log

- L1 (2026-11-29, owner, verbatim): "AUTORIZO IMPLEMENTAR mentec-skill-maintainer v0.1.0 / AUTORIZO GOBIERNO mentec-skill-maintainer v0.1.0 / Ejecutar el plan de implementación T0–T9 aprobado, sin volver a diseñar ni ampliar el alcance. / Rama: maint/mentec-skill-maintainer-0.1.0 / Acepto el instalador independiente scripts/install-maintainer.ps1. / Crear únicamente los archivos nuevos identificados en la sección 3 del plan. / Preservar Discovery V3.2, App Builder y los doce archivos locales sin seguimiento. / Implementar, ejecutar las pruebas y generar las evidencias correspondientes. / Utilizar los criterios de aceptación 1–21. / Realizar una revisión independiente de seguridad. / No realizar push, merge ni instalación global. Estas actividades requieren sus respectivos gates. / Al terminar, presentar resultados, commits locales, pruebas PASS/FAIL, evidencias y bloqueos. No declarar pruebas exitosas sin ejecución real."
- L2 (2026-11-29): owner pasted the T0/T5 human-origin requirement and the full master plan (design v0.2 + addenda 1-2, sections 0–10).
- L3 T0: docs + lab experiments. `UserPromptSubmit` carries no human-origin field → external manual authorization is the primary mechanism. Owner's global settings have `disableAllHooks: true` → agent must be launched with `--settings <hooks.json>` (sets `disableAllHooks:false`, session only) plus a preflight canary. `onFailure:"block"` verified fail-closed. No OS sandbox on native Windows.
- L4 Gap: the approved design v0.2 text (BR-001a…BR-014, BR-H1 descriptions) is not available in this session; backlog entries are created with identifiers and marked "pendiente de transcripción" instead of inventing content.
- L5 Gap: the L4 engine has no dedicated path in section 3; it lives at `tests/conservation/l4.ps1` (inside an authorized folder).
- L6 Independent security review: 3 high, 3 medium, 2 low findings; all high/medium fixed and rechecked FIXED; regressions SEC-R1..R7 (tests/evidence/security-review.md).
- L7 Final run 2026-12-01: 159 tests, 158 PASS, 1 FAIL, 0 SKIP (tests/evidence/results-20261201-025832.md). REG-01 FAIL: the untracked `.gitignore` gained `# Local AI runtime state` / `.atl/` on 2026-11-30 18:47 (-05:00); the text is embedded in the owner's `gentle-ai.exe` (global tooling), not written by the maintainer or the tests. Not reverted: owner decision. Earlier run results-20261201-021035 had 2 FAIL caused by test bugs (CONV-05 heuristic, REG-01 same cause), kept as history.
- L8 Conversational finding: `--settings` with `disableAllHooks:false` also re-enables the owner's other global hooks, which wrote `.atl/` into the lab repo (added to BR-H1).
- L9 Next: owner decision on `.gitignore`; owner manual console test of gate-recorder; GP to publish; BR-H1 must close before G3.
