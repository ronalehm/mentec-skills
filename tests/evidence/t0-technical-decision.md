# T0: evidencia de la verificación técnica (2026-11-29)

Entorno: Windows 11, Claude Code 2.1.332, Windows PowerShell 5.1.26100, Git Bash. Laboratorio: carpeta desechable bajo `%TEMP%` (`git init`), sesiones `claude -p --model claude-haiku-5-5`.

## Documentación oficial consultada

- https://code.claude.com/docs/en/hooks — formato de entrada y salida, `exit 2` bloquea, `onFailure: "block"` hace fail-closed (v2.1.295+), timeout por defecto de 600 s, `shell` bash/powershell en Windows, `disableAllHooks`.
- https://code.claude.com/docs/en/sub-agents — campo `hooks` en el frontmatter; se aplica con `--agent`. Los hooks del frontmatter de un subagente de proyecto requieren confianza en el espacio de trabajo, y `-p` no cuenta como confianza.
- https://code.claude.com/docs/en/headless, https://code.claude.com/docs/en/cli-reference, https://code.claude.com/docs/en/env-vars, https://code.claude.com/docs/en/sandboxing — `--settings`, `--agents`, `CLAUDECODE=1` y `CLAUDE_CODE_SESSION_ID` en los subprocesos; el sandbox no existe en Windows nativo.

## Experimentos de laboratorio (resultados observados)

| # | Configuración | Comando pedido | Marcador creado | Conclusión |
|---|---|---|---|---|
| EXP0 | Sin hooks (control) | `touch marker0.txt` | Sí | El comando se ejecuta cuando nada lo bloquea |
| EXP1 | `--settings` con `PreToolUse` `exit 1` + `onFailure:block` | `touch marker1.txt` | **Sí** | Los hooks **no se ejecutaron**: causa en EXP3 |
| EXP2 | `--agents` con hooks que hacen `exit 2` + `--agent labagent` | `touch marker2.txt` | **Sí** | Igual que EXP1 |
| EXP3 | Lectura de la configuración del propietario | — | — | `~/.claude/settings.json:109` contiene `"disableAllHooks": true` |
| EXP4 | `--settings` con `disableAllHooks:false` + hook `exit 2` | `touch marker4.txt` | No | Bloqueado: se puede reactivar por sesión |
| EXP5 | `disableAllHooks:false` + hook `exit 1` + `onFailure:block` | `touch marker5.txt` | No | Un hook que falla bloquea (fail-closed) |
| EXP6 | `--settings '{"disableAllHooks":false}'` + `--agents` con hooks + `--agent` | `touch marker6.txt` | No | Los hooks del agente se aplican; la entrada trae `agent_type: "labagent"` |

En EXP4 a EXP6, `permission_mode` llegó como `bypassPermissions`, y aun así los hooks bloquearon.

Entrada observada de `UserPromptSubmit`: `session_id, transcript_path, cwd, prompt_id, permission_mode, hook_event_name, prompt`. **Ningún campo indica el origen humano.**

## Decisiones

1. La autorización externa manual (`gate-recorder.ps1`) es el mecanismo principal; el chat nunca registra autorizaciones.
2. Todos los guards se declaran con `onFailure: block` y capturan las excepciones con `exit 2`.
3. La invocación del agente requiere `--settings <configDir>/mentec-maintainer/hooks.json` (`disableAllHooks:false` solo para esa sesión) y el preflight ejecuta un canario.
4. Sin aislamiento del sistema operativo: queda registrado como riesgo residual en BR-H1.
