# Seguimiento de trámites · entrega 6.3

## Estado de la implementación
Migración aplicada en Registros White Label: `20261210011550_wl_tracking_authorized_status_service`.

El servicio de base de datos está restringido al rol de servidor. No se concede ejecución a los roles anon ni authenticated. La consulta contempla únicamente estados generales de expedientes activos con consentimiento de publicación verificado, no revocado y con versión tracking-dni-v1. Los expedientes eliminados no se incluyen.

## Verificación
- Permisos de ejecución de anon y authenticated: denegados.
- Permiso de ejecución de service_role: concedido.
- Entrada inválida: rechazada.
- Tenant sintético inexistente: respuesta no disponible.
- Límite de cinco consultas por cliente y ventana: sexta consulta limitada.
- Pruebas aisladas revertidas; sin cambios en expedientes.
- Autorizaciones verificadas vigentes al momento de la prueba: 0.

## Bloqueo de liberación
El servicio HTTP público no fue desplegado. El formulario público conserva el mecanismo privado anterior. No se debe habilitar la consulta por DNI ni presentar esta entrega como liberada hasta completar una revisión de seguridad, la administración de consentimientos acreditados y las pruebas del servicio público. No se ha autorizado retrospectivamente ningún expediente.
