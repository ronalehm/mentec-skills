# Validación de la base técnica (A12, A13, A14)

## Clases de evidencia

| Clase | Significado | Válida para ítems técnicos |
|-------|-------------|----------------------------|
| EJECUTADA | El skill corrió el comando y observó código de salida y salida | Sí |
| REPORTADA | El usuario pegó la salida real (sin secretos) | Sí, con revisión de la salida |
| DECLARADA | "Ya lo hice", "funciona" sin salida ni captura | No |

Una confirmación verbal nunca cierra un ítem técnico. Si el usuario solo declara, pedir la salida o ejecutar el comando.

Estados por ítem: `CUMPLIDO` (evidencia válida y resultado correcto), `FALLIDO` (evidencia válida, resultado incorrecto), `PENDIENTE` (sin evidencia válida), `NO_EJECUTADO` (la comprobación no se hizo, con motivo), `NO_APLICA` (el control no corresponde a este proyecto, con motivo). NO_APLICA nunca sustituye a NO_EJECUTADO: un control que no se verificó es NO_EJECUTADO, aunque sea opcional; si es opcional, se justifica por qué no bloquea.

## Cierre de etapas

- Una etapa es PASS solo si todos sus controles obligatorios están CUMPLIDO con evidencia suficiente (EJECUTADA o REPORTADA en lo técnico).
- Los controles opcionales pueden quedar NO_APLICA (si no corresponden) o NO_EJECUTADO (si no se verificaron), siempre con justificación escrita de por qué no bloquean la etapa.
- Con algún obligatorio sin evidencia: PARCIAL (hay avance) o PENDIENTE; con alguno fallido: FALLIDO.
- No declarar una herramienta instalada, una sesión activa o una conexión verificada sin evidencia reconocible.

## A12. Validación funcional

Inspeccionar primero las rutas de la versión instalada (por ejemplo la carpeta `app/`). Referencia actual: `/dashboard`, `/dashboard/users`, `/dashboard/profile`, `/dashboard/settings`.

| # | Ítem | Evidencia aceptable |
|---|------|---------------------|
| F1 | Registro/inicio de sesión del superadmin | Captura de `/dashboard` con sesión + estado `active` en Neon (consulta de solo lectura) |
| F2 | Dashboard carga sin errores | Captura y consola sin errores |
| F3 | Gestión de usuarios | Captura del listado y de una operación permitida |
| F4 | Perfil | Captura con datos correctos |
| F5 | Configuración | Captura de carga y guardado |
| F6 | Cierre de sesión | Rutas protegidas redirigen tras cerrar sesión |
| F7 | Persistencia | Cambio hecho en la app visible en Neon (solo lectura) |
| F8 | Webhook | HTTP 200 y cuerpo (`ok` vs `ignored`) como entrega; el efecto real se comprueba aparte, con una cuenta de prueba autorizada: el cambio esperado en Neon (consulta de solo lectura) |
| F9 | Invitaciones | Invitar a una cuenta de prueba y comprobar el estado `invited` → `active` tras su registro |
| F10 | Roles y permisos | Un usuario sin rol de administración no accede a rutas ni acciones restringidas (redirección o rechazo) y el superadmin sí; cada rol probado con su evidencia |

Los ítems F son visuales: una captura o salida es REPORTADA; sin ella, DECLARADA y no cuenta.

## A13. Validación técnica

Ejecutar en la raíz de la app, un comando por vez, en el orden de CI del template. Confirmar antes los scripts vigentes en `package.json` y `.github/workflows/`.

| # | Ítem | Comando | Cumplido si |
|---|------|---------|-------------|
| T1 | Lint | `npm run lint` | Código de salida 0 |
| T2 | Tests | `npx vitest run` | Código de salida 0, todos los tests pasan |
| T3 | Build | `npm run build` | Código de salida 0 (es la única verificación completa de tipos) |
| T4 (opcional salvo que el propietario lo exija) | Integridad (omitidas por diseño) | `DISPOSABLE_DATABASE_URL` definida solo para ese comando y `npx vitest run` sobre los tests de integridad | Código de salida 0 y tests ejecutados, no omitidos. Antes: comprobar el destino (host, proyecto, rama, base) sin imprimir la cadena y obtener confirmación expresa de que es desechable y distinta de desarrollo y producción. Sin esa base: NO_EJECUTADO |

Notas:

