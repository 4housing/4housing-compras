# 4housing-compras — Contexto del proyecto

App interna de **Compras y Operaciones** de 4housing (compras, tesorería, depósito,
pañol, herramientas, mantenimiento, stock). Parte del portal unificado 4housing.

## Stack

- **Frontend:** un solo archivo `index.html` (HTML/CSS/JS vanilla, sin frameworks).
  Acceso a datos por **REST crudo** con wrappers propios (`sbFetch` / `sbFetchAll`),
  no con el query builder de supabase-js. Renombrar tablas = buscar strings de URL
  (`sbFetch('/compras_...')`), no `.from()`.
- **Hosting:** GitHub Pages, org `4housing`, repo `4housing-compras`.
  URL: https://4housing.github.io/4housing-compras/
- **Backend:** Supabase **unificado** del portal → proyecto `wcpkpwxhqdcdljfwzcmy` (wcpk).
  Login **Microsoft (Azure)** vía Supabase Auth. El ref/URL del proyecto es lo que
  usa la app (no el nombre visible del proyecto).
- **Storage:** bucket privado **`facturas`** (subida con token del usuario, descarga
  con URL firmada). Policies: sector compras.

## Datos y acceso (migración sept 2026 desde el proyecto viejo aaqp)

- Todas las tablas tienen prefijo **`compras_`** (ej. `compras_ogs`, `compras_pagos`,
  `compras_proveedores`, `compras_articulos`, `compras_stock_saldos`, …).
- **RLS por sector:** todas gateadas con `tiene_sector('compras')`. Las 4 tablas de
  referencia (`compras_usd_diario`, `compras_usd_diario_oficial`, `compras_idx_facpce`,
  `compras_clasif_renglon`) además son legibles por el sector `eerr`.
- **Control de acceso propio** de la app: `compras_usuarios_autorizados` (flags
  `es_comprador` / `es_tesorero` / `es_certificador` / `ve_confidencial` / `es_admin`).
  Encima está la compuerta de sector del portal. Helper SQL `compras_flag('...')`.
  **Pendiente:** unificar este modelo de roles con el del portal (a definir con Mica/Pablo).
- Datos confidenciales (cuentas, aux_*) solo los ve quien tiene `ve_confidencial`;
  caja/pagos solo los edita `es_tesorero`.

## ⚠ Cálculos copiados en el conector de Claude (4housing Apps)

El conector MCP del portal (`4housing/portal`, `supabase/functions/conector-4housing/`) tiene
**copias** de cálculos de esta app, para que Claude dé los mismos números que la pantalla:

- `compras_gp.ts` → foto **económica** de Gestión de Proyectos (comprado vs presupuesto):
  `gpAgregado`, `gpTotEf`, `gpImputar`, `gpOGsDelProyecto`, `gpOGPartes`, `gpOGArs`, `gpTcDia`,
  `gpTrasNetoCompras`, `gpEstadoSeccion`, `COSTEO_NEW_OPC`, `itemTotal`, `ogTotal`, cierres, moneda.
- `compras_fin.ts` → foto **financiera** de OGs: `certMonto`, `ogAcumMonto`, `ogLiberado`,
  `ogPagadoPct`/`ogPagadoMonto`, `ogMaxPagable`/`ogPendPagoMonto`, `ogArmadoMonto`, `ogEstado`,
  `ogPesosPagados`, `pagoMontoOG`, `asientoRepartoRenglones`, `pgPagadoRenglon`, `pgLiberadoRenglon`,
  `_asiPctPago`/`_asiPctGasto`, `_pgBonifOG`.

**Si cambiás cualquiera de esas funciones (o qué cuenta como comprado / certificado / pagado),
avisá para actualizar también el conector** — si no, Claude va a dar números distintos a la app.
Copias tomadas del commit `33f8945` (2026-11-18). El encabezado de cada archivo del conector
lista las funciones de origen.

## Reglas de trabajo — NO NEGOCIABLES

