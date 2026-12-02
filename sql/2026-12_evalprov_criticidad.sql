-- =====================================================================
-- Evaluación de Proveedores · análisis de criticidad por rubro (RC-03) y equivalencias (dic 2026)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor,
-- ANTES de publicar el index.html que use estas tablas.
--
-- Qué hace (aditivo, no toca nada existente): crea 3 tablas VACÍAS.
--   1) compras_evalprov_crit_variables: las 15 variables del análisis (1 renglón por variable).
--   2) compras_evalprov_crit_rubros: un renglón por rubro y por revisión del análisis, con el
--      puntaje de cada variable (1 bajo, 2 medio, 3 alto) y el nivel = suma de las 15 (columna
--      generada: no se puede cargar mal). "Crítico" NO se guarda: la política dice 25 o más y
--      eso lo calcula la app (constante), así un cambio de umbral no obliga a tocar la base.
--      critico_manual permite que el Gerente de Compras decida distinto de la fórmula (con motivo).
--      Cada revisión anual se carga como renglones nuevos; la anterior queda con vigente = false.
--   3) compras_evalprov_crit_equiv: equivalencias entre el rubro del análisis de criticidad y el
--      rubro con el que se carga la evaluación (hoy son listas distintas, con nombres distintos).
--      "confirmado" distingue lo que alguien validó de lo que es solo una propuesta.
--
-- IMPORTANTE: los DATOS (puntajes, nombres de variables, equivalencias) NO van en este archivo:
-- index.html es público y el análisis de criticidad es información de negocio. Se cargan con un
-- archivo de carga inicial que se entrega por fuera del repo.
--
-- RLS: solo authenticated con sector compras (nada para anon). Lectura: todo el sector.
-- Escritura: sector compras Y administrador (compras_flag('admin')); hoy no hay un flag propio
-- del Gerente de Compras, que es quien hace este análisis según el PC-03.
--
-- Reversible:
--   drop table public.compras_evalprov_crit_equiv;
--   drop table public.compras_evalprov_crit_rubros;
--   drop table public.compras_evalprov_crit_variables;
-- =====================================================================

begin;

-- 1) Variables del análisis ------------------------------------------
create table if not exists public.compras_evalprov_crit_variables (
  nro    smallint primary key check (nro between 1 and 15),
  nombre text not null
);

-- 2) Rubros con su puntaje --------------------------------------------
create table if not exists public.compras_evalprov_crit_rubros (
  id       bigint generated always as identity primary key,
  revision text    not null,                 -- ej. 'Ver 03 · 19/07/2023'
  vigente  boolean not null default true,    -- solo una revisión vigente a la vez (lo cuida quien carga)
  tipo     text    not null,                 -- grupo del análisis (herramientas, materias primas, asesoría, servicios)
  rubro    text    not null,
  v01 smallint not null, v02 smallint not null, v03 smallint not null, v04 smallint not null, v05 smallint not null,
  v06 smallint not null, v07 smallint not null, v08 smallint not null, v09 smallint not null, v10 smallint not null,
  v11 smallint not null, v12 smallint not null, v13 smallint not null, v14 smallint not null, v15 smallint not null,
  nivel smallint generated always as (v01+v02+v03+v04+v05+v06+v07+v08+v09+v10+v11+v12+v13+v14+v15) stored,
  en_rc02         boolean,                   -- ¿figura en el listado RC-02 de proveedores críticos? (null = sin dato)
  critico_manual  boolean,                   -- null = según la fórmula; true/false = decisión del Gerente de Compras
  critico_motivo  text,                      -- obligatorio si critico_manual no es null
  actualizado_por text,
  actualizado_en  timestamptz not null default now(),
  constraint compras_evalprov_crit_rubros_uq unique (revision, tipo, rubro),
  constraint compras_evalprov_crit_rubros_vals check (
        v01 between 1 and 3 and v02 between 1 and 3 and v03 between 1 and 3 and v04 between 1 and 3 and v05 between 1 and 3
    and v06 between 1 and 3 and v07 between 1 and 3 and v08 between 1 and 3 and v09 between 1 and 3 and v10 between 1 and 3
    and v11 between 1 and 3 and v12 between 1 and 3 and v13 between 1 and 3 and v14 between 1 and 3 and v15 between 1 and 3),
  constraint compras_evalprov_crit_rubros_motivo check (critico_manual is null or btrim(coalesce(critico_motivo,'')) <> '')
);

-- 3) Equivalencias rubro del análisis <-> rubro de la evaluación -------
create table if not exists public.compras_evalprov_crit_equiv (
  id             bigint generated always as identity primary key,
  crit_rubro_id  bigint not null references public.compras_evalprov_crit_rubros(id) on delete cascade,
  rubro_eval     text   not null,            -- nombre tal como figura en las evaluaciones (compras_evalprov_rubros / histórico)
  confirmado     boolean not null default false,
  nota           text,
  actualizado_por text,
  actualizado_en  timestamptz not null default now(),
  constraint compras_evalprov_crit_equiv_uq unique (crit_rubro_id, rubro_eval)
);
create index if not exists compras_evalprov_crit_equiv_rubro_idx on public.compras_evalprov_crit_equiv (crit_rubro_id);

-- RLS (las 3 tablas, mismo esquema) ------------------------------------
do $rls$
declare t text;
begin
  foreach t in array array['compras_evalprov_crit_variables','compras_evalprov_crit_rubros','compras_evalprov_crit_equiv'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', t||'_sel', t);
    execute format('drop policy if exists %I on public.%I', t||'_ins', t);
    execute format('drop policy if exists %I on public.%I', t||'_upd', t);
    execute format('drop policy if exists %I on public.%I', t||'_del', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (public.tiene_sector('compras'::public.sector_portal))$p$, t||'_sel', t);
    execute format($p$create policy %I on public.%I for insert to authenticated with check (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'))$p$, t||'_ins', t);
    execute format($p$create policy %I on public.%I for update to authenticated using (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin')) with check (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'))$p$, t||'_upd', t);
    execute format($p$create policy %I on public.%I for delete to authenticated using (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'))$p$, t||'_del', t);
  end loop;
end
$rls$;

commit;

-- Que la API reconozca las tablas nuevas enseguida
notify pgrst, 'reload schema';

-- Control: 3 tablas, todas con RLS activa y 4 políticas cada una; datos en 0 hasta la carga inicial
select c.relname as tabla, c.relrowsecurity as rls,
       (select count(*) from pg_policies p where p.schemaname='public' and p.tablename=c.relname) as politicas
  from pg_class c
 where c.relnamespace='public'::regnamespace and c.relname like 'compras_evalprov_crit_%' and c.relkind='r'
 order by 1;
