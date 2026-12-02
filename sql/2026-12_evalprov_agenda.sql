-- =====================================================================
-- Evaluación de Proveedores · Agenda de evaluaciones pendientes (dic 2026)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor,
-- ANTES de publicar el index.html con la solapa "Agenda".
--
-- Regla de negocio: al cerrarse un proyecto, el comprador y el responsable técnico tienen 5 días
-- hábiles para evaluar a los proveedores críticos contratados en él.
--
-- Qué hace (todo aditivo):
--   1) compras_gp_proyectos.cerrado_en (timestamptz, nueva y vacía) + un trigger que la completa SOLA
--      cuando el proyecto pasa a estado 'cerrado' y la borra si se reabre. NO cambia ningún otro dato ni
--      el comportamiento de Gestión de Proyectos. Los proyectos que YA están cerrados quedan sin fecha
--      a propósito (no se inventa una): desde la Agenda se les fija la fecha uno por uno, o se dejan sin
--      seguimiento para no generar tareas vencidas viejas.
--   2) compras_evalprov_feriados: días no hábiles, cargados por una persona (no se trae ninguna lista de
--      feriados: hasta que se carguen, se cuentan solo lunes a viernes).
--   3) compras_evalprov_proy_resp: comprador y responsable técnico de cada proyecto (carga manual; a futuro
--      podría venir del alta del proyecto).
--   4) compras_evalprov_agenda_exenta: tareas eximidas de evaluar (con motivo obligatorio, quién y cuándo).
--   Las tareas en sí NO se guardan: se calculan (proyecto cerrado + proveedor crítico + falta la evaluación).
--   proyecto_id se guarda como texto, sin clave foránea (no depende del tipo de id de compras_gp_proyectos).
--
-- RLS (3 tablas nuevas): solo authenticated con sector compras (nada para anon). Lectura: todo el sector.
-- Escritura: feriados y exenciones, administrador; responsables, administrador o comprador.
--
-- Reversible:
--   drop trigger if exists compras_gp_proyectos_cerrado_en on public.compras_gp_proyectos;
--   drop function if exists public.compras_gp_proyectos_cerrado_en();
--   alter table public.compras_gp_proyectos drop column if exists cerrado_en;
--   drop table public.compras_evalprov_agenda_exenta, public.compras_evalprov_proy_resp, public.compras_evalprov_feriados;
-- =====================================================================

begin;

-- 1) Fecha de cierre automática ----------------------------------------
alter table public.compras_gp_proyectos add column if not exists cerrado_en timestamptz;

create or replace function public.compras_gp_proyectos_cerrado_en()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    if new.estado = 'cerrado' and new.cerrado_en is null then new.cerrado_en := now(); end if;
  elsif new.estado is distinct from old.estado then
    if new.estado = 'cerrado' then new.cerrado_en := now();
    elsif old.estado = 'cerrado' then new.cerrado_en := null;
    end if;
  end if;
  return new;
end
$$;

drop trigger if exists compras_gp_proyectos_cerrado_en on public.compras_gp_proyectos;
create trigger compras_gp_proyectos_cerrado_en
  before insert or update of estado on public.compras_gp_proyectos
  for each row execute function public.compras_gp_proyectos_cerrado_en();

-- 2) Feriados -----------------------------------------------------------
create table if not exists public.compras_evalprov_feriados (
  fecha           date primary key,
  descripcion     text,
  actualizado_por text,
  actualizado_en  timestamptz not null default now()
);

-- 3) Responsables por proyecto ---------------------------------------------
create table if not exists public.compras_evalprov_proy_resp (
  proyecto_id     text primary key,
  comprador       text,
  resp_tecnico    text,
  actualizado_por text,
  actualizado_en  timestamptz not null default now()
);

-- 4) Tareas eximidas -----------------------------------------------------
create table if not exists public.compras_evalprov_agenda_exenta (
  id            bigint generated always as identity primary key,
  proyecto_id   text not null,
  proveedor_cod text not null,
  area          text not null check (area in ('compras','proyectos')),
  motivo        text not null check (btrim(motivo) <> ''),
  exento_por    text,
  exento_en     timestamptz not null default now(),
  constraint compras_evalprov_agenda_exenta_uq unique (proyecto_id, proveedor_cod, area)
);

-- RLS ----------------------------------------------------------------------
do $rls$
declare
  t text;
  quien text;
begin
  foreach t in array array['compras_evalprov_feriados','compras_evalprov_proy_resp','compras_evalprov_agenda_exenta'] loop
    quien := case when t = 'compras_evalprov_proy_resp'
                  then '(public.compras_flag(''admin'') or public.compras_flag(''comprador''))'
                  else 'public.compras_flag(''admin'')' end;
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', t||'_sel', t);
    execute format('drop policy if exists %I on public.%I', t||'_ins', t);
    execute format('drop policy if exists %I on public.%I', t||'_upd', t);
    execute format('drop policy if exists %I on public.%I', t||'_del', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (public.tiene_sector('compras'::public.sector_portal))$p$, t||'_sel', t);
    execute format($p$create policy %I on public.%I for insert to authenticated with check (public.tiene_sector('compras'::public.sector_portal) and %s)$p$, t||'_ins', t, quien);
    execute format($p$create policy %I on public.%I for update to authenticated using (public.tiene_sector('compras'::public.sector_portal) and %s) with check (public.tiene_sector('compras'::public.sector_portal) and %s)$p$, t||'_upd', t, quien, quien);
    execute format($p$create policy %I on public.%I for delete to authenticated using (public.tiene_sector('compras'::public.sector_portal) and %s)$p$, t||'_del', t, quien);
  end loop;
end
$rls$;

commit;

-- Que la API reconozca lo nuevo enseguida
notify pgrst, 'reload schema';

-- Control: la columna y el trigger existen; 3 tablas con RLS activa y 4 políticas cada una
select 'columna cerrado_en' as que,
       (select count(*) from information_schema.columns where table_schema='public' and table_name='compras_gp_proyectos' and column_name='cerrado_en')::text as resultado
union all
select 'trigger de cierre',
       (select count(*) from pg_trigger where tgname='compras_gp_proyectos_cerrado_en' and not tgisinternal)::text
union all
select 'tabla ' || c.relname,
       'rls=' || c.relrowsecurity::text || ' · políticas=' || (select count(*) from pg_policies p where p.schemaname='public' and p.tablename=c.relname)::text
  from pg_class c
 where c.relnamespace='public'::regnamespace and c.relkind='r'
   and c.relname in ('compras_evalprov_feriados','compras_evalprov_proy_resp','compras_evalprov_agenda_exenta')
 order by 1;
