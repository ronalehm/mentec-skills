# Roadmap de producto (Bloque B)

Roadmap oficial: cuatro fases. Las subetapas B1–B6 ordenan el trabajo dentro de cada fase y no la sustituyen.

| Fase | Subetapas |
|------|-----------|
| 1. Definición del producto | B1 Idea, B2 MVP |
| 2. Diseño y arquitectura | B3 Diseño funcional y técnico |
| 3. Construcción con IA | B4 Construcción |
| 4. Validación y lanzamiento | B5 Validación, B6 Lanzamiento |

## Reglas

- Entrada: con A14 CERRADA o ACEPTADA_POR_USUARIO, todas las fases, sin repetir el proceso guiado, siempre que no haya bloqueos ni controles técnicos obligatorios pendientes de los que dependa lo que se implementa; la aceptación del propietario no sustituye controles técnicos, de seguridad, SDD ni de publicación. Con otro resultado, se puede avanzar en las Fases 1 y 2 (definición y diseño), pero no implementar funcionalidades (Fase 3) que dependan de controles técnicos pendientes (autenticación, base de datos, webhooks, validación técnica). Ninguna excepción puede evadir seguridad, integridad de datos ni las autorizaciones SDD del template; el usuario no puede dispensarlas.
- Una fase por vez; cada una termina con un entregable confirmado por el propietario del producto.
- Dos cosas distintas: construir la aplicación usando IA (el método de este skill) y desarrollar funcionalidades de IA dentro del producto. Las segundas son opcionales y solo se incluyen si responden a una necesidad real del usuario del producto (Fase 1), con su propio criterio de éxito, riesgos (datos, costo, errores del modelo) y secretos del proveedor fuera del chat.
- Este skill define el qué y el orden. El template ejecuta el cómo con sus agentes y su gobierno (`CLAUDE.md`, `docs/SETUP.md`, `.claude/agents/`): leerlos de la app instalada, no copiarlos ni sustituirlos.
- Nunca aprobar specs ni escribir `apruebo docs/specs/<slug>.md` ni `autorizo gobierno ...`; es decisión humana, con la firma que exija el template. No evadir hooks.
- Preguntar solo lo faltante. Documentar decisiones en el repositorio de la app, no en este.

## Fase 1. Definición del producto

- B1 Idea: problema, usuario objetivo, propuesta de valor.
- B2 MVP: funcionalidades priorizadas, alcance mínimo, no-objetivos, criterios de éxito medibles.

Conducir con una pregunta por turno, en este orden: problema, usuario objetivo, propuesta de valor, funcionalidades candidatas, priorización (imprescindible / después), límites del MVP, criterios de éxito. No inventar respuestas: lo no definido queda como pregunta abierta.

Entregable: **Product Brief** de una página, confirmado por el propietario, con estas secciones: Problema, Usuario objetivo, Propuesta de valor, Funcionalidades priorizadas, Alcance del MVP y fuera de alcance, Criterios de éxito, Preguntas abiertas. Guardarlo en el repositorio de la app (por ejemplo `docs/product-brief.md`) solo con autorización del usuario; si un hook lo bloquea, no evadirlo y entregar el texto para que lo guarde el propietario.

Traspaso a SDD: el Product Brief no es una spec. Al cerrar la Fase 1 (y la 2), cada incremento se entrega como pedido al flujo del template (`claude --agent orchestrator`); las specs las escribe el agente `spec` en estado borrador y las aprueba el usuario. Este skill no escribe specs ni aprueba nada.

## Fase 2. Diseño y arquitectura

- B3: flujos y pantallas clave, roles y datos necesarios, módulos del dominio, reutilización de lo que ya ofrece el template y shadcn/ui, riesgos técnicos.

Entregable: historias de usuario con criterios de aceptación, agrupadas en incrementos alcanzables (cada uno cabe en una spec del template). Sin código en esta fase.

## Fase 3. Construcción con IA

- B4: por cada incremento, indicar al usuario que abra el flujo del template (`claude --agent orchestrator`, hilo principal) con el incremento como pedido. El orquestador clasifica el pedido y coordina `spec`, `developer` y `reviewer`.
- Puntos humanos obligatorios del template: revisión y aprobación de la spec, y autorización de gobierno cuando aplique.
- Tras cada incremento, comprobar A13 (lint, tests, build). Reutilizar las verificaciones válidas que el `reviewer` ya ejecutó sobre esta misma versión (mismo commit o mismo diff, sin cambios posteriores) y citarlas como evidencia; ejecutar solo las que falten o las que cambios posteriores hayan invalidado. No repetir pruebas sin una razón registrada.

Entregable: incrementos implementados, con spec aprobada por el usuario, revisión del `reviewer` y A13 en verde.

## Fase 4. Validación y lanzamiento

- B5 Validación: pruebas funcionales con el agente `product` del template (`claude --agent product`), según su catálogo y su paquete de evidencias; comparar contra los criterios de la Fase 1 y 2.
- B6 Lanzamiento: proyecto Vercel propio, ambientes y claves de producción separados de desarrollo (Clerk y Neon de producción), variables cargadas por el propietario, migración de producción solo con autorización explícita, sin Quick Tunnel; webhook definitivo en el dominio real.

Entregable: informe de validación, MVP publicado y plan de seguimiento. Publicar solo con autorización humana explícita.

## Reanudación (opción 5)

Leer estado del repositorio de la app (specs y su estado, evidencias, ramas, historial), ubicar la fase y la subetapa vigentes y proponer el siguiente incremento.
