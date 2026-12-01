# Changelog de mentec-skill-maintainer

Formato basado en Keep a Changelog. Versionamiento semántico.

## [0.1.0] - 2026-11-29

### Added

- Agente `mentec-skill-maintainer` con activación explícita, preflight con canario de guards, flujo con gates G1, G2 y G3 y AUTORIZO GOBIERNO.
- Guards fail-closed (`onFailure: block`): `path-guard`, `bash-guard`, `approval-guard` y la biblioteca común.
- Registrador manual externo de autorizaciones `gate-recorder.ps1` (AUT-###, cadena de hashes).
- Controles de diff C1 (aplicar), C2 (commit) y C3 (push y PR).
- Instalador independiente `scripts/install-maintainer.ps1` (dry-run, respaldo, hashes, rollback) y `scripts/doctor/doctor.ps1`.
- Motor de conservación del conocimiento L4 (`tests/conservation/l4.ps1`) validado con fixtures.
- Batería de pruebas estáticas, de seguridad, de gobierno, funcionales, de conservación y conversacionales.

### Known limitations

- BR-H1 abierta: la instalación (G3) queda bloqueada.
- La sesión debe iniciarse con `--settings <configDir>/mentec-maintainer/hooks.json` mientras la configuración global tenga `disableAllHooks: true`.
