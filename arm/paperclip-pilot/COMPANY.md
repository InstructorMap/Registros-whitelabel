---
schema: agentcompanies/v1
kind: company
slug: asari-arm-pilot
name: ASARI ARM - Piloto aislado
description: Evaluación controlada de Paperclip como motor de ejecución de agentes para REMAEP.
version: 0.1.0
---

# Objetivo

Evaluar coordinación, trazabilidad y ejecución mediante Codex autenticado en el host, sin cambiar ARM operativo. ARM conserva su cola, políticas, aprobaciones y datos.

## Límites del piloto

Trabajar solo en una instancia separada de Paperclip con datos de prueba. No acceder a credenciales, información privada, bases de producción, ni escribir en GitHub o Supabase. No ejecutar envíos, pagos, publicaciones ni acciones comerciales reales. No activar automatizaciones. Si falta una fuente, permiso, capacidad o presupuesto, detener la tarea y reportarlo. Toda salida es una propuesta para revisión humana; nunca afirmar que una acción externa se realizó sin evidencia.
