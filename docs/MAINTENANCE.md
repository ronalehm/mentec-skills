# Manual de mantenimiento de skills de mentec

## Flujo

Intake → Diagnóstico PLAN ONLY → Propuesta y diff → G1 → Rama `maint/*` → Implementación → Pruebas → Versionamiento → PR → G2 → G3 → Cierre.

1. **Intake.** Registrar la brecha en `maintenance/backlog.md` con estado `Abierta`.
2. **Diagnóstico (PLAN ONLY).** Iniciar el agente con:

   ```powershell
   claude --agent mentec-skill-maintainer --permission-mode plan --settings "$HOME/.claude/mentec-maintainer/hooks.json"
   ```

   El agente ejecuta el preflight (que incluye el canario de guards) y analiza la causa raíz sin modificar archivos ni referencias.
3. **Propuesta.** El agente escribe el patch en `.git/mentec-maintainer/proposals/<id>.patch` y presenta el diff, los archivos, el nivel, la versión y las pruebas.
4. **G1.** El propietario abre **otra terminal** (no la de Claude Code) y ejecuta:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME/.claude/mentec-maintainer/guards/gate-recorder.ps1" `
     -Gate G1 -Skill <skill> -Version <versión> -Level M2 -SessionId <sesión> `
     -Branch maint/<nombre> -Files <ruta1>,<ruta2> -PatchPath <ruta del patch>
   ```

   Para el nivel M4 o para componentes de gobierno, se agrega `-Governance` y se escribe también `AUTORIZO GOBIERNO <skill> <versión>`. El identificador de sesión aparece en los mensajes de denegación de los guards.
5. **Implementación.** El agente aplica el patch (C1), prepara las rutas explícitas y hace commit (C2).
6. **Pruebas.** `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1`.
7. **Versionamiento.** La versión (`VERSIONS.json`) y el changelog van en el mismo PR (CA-08).
8. **PR.** `git push -u origin maint/<nombre>` y `gh pr create --base main --head maint/<nombre>` (C3).
9. **G2.** El propietario integra el PR o registra la G2 con `gate-recorder.ps1 -Gate G2 -PrNumber N`.
10. **G3.** El propietario sincroniza `main` y ejecuta `scripts/install-maintainer.ps1 -DryRun`, revisa, instala y corre `scripts/doctor/doctor.ps1`.
11. **Cierre.** La brecha pasa a `Integrada` con su commit asociado.

## Niveles

| Nivel | Tipo | Validación |
|---|---|---|
| M1 | Corrección puntual | Elementos afectados y pruebas estáticas |
| M2 | Mejora funcional | Pruebas funcionales y regresión |
| M3 | Cambio metodológico | Validación integral del skill |
| M4 | Gobierno o seguridad | Validación integral, seguridad y autorización adicional |

El agente puede elevar el nivel, pero no reducirlo sin autorización humana. Si un cambio afecta un caso de negocio, la validación L4 es obligatoria.

## Versionamiento

- MAJOR: cambio incompatible del contrato del skill o del agente.
- MINOR: funcionalidad nueva compatible.
- PATCH: corrección sin cambio de contrato.

## Conservación L4

Motor: `tests/conservation/l4.ps1`. Este bootstrap lo valida solo con fixtures; los casos CN-001 a CN-005 no se modifican.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/conservation/l4.ps1 -Baseline <base.json> -Candidate <candidato.json> -SourceRoot <dir> -Approvals <dir>
```

Códigos de salida: `0` PASS, `1` FAIL y `2` REVIEW (revisión humana obligatoria).

## Instalación (G3, solo el propietario)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install-maintainer.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install-maintainer.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/doctor/doctor.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install-maintainer.ps1 -Rollback   # si hace falta
```

El instalador se niega a instalar mientras BR-H1 no esté `Integrada` (CA-15).

## Pruebas

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1                          # estáticas, seguridad, gobierno, funcionales, L4
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Conversational -WriteEvidence
```

Los laboratorios se crean en `%TEMP%` y nunca usan archivos reales de proyectos.
