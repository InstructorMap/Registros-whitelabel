# Entrega P1 — Paquete piloto de Paperclip

Estado: configuración portable, no instalada ni ejecutada. No es una migración de producción.

## Arquitectura
ARM sigue siendo fuente de verdad de proyectos, permisos, cola, límites y evidencias. Su ciclo REMAEP ya coordina los siete agentes y evita duplicados. Paperclip se evalúa como runtime separado, no como segundo programador de tareas de producción. El worker actual exige OIDC del workflow GitHub autorizado; no reutilizar ese endpoint desde Paperclip ni relajar su autorización. Una integración posterior necesitará un contrato mínimo autenticado, idempotencia, aprobaciones y mecanismo de parada, sin service-role en agentes.

## Prueba de instalación
1. Usar un host propio persistente (PC o servidor aislado), Node.js >=24.11, Python 3 y Codex CLI. Instalar una versión de Paperclip revisada y fijada; la documentación consultada corresponde al commit d3d362864e979eafc6921b4a6a177e4e8ecd3f16. No publicar el modo local sin autenticación. No usar credenciales de producción.
2. Autenticar Codex mediante el inicio de sesión oficial con ChatGPT en ese host; verificar límites de la suscripción y no configurar fallback de pago. Nunca copiar auth.json al repositorio. El conector de este chat no se transfiere a Paperclip.
3. En la instancia iniciada, desde una copia local del repositorio: `paperclipai company import ./arm/paperclip-pilot --target new --dry-run`. Si la CLI se ejecuta mediante npx, anteponer `npx` con la versión instalada. Revisar siete agentes, proyecto, jerarquía y adaptadores. La especificación upstream usa AGENTS.md; revisar que el importador de la versión elegida lo reconozca.
4. Aplicar por la interfaz Import con **Start imported agents and routines paused** activado. Confirmar visualmente los siete agentes pausados, sin rutinas, sin tareas asignadas y sin integraciones reales. Verificar el adaptador Codex y ejecutar su prueba de entorno. No habilitar acceso sin supervisión ni desactivar el sandbox.
5. Activar únicamente RÉGULUS para una tarea sintética manual y reversible. Luego incorporar los otros agentes de uno en uno. Registrar evidencias y comprobar ausencia de gasto incremental y acciones externas. Si se supera un límite, parar.

## Criterios de aceptación
- Vista previa de importación correcta, siete agentes y un proyecto, cero rutinas y cero tareas automáticas.
- Inicio de sesión Codex válido, sin API key de OpenAI y sin cobros adicionales comprobados para la prueba.
- Un resultado verificable por agente; dependencias y auditoría correctas; cero cambios o mensajes en producción.
- Parada y reanudación manual verificadas. No activar un segundo scheduler hasta diseñar la exclusión mutua con ARM.

## Referencias
- https://github.com/paperclipai/paperclip/blob/d3d362864e979eafc6921b4a6a177e4e8ecd3f16/docs/companies/companies-spec.md
- https://github.com/paperclipai/paperclip/blob/d3d362864e979eafc6921b4a6a177e4e8ecd3f16/docs/guides/board-operator/importing-and-exporting.md
- https://github.com/paperclipai/paperclip/blob/d3d362864e979eafc6921b4a6a177e4e8ecd3f16/docs/adapters/codex-local.md
