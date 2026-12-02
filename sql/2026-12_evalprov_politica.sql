-- =====================================================================
-- Evaluación de Proveedores · solapa "Política" (dic 2026)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor,
-- ANTES de publicar el index.html que trae la solapa "Política".
--
-- Qué hace (aditivo, no toca nada existente):
--   Crea compras_evalprov_politica: un renglón por sección del resumen de la política PC-03
--   (más las "notas" de puntos pendientes de revisar). El TEXTO no va en el HTML ni en este
--   archivo: index.html es público (GitHub Pages) y el PC-03 se declara confidencial. El
--   contenido se carga aparte (archivo de carga inicial que se entrega por fuera del repo) y
--   después se mantiene desde la propia solapa (botón Editar, solo administradores).
--
-- RLS: solo authenticated con sector compras (nada para anon). Lectura: todo el sector.
-- Escritura (alta / edición / baja): sector compras Y administrador (compras_flag('admin')),
-- exigido también en la base y no solo en la pantalla.
--
-- Reversible:
--   drop table public.compras_evalprov_politica;
-- =====================================================================

begin;

create table if not exists public.compras_evalprov_politica (
  id             bigint generated always as identity primary key,
  orden          integer     not null default 0,
  tipo           text        not null default 'politica' check (tipo in ('politica','nota')),
  titulo         text        not null,
  cuerpo         text        not null default '',
  actualizado_por text,
  actualizado_en  timestamptz not null default now()
);

alter table public.compras_evalprov_politica enable row level security;
revoke all on public.compras_evalprov_politica from anon;
grant select, insert, update, delete on public.compras_evalprov_politica to authenticated;

drop policy if exists compras_evalprov_politica_sel on public.compras_evalprov_politica;
drop policy if exists compras_evalprov_politica_ins on public.compras_evalprov_politica;
drop policy if exists compras_evalprov_politica_upd on public.compras_evalprov_politica;
drop policy if exists compras_evalprov_politica_del on public.compras_evalprov_politica;

create policy compras_evalprov_politica_sel on public.compras_evalprov_politica
  for select to authenticated
  using (public.tiene_sector('compras'::public.sector_portal));

create policy compras_evalprov_politica_ins on public.compras_evalprov_politica
  for insert to authenticated
  with check (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'));

create policy compras_evalprov_politica_upd on public.compras_evalprov_politica
  for update to authenticated
  using      (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'))
  with check (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'));

create policy compras_evalprov_politica_del on public.compras_evalprov_politica
  for delete to authenticated
  using (public.tiene_sector('compras'::public.sector_portal) and public.compras_flag('admin'));

commit;

-- Que la API reconozca la tabla nueva enseguida
notify pgrst, 'reload schema';

-- Control: debería devolver 0 filas hasta cargar el contenido inicial
select count(*) as secciones from public.compras_evalprov_politica;
