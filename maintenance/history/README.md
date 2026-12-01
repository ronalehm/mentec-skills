# Historial de mantenimiento

Historial acumulativo de las versiones de los skills y del agente. Cada entrada nueva se agrega al final y no se reescriben las anteriores.

| Fecha | Componente | Versión | Nivel | Brechas | Commit / PR | Evidencia |
|---|---|---|---|---|---|---|
| 2026-11-29 | mentec-skill-maintainer | 0.1.0 (bootstrap) | M4 | BR-H1 (abierta) | rama `maint/mentec-skill-maintainer-0.1.0` (local, sin publicar) | `tests/evidence/` |

## Línea base registrada (sin modificar)

Base: `99d5d89240cf9883256a96282b19548639272b17`. Registro completo por archivo: `tests/evidence/baseline-hashes.json`.

| Componente | Árbol git en la base |
|---|---|
| `app-builder/` (App Builder 1.0.0) | `git rev-parse 99d5d89:app-builder` |
| `skills/discovery-mentec/` (Discovery V3.2) | `git rev-parse 99d5d89:skills/discovery-mentec` |

Los valores exactos de los árboles y los SHA-256 de cada archivo, incluidos los doce archivos locales sin seguimiento, están en `tests/evidence/baseline-hashes.json`. La regresión (`tests/static/static.tests.ps1`) los compara en cada ejecución.