- No usar `npm test` si el script es `vitest` (modo watch, no termina). Usar `npx vitest run`, como CI.
- Registrar código de salida y resumen (archivos y tests), no la salida completa. Un fallo es FALLIDO: diagnosticar causa raíz; no desactivar reglas, saltar tests ni editar configuración para forzar el verde.
- `build` puede necesitar variables de `.env.local`; no imprimirlas.
- Tests omitidos: informar cuántos y por qué; no son FALLIDO, pero tampoco cuentan como ejecutados. Ejemplo en el template actual: 7 pruebas de integridad (`profile.service.integrity.test.ts`, I-01..I-07) se omiten salvo que `DISPOSABLE_DATABASE_URL` apunte a una base desechable, nunca a desarrollo ni producción. Sin esa base, registrarlas como NO_EJECUTADO con ese motivo.

## A14. Gate de cierre de la base técnica

Presentar la tabla con todos los ítems (A3 remotos, A8 migración, A9 superadmin, A10 arranque, A11 webhook, F1–F10, T1–T4): estado, clase de evidencia y referencia (comando + código de salida, o captura).

| Resultado | Condición |
|-----------|-----------|
| CERRADA | Validación técnica con evidencia suficiente: todos los obligatorios CUMPLIDO (EJECUTADA o REPORTADA, también los funcionales); los opcionales NO_APLICA o NO_EJECUTADO con motivo |
| ACEPTADA_POR_USUARIO | Todos los controles técnicos obligatorios CUMPLIDO y los funcionales aceptados con `CONFIRMO BASE FUNCIONAL` (evidencia DECLARADA, bajo responsabilidad del propietario). No es CERRADA |
| ABIERTA | Hay PENDIENTE, NO_EJECUTADO obligatorio o funcionales sin aceptar: listar qué falta |
| BLOQUEADA | Hay FALLIDO o un bloqueo crítico (ver "Validación rápida"): diagnóstico y decisión del usuario |

Reglas:

- Solo el skill declara el resultado, a partir de la tabla. El usuario puede aceptar controles funcionales, pero no cerrar el gate ni convertir una prueba no ejecutada en PASS técnico.
- Conservar la clase de evidencia de cada control (EJECUTADA, REPORTADA, DECLARADA); la aceptación no la cambia.
- Registrar el resultado según "Registro de validación", solo si el usuario lo autoriza; si un hook lo bloquea, no evadirlo.
- Con CERRADA o ACEPTADA_POR_USUARIO se avanza en `product-roadmap.md` sin repetir el proceso guiado, siempre que no haya bloqueos ni controles técnicos obligatorios pendientes de los que dependa la implementación. Sin ninguno de los dos, solo definición y diseño.

## Validación rápida (`validar-rapido`)

Para propietarios autónomos que configuraron el template y validan por su cuenta. Es una modalidad del mismo flujo: mismos controles A1–A13 y mismas clases de evidencia.

1. Detectar el proyecto actual (directorio con `package.json` y `.git`); si no hay, pedir la ubicación.
2. Identificar versión del template y ambiente: commit de origen (`git rev-parse HEAD`, remoto `upstream`), `package.json`, `.nvmrc`; ambiente por la rama, por el comando de destino de `bootstrap.md` (A7, muestra solo host y base) y por el tipo de clave de Clerk (`test` o `live`), que el usuario obtiene con un comando que no imprime valores.
3. Comprobaciones rápidas, no destructivas y sin leer secretos: versiones de Git, Node y npm; remotos; `node_modules`; existencia de `.env.local` e ignorado por Git (sin leerlo); archivos con credenciales en `git ls-files`; scripts de `package.json`.
4. Reutilizar evidencias: el archivo de evidencia del proyecto cuenta como REPORTADA solo si corresponde al mismo commit o si `git diff --stat` entre ambos solo toca documentación. Lint, tests y build no se ejecutan por defecto: ofrecer ejecutarlos una vez (una confirmación) si no hay evidencia reutilizable.
5. Presentar una sola lista consolidada de los controles aplicables de A1 a A13, con tipo, estado y clase de evidencia, separando:
   - **Técnicos** (no aceptables por declaración): A1, dependencias, remotos y `origin` distinto del template, seguridad de `.env.local` y de las claves, destino de las conexiones, T1–T3.
   - **Funcionales** (aceptables por el propietario): A5/A6 recursos creados, A8 migración aplicada, A9 superadmin activo, A10 arranque, A11 webhook, F1–F10.
6. El propietario indica de forma conjunta cuáles validó personalmente (por ejemplo "todos los funcionales" o "todos menos F5 y F9"). No exigir capturas ni explicaciones de los funcionales aceptados.
7. Pedir una única confirmación, escrita por el propietario: la frase `CONFIRMO BASE FUNCIONAL` o una conformidad inequívoca equivalente (ver "Conformidad directa"). Cubre únicamente los funcionales listados como "a confirmar" en ese momento.
8. Con observaciones o exclusiones, pedir solo la información pendiente de esos controles; no volver a preguntar los demás.

