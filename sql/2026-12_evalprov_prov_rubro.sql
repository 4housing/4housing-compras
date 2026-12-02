-- =====================================================================
-- Evaluación de Proveedores · clasificación de proveedores por rubro (dic 2026)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor,
-- DESPUÉS de sql/2026-12_evalprov_criticidad.sql (esta tabla referencia a compras_evalprov_crit_rubros)
-- y ANTES de publicar el index.html con la solapa "Clasificar proveedores".
--
-- Qué hace (aditivo, no toca nada existente): crea 1 tabla VACÍA.
--   compras_evalprov_prov_rubro: qué rubro(s) provee cada proveedor. Un proveedor puede tener varios.
--   La criticidad del proveedor NO se guarda: sale del rubro (crit_rubro_id -> nivel / critico_manual).
--   - crit_rubro_id: rubro del análisis de criticidad (RC-03).
--   - rubro_texto:  solo cuando el rubro NO está en el análisis (PC-03: "otros proveedores" hasta que
--                   el Gerente de Compras lo incorpore). Una fila lleva uno u otro, nunca los dos.
--   - origen: 'manual' (lo eligió una persona) o 'evaluaciones' (sugerido a partir de evaluaciones previas).
--   proveedor_cod se guarda como texto, igual que en las evaluaciones (sin FK a compras_proveedores:
--   así no cambia la regla de "eliminar proveedor", que solo mira OG y solicitudes de pago).
--   Un rubro del análisis con proveedores asignados no se puede borrar (on delete restrict).
--
-- RLS: solo authenticated con sector compras (nada para anon). Lectura: todo el sector.
-- Escritura: sector compras Y (administrador o comprador): son quienes clasifican a sus proveedores.
--
-- Reversible:  drop table public.compras_evalprov_prov_rubro;
-- =====================================================================

begin;

create table if not exists public.compras_evalprov_prov_rubro (
  id              bigint generated always as identity primary key,
  proveedor_cod   text    not null,
  crit_rubro_id   bigint  references public.compras_evalprov_crit_rubros(id) on delete restrict,
  rubro_texto     text,
  origen          text    not null default 'manual' check (origen in ('manual','evaluaciones')),
  nota            text,
  actualizado_por text,
  actualizado_en  timestamptz not null default now(),
  constraint compras_evalprov_prov_rubro_uno_u_otro
    check ((crit_rubro_id is not null) <> (btrim(coalesce(rubro_texto,'')) <> ''))
);

-- Un proveedor no repite el mismo rubro (ni el mismo texto, sin distinguir mayúsculas)
create unique index if not exists compras_evalprov_prov_rubro_uq
  on public.compras_evalprov_prov_rubro (proveedor_cod, coalesce(crit_rubro_id, 0), lower(btrim(coalesce(rubro_texto, ''))));
create index if not exists compras_evalprov_prov_rubro_prov_idx on public.compras_evalprov_prov_rubro (proveedor_cod);

alter table public.compras_evalprov_prov_rubro enable row level security;
revoke all on public.compras_evalprov_prov_rubro from anon;
grant select, insert, update, delete on public.compras_evalprov_prov_rubro to authenticated;

drop policy if exists compras_evalprov_prov_rubro_sel on public.compras_evalprov_prov_rubro;
drop policy if exists compras_evalprov_prov_rubro_ins on public.compras_evalprov_prov_rubro;
drop policy if exists compras_evalprov_prov_rubro_upd on public.compras_evalprov_prov_rubro;
drop policy if exists compras_evalprov_prov_rubro_del on public.compras_evalprov_prov_rubro;

create policy compras_evalprov_prov_rubro_sel on public.compras_evalprov_prov_rubro
  for select to authenticated
  using (public.tiene_sector('compras'::public.sector_portal));

create policy compras_evalprov_prov_rubro_ins on public.compras_evalprov_prov_rubro
  for insert to authenticated
  with check (public.tiene_sector('compras'::public.sector_portal) and (public.compras_flag('admin') or public.compras_flag('comprador')));

create policy compras_evalprov_prov_rubro_upd on public.compras_evalprov_prov_rubro
  for update to authenticated
  using      (public.tiene_sector('compras'::public.sector_portal) and (public.compras_flag('admin') or public.compras_flag('comprador')))
  with check (public.tiene_sector('compras'::public.sector_portal) and (public.compras_flag('admin') or public.compras_flag('comprador')));

create policy compras_evalprov_prov_rubro_del on public.compras_evalprov_prov_rubro
  for delete to authenticated
  using (public.tiene_sector('compras'::public.sector_portal) and (public.compras_flag('admin') or public.compras_flag('comprador')));

commit;

-- Que la API reconozca la tabla nueva enseguida
notify pgrst, 'reload schema';

-- Control: la tabla existe con RLS activa y 4 políticas; filas = 0 hasta que se clasifique
select c.relname as tabla, c.relrowsecurity as rls,
       (select count(*) from pg_policies p where p.schemaname='public' and p.tablename=c.relname) as politicas,
       (select count(*) from public.compras_evalprov_prov_rubro) as filas
  from pg_class c
 where c.relnamespace='public'::regnamespace and c.relname='compras_evalprov_prov_rubro';
