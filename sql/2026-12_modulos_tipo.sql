-- =====================================================================
-- Tipo de cada módulo para el mantenimiento: reefer o módulo (dic 2026)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor, ANTES de publicar el index.html.
--
-- Para qué: al guardar una OG, la app avisa si un renglón de mantenimiento tiene un reefer clasificado como
-- MANMOD (mantenimiento módulo) o un módulo como MANTRF/MANREF. El tipo NO sale de la letra del código (R…/M…):
-- un reefer que se alquila como pañol pasa a ser módulo. Se define por serie (la patente), según cómo se factura
-- el alquiler (cuenta contable de ventas 41000003 = reefer, 41000002 = módulo), y lo puede cambiar el admin en
-- Diccionarios → Módulos.
-- Tabla aparte de compras_series_activas para que la sincronización con Tango no lo pise.
-- La carga inicial (qué serie es qué) va en un SQL aparte que NO se sube al repo (datos de negocio).
--
-- RLS: lee el sector compras; escribe sector compras + admin (compras_flag('admin')). Nada para anon.
--
-- Reversible:
--   drop table if exists public.compras_modulos_tipo;
-- =====================================================================

begin;

create table if not exists public.compras_modulos_tipo (
  serie           text primary key,            -- serie (patente) tal como figura en Tango, ej. 'SUDU 477340-9'
  tipo            text not null check (tipo in ('reefer','modulo')),
  actualizado_por text,
  actualizado_en  timestamptz not null default now()
);

alter table public.compras_modulos_tipo enable row level security;

drop policy if exists compras_modulos_tipo_sel on public.compras_modulos_tipo;
drop policy if exists compras_modulos_tipo_ins on public.compras_modulos_tipo;
drop policy if exists compras_modulos_tipo_upd on public.compras_modulos_tipo;
drop policy if exists compras_modulos_tipo_del on public.compras_modulos_tipo;
create policy compras_modulos_tipo_sel on public.compras_modulos_tipo for select to authenticated
  using (public.tiene_sector('compras'::public.sector_portal));
create policy compras_modulos_tipo_ins on public.compras_modulos_tipo for insert to authenticated
  with check (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'));
create policy compras_modulos_tipo_upd on public.compras_modulos_tipo for update to authenticated
  using (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'))
  with check (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'));
create policy compras_modulos_tipo_del on public.compras_modulos_tipo for delete to authenticated
  using (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'));

grant select, insert, update, delete on public.compras_modulos_tipo to authenticated;

commit;

-- Verificación: la tabla con RLS activo y sus 4 policies
select c.relname as tabla, c.relrowsecurity as rls,
       (select count(*) from pg_policies p where p.schemaname='public' and p.tablename=c.relname) as policies
from pg_class c where c.relnamespace='public'::regnamespace and c.relname='compras_modulos_tipo';