Bloqueos críticos (BLOQUEADA; el propietario no puede aceptarlos):

- `origin` es Template V2 PRO: su URL (fetch o push) coincide con el repositorio del template (por defecto, el de `bootstrap.md`, `next-js-template-v2`). No pedir confirmación: bloquear.
- Claves `live` o bases de producción en el entorno local.
- Credenciales versionadas, o `.env.local` no ignorado.
- Destino de conexiones distinto del previsto o compartido con otra app.
- Hooks o autorizaciones del template evadidos.

La modalidad no evade seguridad, integridad, aprobaciones SDD (`apruebo`, `autorizo gobierno`) ni autorizaciones de publicación: siguen siendo humanas y propias del template.

## Conformidad directa (`conformidad`)

El propietario confirma de forma consolidada lo que ya verificó personalmente, sin capturas, comandos ni evidencias individuales de los controles funcionales.

- Antes de listar o dictaminar, aplicar los pasos 1 a 4 de "Validación rápida": el proyecto es el directorio de trabajo actual (no pedir la ubicación si lo es) y se reutilizan las evidencias válidas del archivo de evidencia del proyecto. Con esas evidencias, los técnicos ya CUMPLIDO no se vuelven a pedir ni a ejecutar.
- Entrada: el argumento `conformidad`, o una expresión natural en cualquier momento, por ejemplo "Ya validé toda la aplicación", "Todo funciona correctamente", "Doy conformidad a la base funcional". Distinguir la **intención de avanzar** ("Quiero continuar con el MVP") de la conformidad: por sí sola no es conformidad, no se registra como tal y se resuelve con las reglas de entrada de `product-roadmap.md` según el estado de A14; combinada con una afirmación de que todo funciona ("Todo funciona, quiero continuar con el MVP"), sí es conformidad.
- Es **inequívoca** si el propietario, en primera persona, afirma que validó o que todo funciona (o nombra un subconjunto), sin condiciones ni dudas ("creo", "casi", "falta"), y no contradice lo que él mismo reportó antes. No vale para controles que reportó como fallidos o pendientes. Con una expresión inequívoca no pedir una segunda confirmación: registrar, y mostrar la lista como constancia de lo registrado (no como pregunta). Con una expresión ambigua, pedir una aclaración breve o la frase `CONFIRMO BASE FUNCIONAL`.
- No rechazar ni cuestionar una conformidad inequívoca por falta de evidencia funcional (la aplicación no corrió, no hay capturas, etapas guiadas sin completar): es responsabilidad del propietario. Solo la limitan lo que él mismo reportó como fallido o pendiente, los bloqueos críticos y los controles técnicos obligatorios sin evidencia; estos dos últimos se listan sin impedir que se registre la conformidad funcional (el dictamen queda ABIERTA o BLOQUEADA).
- Con solo el argumento `conformidad`, mostrar los controles funcionales y preguntar cuáles validó; su respuesta inequívoca es la confirmación.
- Registrar los funcionales como conformidad del usuario (clase DECLARADA, con su expresión literal y la fecha). Identificar solo los bloqueos críticos y los controles técnicos obligatorios pendientes; los demás no se vuelven a preguntar ni a probar.
- Conformidad parcial: los controles excluidos o dudosos quedan ABIERTA; al reanudar, pedir solo esos.
- Retomar: en cualquier momento el usuario puede pedir validar un control individual (por ejemplo "valida el webhook" o `validar`); su conformidad anterior sobre él pasa a pendiente hasta que haya nueva evidencia o nueva conformidad.
- Dictamen: separar siempre la validación técnica (EJECUTADA/REPORTADA) de la aceptación funcional (DECLARADA). La conformidad da ACEPTADA_POR_USUARIO, nunca CERRADA, y permite avanzar en Producto sin sustituir seguridad, integridad ni gobierno SDD.

## Registro de validación

Resumen breve con el mismo mecanismo de continuidad de A14 (archivo de evidencia en el proyecto de la app, solo con autorización; sin bases de datos ni sistemas adicionales). Campos:

- Proyecto y versión (commit del template y commit actual).
- Ambiente.
- Fecha (del sistema).
- Modalidad: guiada, rápida o conformidad directa.
- Controles verificados técnicamente, con clase de evidencia.
- Controles confirmados por el propietario (lista, su expresión literal de conformidad y fecha).
- Controles pendientes o NO_EJECUTADO.
- Dictamen A14.
- Siguiente paso recomendado.
