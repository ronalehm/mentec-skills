# Registro de autorizaciones (AUT-###)

Las autorizaciones técnicas **no se guardan en este repositorio**. Viven en el estado protegido de la instalación:

```
<configDir>/mentec-maintainer/state/approvals/AUT-###.json
<configDir>/mentec-maintainer/state/approvals/AUT-###.patch   (solo G1)
```

`<configDir>` es `CLAUDE_CONFIG_DIR` o `~/.claude`. Solo las escribe `agents/guards/gate-recorder.ps1`, que el propietario ejecuta manualmente en una terminal propia fuera de Claude Code (ver `docs/GOVERNANCE.md` §3). El agente no puede escribir en `configDir`, porque `path-guard` lo deniega, ni ejecutar el registrador, porque `bash-guard` lo deniega.

## Campos de cada registro

| Campo | Contenido |
|---|---|
| `id` | `AUT-###`, secuencial y sin huecos |
| `gate` | `G1`, `G2` o `G3` |
| `phrase` / `governancePhrase` | Frase literal exacta del gate y, si aplica, de AUTORIZO GOBIERNO |
| `governance` | `true` si autoriza componentes de gobierno |
| `skill`, `version`, `level` | Skill, versión objetivo y nivel M1–M4 |
| `sessionId`, `branch`, `baseCommit` | Sesión de Claude Code, rama `maint/*` y commit base |
| `files` | Archivos autorizados (rutas relativas al repositorio) |
| `patchFile`, `patchSha256` | Copia del patch normalizado (LF) y su SHA-256 |
| `prNumber` | Solo G2 |
| `mechanism`, `owner`, `host` | Mecanismo de autorización e identidad del sistema |
| `createdAt`, `expiresAt`, `status` | Fechas UTC y estado (`aprobada`) |
| `prevRecordSha256` | SHA-256 del registro anterior (`GENESIS` en el primero) |

Las evidencias de aprobación del conocimiento de negocio usan el prefijo **APR** y pertenecen a los documentos de cada skill. Las autorizaciones técnicas usan **AUT**.
