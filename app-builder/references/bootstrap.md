# Bootstrap (A1, A2, A7, A8, A9, A10)

Repositorio base predeterminado del template: `https://github.com/ronalehm/next-js-template-v2` (parametrizable).

## A1. Preparación del entorno

Verificar sin reinstalar lo que ya funciona.

| Control | Tipo | Evidencia |
|---------|------|-----------|
| Git | obligatorio | salida de `git --version` |
| Node.js y npm | obligatorio | `node --version`, `npm --version`, y coincidencia con los requisitos del template |
| Claude Code | obligatorio | salida de `claude --version` |
| Acceso a GitHub | obligatorio | salida de `gh auth status` o de `git ls-remote` sobre el repo de la app; sin ella no se afirma |
| Gestor de versiones de Node | opcional (solo si la versión instalada no cumple) | `nvm --version`; NO_APLICA si Node ya cumple, NO_EJECUTADO si no se comprobó |
| Editor de código | opcional | Salida de `code --version` (o el editor que use); si no se verificó, NO_EJECUTADO y justificar por qué no bloquea |

A1 es PASS cuando todos los obligatorios tienen evidencia; con alguno pendiente es PARCIAL.

Los requisitos vigentes salen del template clonado: `README.md`, `package.json` (`engines`), `.nvmrc`, `.node-version`. Hoy usa Node.js 26.x; no fijar parche.

## Reanudación (estado actual)

Antes de pedir crear Clerk, Neon, repos u otros recursos externos, comprobar sin modificar nada:

| Qué | Cómo | Si no se puede comprobar |
|-----|------|--------------------------|
| Remotos Git | `git remote -v` | Pedir confirmación; DECLARADA |
| Estado y origen | `git status`, `git rev-parse HEAD` | — |
| Dependencias instaladas | existencia de `node_modules` | Pedir confirmación; DECLARADA |
| Configuración local | existencia de `.env.local` y `git check-ignore .env.local`; nunca leer su contenido | Si una restricción bloquea la comprobación, pedir confirmación al usuario, registrar DECLARADA y no evadir el bloqueo |
| Variables definidas | que el usuario ejecute un comando que muestre solo nombre y `<definida>`/`<vacía>` | DECLARADA |
| Recursos y etapas previas | archivos de evidencia del proyecto, documentos de producto | DECLARADA si el usuario lo afirma sin prueba |

Con ese estado, marcar cada etapa (PASS, PARCIAL, PENDIENTE, FALLIDO) y reanudar en la primera que no sea PASS. No repetir etapas con evidencia válida.

## A2. Clonación

Reglas: adaptar al entorno real; no crear a mano la carpeta destino; no clonar sobre una carpeta con archivos; verificar la salida de cada comando.

Linux / macOS / WSL:

```bash
cd "$HOME"
git clone https://github.com/ronalehm/next-js-template-v2.git NOMBRE_APP
cd NOMBRE_APP
nvm install 26
nvm use 26
npm ci --ignore-scripts
```

Windows PowerShell (un comando por vez, sin `&&`):

```powershell
Set-Location $HOME
git clone https://github.com/ronalehm/next-js-template-v2.git NOMBRE_APP
Set-Location NOMBRE_APP
```

Con nvm-windows, listar e instalar la 26.x exacta disponible:

```powershell
nvm list available
```

Verificar y luego instalar dependencias:

```powershell
node --version
npm --version
npm ci --ignore-scripts
```

No actualizar dependencias ni modificar `package-lock.json`. Registrar el commit de origen (`git rev-parse HEAD`) antes de independizar el repo (ver `git-independence.md`).

## A7. Variables de entorno

Consultar solo la estructura de `.env.example`. Crear `.env.local` únicamente si no existe (nunca sobrescribir):

```powershell
Copy-Item .env.example .env.local
code .env.local
```

```bash
cp .env.example .env.local
```

Variables vigentes (confirmar contra `.env.example`):

```dotenv
NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY=
CLERK_SECRET_KEY=
NEXT_PUBLIC_CLERK_SIGN_IN_URL=/sign-in
NEXT_PUBLIC_CLERK_SIGN_UP_URL=/sign-up

DATABASE_URL=
DATABASE_URL_UNPOOLED=

CLERK_WEBHOOK_SIGNING_SECRET=
```

`CLERK_WEBHOOK_SIGNING_SECRET` se completa al configurar el webhook (A11).

Reglas: el usuario edita el archivo; nunca pedir los valores en el chat. No guardar credenciales reales en `.env.example`. Comprobar que `.env.local` esté ignorado por Git (`git check-ignore .env.local`).

Verificar destino de las conexiones sin imprimir contraseñas (verifica configuración y destino, no conectividad):

```powershell
node -e "require('@next/env').loadEnvConfig(process.cwd(),true); for(const k of ['DATABASE_URL','DATABASE_URL_UNPOOLED']){if(process.env[k]){const u=new URL(process.env[k]); console.log(k,u.hostname,u.pathname)}else{console.log(k,'NO CONFIGURADA')}}"
```

Antes de scripts de base de datos, comprobar que variables heredadas de la terminal no apunten a otro ambiente (por ejemplo `DATABASE_URL` definida en la sesión).

## A8. Migración

Requiere: destino Neon confirmado (proyecto, rama de desarrollo, base) y autorización del usuario.

```powershell
npm run db:migrate
```

Verificar código de salida, migraciones aplicadas y ausencia de errores. Consultar la estructura resultante en Neon si hace falta. No cambiar el esquema a mano ni editar migraciones existentes para ocultar errores. Nunca migrar un ambiente de producción por error.

## A9. Superadmin

Pedir el correo del propietario autorizado. Antes, inspeccionar el script `db:grant-superadmin` (comportamiento vigente a la fecha de este skill):

- Usuario inexistente: crea fila superadmin con estado `invited`.
- Existente `invited` o `active`: puede asignar superadmin.
- `revoked`: no lo reactiva.
- No envía invitación de Clerk.

```powershell
npm run db:grant-superadmin -- CORREO_PROPIETARIO
```

Luego el usuario se registra o inicia sesión con el mismo correo principal verificado. Comprobar estado `active` y vinculación del Clerk ID. No modificar la base manualmente para simular activación.

## A10. Iniciar la aplicación

```powershell
npm run dev
```

Usar la URL y el puerto que indique Next.js (si no es 3000, usarlo en todos los pasos siguientes). Abrir en el navegador y comprobar que carga sin errores.
