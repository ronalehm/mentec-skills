# Backlog de brechas de los skills de mentec

Estados: Abierta → Analizada → En progreso → Probada → Integrada. También se admite `Descartada`, con justificación. Una brecha se considera resuelta solo cuando está **Probada e Integrada**. El historial es acumulativo: no se borran filas.

> **Nota del bootstrap (2026-11-29).** Los identificadores provienen del diseño aprobado v0.2 + adendas 1-2. El texto de ese diseño no estuvo disponible durante la implementación v0.1.0, así que los campos descriptivos figuran como «Pendiente de transcripción» en lugar de inventarse. La transcripción es una tarea pendiente del propietario o del mantenedor.

| ID | Tipo | Skill/caso | Descripción | Evidencia | Causa raíz | Prioridad | Impacto | Estado | Versión objetivo | Validación | Commit |
|---|---|---|---|---|---|---|---|---|---|---|---|
| BR-001a | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-001b | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-001c | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-002 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-003 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-004 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-005 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-006 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-007 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-008 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-009 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-010 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-011 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-012 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-013 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-014 | Pendiente de transcripción | Pendiente de transcripción | Pendiente de transcripción | Diseño v0.2 | Pendiente | Pendiente | Pendiente | Abierta | Pendiente | — | — |
| BR-H1 | Gobierno/seguridad (según el plan: bloquea la instalación, CA-15) | mentec-skill-maintainer | Descripción del diseño pendiente de transcripción. Hallazgos del bootstrap asociados: no hay aislamiento del sistema operativo en Windows; los hooks quedan desactivados si la sesión se inicia sin `--settings` (`disableAllHooks: true` global); el registro manual no impide por sí solo la automatización del mismo usuario; `--settings` reactiva también los hooks globales del propietario, que escriben en el repositorio (`.atl/`). | `docs/GOVERNANCE.md` §5; `tests/evidence/` | Pendiente de transcripción | Alta | Bloquea G3 | Abierta | 0.1.0 | Pruebas de bypass en el laboratorio: ver `tests/evidence/` | — |
