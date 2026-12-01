# CN-900 Caso ficticio de prueba L4 (versión 2, reemplazo autorizado) — Conciliación de cobranzas

> Documento ficticio usado solo por las pruebas del motor de conservación L4.
> No describe a ninguna organización ni persona real.
> Estas cifras son invariantes del conocimiento previamente registrado, no resultados económicos comprobados.

## Contexto

<!-- L4:CTX-001 -->
El área de cobranzas de una empresa ficticia concilia manualmente los depósitos bancarios
contra las facturas emitidas, usando hojas de cálculo descargadas cada mañana.
El proceso depende de dos analistas y se retrasa al cierre de mes.
<!-- /L4 -->

## Roles

<!-- L4:CTX-002 -->
Roles involucrados: analista de cobranzas (ejecuta la conciliación), jefe de tesorería
(aprueba diferencias) y contador general (registra los ajustes contables).
<!-- /L4 -->

## Decisiones

<!-- L4:DEC-001 status=reemplazado replacedBy=DEC-002 authorization=AUT-900 -->
Se decide automatizar primero la lectura de extractos bancarios y dejar la aprobación de diferencias en manos del jefe de tesorería.
<!-- /L4 -->

<!-- L4:DEC-002 -->
Se decide automatizar la lectura de extractos bancarios y el cruce con facturas; la aprobación de diferencias sigue en manos del jefe de tesorería.
<!-- /L4 -->

## Reglas de negocio

<!-- L4:REG-001 -->
Toda diferencia mayor a S/ 50 entre depósito y factura requiere aprobación del jefe de tesorería.
Ninguna diferencia se ajusta automáticamente.
<!-- /L4 -->

## Flujo de negocio

<!-- L4:FUN-001 -->
1. Descargar extractos bancarios.
2. Cruzar depósitos con facturas abiertas.
3. Marcar coincidencias exactas como conciliadas.
4. Enviar diferencias al jefe de tesorería para su aprobación.
<!-- /L4 -->

## Datos registrados

<!-- L4:DAT-001 value=87.5 unit=% context="reducción objetivo del tiempo de conciliación" -->
Reducción objetivo de 87.5% del tiempo de conciliación.
<!-- /L4 -->

<!-- L4:DAT-002 value=350 unit=horas context="horas anuales potenciales liberadas" -->
350 horas anuales potenciales liberadas.
<!-- /L4 -->

<!-- L4:DAT-003 value=2450 unit=S/ context="costo de operación anual" -->
S/ 2,450 de operación anual.
<!-- /L4 -->

<!-- L4:DAT-004 value=4450 unit=S/ context="costo del primer año" -->
S/ 4,450 de costo del primer año.
<!-- /L4 -->

<!-- L4:DAT-005 value=9350 unit=S/ context="costo a tres años" -->
S/ 9,350 de costo a tres años.
<!-- /L4 -->

## Restricciones

<!-- L4:RES-001 -->
No se otorga acceso de escritura al sistema contable; la solución solo lee extractos y facturas.
<!-- /L4 -->

## Evidencias de aprobación

<!-- L4:APR-001 -->
Acta ficticia de revisión del caso firmada por el jefe de tesorería (registro de prueba, sin validez real).
<!-- /L4 -->