> **Criterio, no candado.** Estas reglas son el default. Se pueden saltar si el dueño
> de la decisión (Pablo) lo resuelve explícitamente — pero Claude debe **advertir ANTES**,
> con claridad, que la acción incumple tal regla y qué riesgo tiene, y esperar el OK.
> Claude nunca rompe una regla por su cuenta ni en silencio.

1. **No romper lo que ya funciona.** Preferí agregar antes que modificar. Si tocás
   código compartido, `grep` de todos los usos primero. Probá lo que tocaste, no solo
   lo que agregaste.
2. **SQL nunca se ejecuta solo.** Se entrega como `.sql` y lo corre una persona a mano
   en el SQL Editor de Supabase. Sin escritura directa a producción salvo autorización puntual.
3. **Orden de deploy:** primero el SQL (si agrega tablas/columnas), después el HTML.
4. **RLS siempre `authenticated`, nunca `anon`.** Toda tabla nueva con compuerta de
   sector (`tiene_sector('compras')`).
5. **Secretos nunca en `index.html`** (es público). anon/publishable es pública por
   diseño; tokens y service keys, jamás.
6. **Validá el JS con `node --check`** antes de terminar (valida sintaxis, no
   comportamiento: si tocaste algo existente, verificá que siga andando).
7. **Cambios incrementales y aditivos:** una feature por PR, chico y reversible.
8. **Decisiones estructurales se cierran antes de codear.**
9. **Git:** `git pull` antes de empezar; ramas por feature + PR o coordinar antes de
   tocar el `index.html`; commits chicos, descriptivos, en español. Tras `stash pop`/merge,
   chequeá que no queden marcadores de conflicto (`<<<<<<<`) antes de commitear.
10. **Nombres de tablas por sector:** `compras_` acá; el resto `fhcomercial_`,
    `labocomercial_`, `diseno_`, `planificacion_`, `eerr_`, `logistica_`. `core_` reservado.
11. **Datos de negocio nunca al repo público** (dumps `.sql` gitignoreados).
12. **Diagnosticar con evidencia** (`grep`/`diff`), no adivinar. Reportar resultados
    con fidelidad: si algo falla o se saltó, decirlo con la salida real.

- **Instructivo:** la solapa «Instructivo» de Compras (`comprasGuia()` en `index.html`) tiene texto fijo. Todo cambio que modifique cómo se usa la pantalla (botones, campos, estados, permisos, circuito, pedido de pago de FAC de UY) tiene que actualizar `comprasGuia()` en el mismo commit.
  Lo mismo si se agrega/quita una sección del menú, cambian los permisos o cambia el circuito de pago:
  la parte general (`cgGeneral()`: «Permisos», «Mapa de secciones», «Del pedido al pago») vive en la misma solapa.

## Tablas — siempre así (pedido de Mica)

Toda tabla nueva (o que se toque) en cualquier app del portal lleva:
- **Columnas redimensionables a mano.** En Compras sale solo con `class="grid"` (colResize + MutationObserver;
  el ancho queda guardado por usuario en `compras_ui_prefs`).
- **Botón "Auto-ajustar columnas"** (`tblAutofit('#idTabla')`): vuelve al ancho natural.
- **Filtros tipo Excel por columna** (`xlfRegister` + `xlfTh`, con rango de fechas `'__fecha__'` donde haya fecha)
  y "Limpiar filtros" (`xlfClearAllBtn`).
- **Títulos centrados en alto y ancho** (en `.grid` ya lo hace el CSS de `table.grid th`).
- **Ordenar por columna**: clic en el título (1º ascendente, 2º descendente; ▲/▼ en el título). En Solicitudes de pago:
  `_spTh` + `_spOrdenar` (el ▾ del filtro y el borde de ajuste no ordenan).
- **Comentarios/historial**: siempre con usuario, fecha y hora (`_spCuando`).

## Cómo entregar

- HTML/JS: archivo completo actualizado, validado con `node --check`.
- SQL: archivo `.sql` separado; nunca ejecutado contra producción sin que lo revise y
  corra una persona.
