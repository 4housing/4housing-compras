-- =====================================================================
-- OG de Uruguay con / sin FAC (dic 2026) — etapa 1 (tablas de Compras)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor, ANTES de la etapa 2
-- (4housing-adminfin/sql/2026-12_og_uruguay_fac_finanzas.sql) y ANTES de publicar el index.html de Compras.
--
-- Qué hace (decidido con Micaela):
--   1) compras_ogs.uy_fac: al crear la OG se informa si es de Uruguay: 'no' | 'con' (con FAC) | 'sin' (sin FAC).
--      Vacío = OG anterior a este cambio.
--   2) compras_solicitudes_pago: la FAC de Uruguay puede estar en $U. La OG sigue SOLO en US$: el pedido guarda en
--      `monto` / `iva` el equivalente en US$ (calculado con el TC que escribe el comprador) y, aparte, los importes
--      originales del CFE en $U (total_fac, iva_fac), la moneda de la factura (moneda_fac) y el TC usado (tc_uyu).
--   3) Nuevo tipo de pedido 'factura_uy': la FAC se carga y se manda a Administración para registrarla en Contabilidad
--      UY, pero NO se pide transferencia (se paga con la caja en US$ de Tesorería, por el circuito normal de pagos).
-- No crea tablas ni cambia policies.
--
-- Reversible:
--   alter table public.compras_ogs drop constraint if exists compras_ogs_uy_fac_chk;
--   alter table public.compras_ogs drop column if exists uy_fac;
--   alter table public.compras_solicitudes_pago drop constraint if exists compras_solicitudes_pago_tipo_chk;
--   alter table public.compras_solicitudes_pago add constraint compras_solicitudes_pago_tipo_chk check (tipo in ('tango','transferencia_uy'));
--   alter table public.compras_solicitudes_pago drop column if exists moneda_fac, drop column if exists total_fac,
--     drop column if exists iva_fac, drop column if exists tc_uyu;
--   (antes, borrar o cambiar de tipo los pedidos 'factura_uy' que existan)
-- =====================================================================

begin;

alter table public.compras_ogs add column if not exists uy_fac text;
alter table public.compras_ogs drop constraint if exists compras_ogs_uy_fac_chk;
alter table public.compras_ogs add constraint compras_ogs_uy_fac_chk check (uy_fac is null or uy_fac in ('no','con','sin'));

alter table public.compras_solicitudes_pago
  add column if not exists moneda_fac text,      -- moneda de la factura (CFE): USD | UYU
  add column if not exists total_fac  numeric,   -- total del CFE en su moneda (si es UYU, en $U)
  add column if not exists iva_fac    numeric,   -- IVA del CFE en su moneda
  add column if not exists tc_uyu     numeric;   -- $U por US$ que escribió el comprador (solo si la factura es en $U)
alter table public.compras_solicitudes_pago drop constraint if exists compras_solicitudes_pago_moneda_fac_chk;
alter table public.compras_solicitudes_pago
  add constraint compras_solicitudes_pago_moneda_fac_chk check (moneda_fac is null or moneda_fac in ('USD','UYU'));
alter table public.compras_solicitudes_pago drop constraint if exists compras_solicitudes_pago_tipo_chk;
alter table public.compras_solicitudes_pago
  add constraint compras_solicitudes_pago_tipo_chk check (tipo in ('tango','transferencia_uy','factura_uy'));

commit;

-- Verificación: tienen que aparecer las 5 columnas
select table_name, column_name, data_type from information_schema.columns
where table_schema = 'public'
  and ((table_name = 'compras_ogs' and column_name = 'uy_fac')
    or (table_name = 'compras_solicitudes_pago' and column_name in ('moneda_fac','total_fac','iva_fac','tc_uyu')))
order by 1, 2;
