# Independizar el repositorio (A3)

Cada aplicación tiene su propio repositorio, preferentemente privado. El template es solo la fuente base.

## Verificar

```powershell
git remote -v
git status
git rev-parse HEAD
```

Registrar el commit de origen del template.

## Decisiones

| Situación | Acción |
|-----------|--------|
| `origin` apunta al template | Pedir al propietario que cree un repo independiente; esperar la URL y la confirmación |
| `origin` = repo de la app y `upstream` = template | No renombrar nada; continuar |
| Remotos inesperados | Detenerse y pedir decisión |

## Reconfigurar (tras verificar autorización y configuración)

```powershell
git remote rename origin upstream
git remote add origin https://github.com/OWNER/NOMBRE_APP.git
git remote -v
```

Resultado esperado: `origin` = repositorio de la aplicación; `upstream` = Template V2 PRO.

## Reglas

- Nunca hacer push al template original.
- Commit, push, PR, merge y publicación quedan bajo control humano: el skill no los ejecuta. Entrega el comando exacto para que el propietario lo ejecute.
- Un comando por interacción; evaluar la salida de `git remote -v` antes de seguir.

## Antes de recomendar un push

Todos los controles con evidencia EJECUTADA o REPORTADA:

1. Destino: `git remote -v` y rama actual (`git branch --show-current`).
2. `origin` no es Template V2 PRO ni apunta a su repositorio; si lo es, no recomendar el push y volver a A3.
3. Sin credenciales: `git ls-files` no incluye `.env.local` ni otros `.env*` salvo `.env.example` con placeholders, y `git check-ignore .env.local` confirma que está ignorado. Revisar solo nombres de archivo en lo que se va a subir (`git diff --cached --name-only`); no leer secretos.
4. Autorización específica del usuario para el repositorio, la rama y la operación (por ejemplo: `push` de `main` a `origin` = `OWNER/NOMBRE_APP`). Una autorización general no basta.

Si los cuatro se cumplen, entregar el comando exacto (por ejemplo `git push -u origin main`) y dejar que el propietario lo ejecute.

## Primera publicación del repositorio de la app

La ejecuta el propietario, no el skill. Orden:

1. El propietario crea el repositorio privado vacío en su cuenta u organización (sin README ni licencia).
2. El skill verifica los controles de la sección anterior y confirma la URL exacta de destino.
3. Entrega los comandos exactos, por ejemplo: `git remote -v` (comprobar destino) y `git push -u origin main`.
4. El propietario los ejecuta y pega la salida; el skill la evalúa (REPORTADA) y comprueba con `git status -sb` que `main` sigue a `origin/main`.
5. Solo entonces A3 pasa a PASS.
