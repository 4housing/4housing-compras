-- =====================================================================
-- Proveedores de Uruguay compartidos entre Compras y Administración y Finanzas (dic 2026)
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor, ANTES de publicar el index.html de Compras
-- (y el de adminfin) que traen la columna «País» y la validación de duplicados.
-- Orden: 1) sql/2026-12_proveedores_uy_alta_seed.sql (BARMAL y WILSON en el diccionario UY), 2) ESTE.
--
-- Pedido de Micaela: que los proveedores de Uruguay no se repitan, que si se cargan en Compras o en Administración
-- se comparta la información, y que la app avise (y no deje) crear duplicados.
--
-- Qué hace (no lleva datos de negocio: copia lo que ya está en las dos tablas):
--   1) compras_proveedores.pais ('UY' = proveedor de Uruguay; vacío = el resto). Se muestra como «Uruguay».
--   2) rut_clave(texto): los 11 primeros dígitos del RUT/CUIT. Tango guarda 11 dígitos y el RUT de Uruguay tiene 12 (el
--      último es el verificador, que depende de los 11 primeros): con 11 dígitos iguales es el mismo RUT.
--   3) Duplicados: no deja crear/modificar un proveedor (manual o de Uruguay) con un RUT que ya existe en Compras o en
--      el diccionario UY, ni un código del diccionario UY que ya usa un proveedor de Compras que no es de Uruguay.
--      El mensaje dice cuál es el existente. NO frena la sincronización con Tango (filas con origen 'tango').
--   4) Alta cruzada: proveedor de país Uruguay creado en Compras → aparece en el diccionario UY; creado en el diccionario UY
--      → aparece en Compras (origen manual, país Uruguay). Se comparten el código y el RUT: si se corrige el RUT de un lado,
--      se corrige del otro. Los nombres se copian solo al crear (no se pisan después).
--   5) Migración: los proveedores del diccionario UY que ya están en Compras (mismo código) pasan a país Uruguay y toman el
--      RUT del diccionario UY (el de Compras venía de Tango, truncado o de prueba); los que no están se crean en Compras.
--
-- Reversible:
--   drop trigger if exists compras_prov_uy_antes on public.compras_proveedores;
--   drop trigger if exists compras_prov_uy_despues on public.compras_proveedores;
--   drop trigger if exists cuy_prov_compartido_antes on public.adminfin_cuy_proveedores;
--   drop trigger if exists cuy_prov_compartido_despues on public.adminfin_cuy_proveedores;
--   drop function if exists public.compras_prov_uy_antes_trg(), public.compras_prov_uy_despues_trg(),
--     public.cuy_prov_compartido_antes_trg(), public.cuy_prov_compartido_despues_trg(), public.rut_clave(text);
--   (las columnas y los proveedores creados se pueden dejar: no molestan)
-- =====================================================================

begin;

-- 1) País
alter table public.compras_proveedores add column if not exists pais text;
alter table public.compras_proveedores drop constraint if exists compras_proveedores_pais_chk;
alter table public.compras_proveedores add constraint compras_proveedores_pais_chk check (pais is null or pais in ('UY'));

-- 2) Clave de comparación del RUT / CUIT (null si no tiene al menos 11 dígitos o es un valor de relleno, como el 11-11111113-8
--    que Tango usa para proveedores sin CUIT, o todos los dígitos iguales)
create or replace function public.rut_clave(p text)
returns text language sql immutable as $$
  select case when length(regexp_replace(coalesce(p,''), '\D', '', 'g')) >= 11
               and regexp_replace(p, '\D', '', 'g') !~ '^(\d)\1*$'
               and left(regexp_replace(p, '\D', '', 'g'), 8) <> '11111111'
              then left(regexp_replace(p, '\D', '', 'g'), 11) end
$$;

-- 3a) Compras: normaliza y valida duplicados (antes de guardar)
create or replace function public.compras_prov_uy_antes_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  k text; o record; v_dig text;
begin
  -- Uruguay: el RUT queda solo con dígitos
  if new.pais = 'UY' then
    v_dig := regexp_replace(coalesce(new.cuit,''), '\D', '', 'g');
    if v_dig <> '' then new.cuit := v_dig; end if;
  end if;
  -- La sincronización con Tango (origen 'tango') no se frena, salvo que sea un proveedor de Uruguay
  if new.pais is distinct from 'UY' and coalesce(new.origen,'') = 'tango' then return new; end if;
  -- En una modificación, solo se valida si cambió el RUT, el país o el código
  if tg_op = 'UPDATE' and new.cuit is not distinct from old.cuit and new.pais is not distinct from old.pais
     and new.codigo is not distinct from old.codigo then return new; end if;

  k := public.rut_clave(new.cuit);
  if k is not null then
    select codigo, razon into o from public.compras_proveedores
     where codigo is distinct from new.codigo and public.rut_clave(cuit) = k limit 1;
    if found then
      raise exception 'Ya existe un proveedor con ese RUT/CUIT: % (%). Usá ese código en vez de crear uno nuevo.', o.codigo, o.razon
        using errcode = '23505';
    end if;
    select codigo, nombre into o from public.adminfin_cuy_proveedores
     where upper(btrim(codigo)) <> upper(btrim(new.codigo)) and public.rut_clave(rut) = k limit 1;
    if found then
      raise exception 'Ese RUT ya está en el diccionario de Uruguay con el código % (%). Usá ese código en vez de crear uno nuevo.', o.codigo, o.nombre
        using errcode = '23505';
    end if;
  end if;
  -- Código que ya usa el diccionario de Uruguay: tiene que ser el mismo proveedor (país Uruguay)
  if new.pais is distinct from 'UY' and exists (select 1 from public.adminfin_cuy_proveedores where upper(btrim(codigo)) = upper(btrim(new.codigo))) then
    raise exception 'El código % ya existe en el diccionario de Uruguay: si es el mismo proveedor, marcalo con país Uruguay; si no, elegí otro código.', new.codigo
      using errcode = '23505';
  end if;
  return new;
end $$;

-- 3b) Compras → Uruguay (después de guardar): alta cruzada y RUT corregido
create or replace function public.compras_prov_uy_despues_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_dig text := regexp_replace(coalesce(new.cuit,''), '\D', '', 'g');
begin
  if new.pais is distinct from 'UY' then return new; end if;
  if not exists (select 1 from public.adminfin_cuy_proveedores where upper(btrim(codigo)) = upper(btrim(new.codigo))) then
    insert into public.adminfin_cuy_proveedores (codigo, nombre, rut)
    values (btrim(new.codigo), coalesce(nullif(btrim(new.razon),''), nullif(btrim(new.comercial),''), btrim(new.codigo)), nullif(v_dig,''));
  elsif tg_op = 'UPDATE' and v_dig <> '' and old.cuit is distinct from new.cuit then
    -- solo cuando se corrige el RUT en Compras (no al cambiar el país): el RUT corregido pasa al diccionario UY
    update public.adminfin_cuy_proveedores set rut = v_dig
     where upper(btrim(codigo)) = upper(btrim(new.codigo)) and rut is distinct from v_dig;
  end if;
  return new;
end $$;

drop trigger if exists compras_prov_uy_antes on public.compras_proveedores;
create trigger compras_prov_uy_antes before insert or update on public.compras_proveedores
  for each row execute function public.compras_prov_uy_antes_trg();
drop trigger if exists compras_prov_uy_despues on public.compras_proveedores;
create trigger compras_prov_uy_despues after insert or update of pais, cuit on public.compras_proveedores
  for each row execute function public.compras_prov_uy_despues_trg();

-- 4a) Diccionario UY: normaliza y valida duplicados (antes de guardar)
create or replace function public.cuy_prov_compartido_antes_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare k text; o record; v_dig text := regexp_replace(coalesce(new.rut,''), '\D', '', 'g');
begin
  if v_dig <> '' then new.rut := v_dig; end if;
  k := public.rut_clave(new.rut);
  if k is not null then
    select codigo, nombre into o from public.adminfin_cuy_proveedores
     where upper(btrim(codigo)) <> upper(btrim(new.codigo)) and public.rut_clave(rut) = k limit 1;
    if found then
      raise exception 'Ya existe un proveedor con ese RUT: % (%). Usá ese código en vez de crear uno nuevo.', o.codigo, o.nombre using errcode = '23505';
    end if;
    select codigo, razon into o from public.compras_proveedores
     where upper(btrim(codigo)) <> upper(btrim(new.codigo)) and public.rut_clave(cuit) = k limit 1;
    if found then
      raise exception 'Ese RUT ya está en Compras con el código % (%). Usá ese código en vez de crear uno nuevo.', o.codigo, o.razon using errcode = '23505';
    end if;
  end if;
  select codigo, razon into o from public.compras_proveedores
   where upper(btrim(codigo)) = upper(btrim(new.codigo)) and pais is distinct from 'UY' limit 1;
  if found then
    raise exception 'El código % ya lo usa un proveedor de Compras que no es de Uruguay (%). Elegí otro código o marcá ese proveedor como Uruguay en Compras.', o.codigo, o.razon using errcode = '23505';
  end if;
  return new;
end $$;

-- 4b) Uruguay → Compras (después de guardar): alta cruzada y RUT corregido
create or replace function public.cuy_prov_compartido_despues_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_dig text := regexp_replace(coalesce(new.rut,''), '\D', '', 'g');
begin
  if not exists (select 1 from public.compras_proveedores where upper(btrim(codigo)) = upper(btrim(new.codigo))) then
    insert into public.compras_proveedores
      (codigo, razon, comercial, cuit, tel, movil, email, web, domicilio, cod_postal, tel2, origen, creado_por, creado_en, pais)
    values (btrim(new.codigo), new.nombre, new.nombre, v_dig, '', '', '', '', '', '', '', 'manual', '(desde Administración y Finanzas)', now(), 'UY');
  elsif tg_op = 'UPDATE' and v_dig <> '' and old.rut is distinct from new.rut then
    -- solo cuando se corrige el RUT en el diccionario UY: el RUT corregido pasa a Compras
    update public.compras_proveedores set cuit = v_dig
     where upper(btrim(codigo)) = upper(btrim(new.codigo)) and pais = 'UY' and cuit is distinct from v_dig;
  end if;
  return new;
end $$;

drop trigger if exists cuy_prov_compartido_antes on public.adminfin_cuy_proveedores;
create trigger cuy_prov_compartido_antes before insert or update on public.adminfin_cuy_proveedores
  for each row execute function public.cuy_prov_compartido_antes_trg();
drop trigger if exists cuy_prov_compartido_despues on public.adminfin_cuy_proveedores;
create trigger cuy_prov_compartido_despues after insert or update of rut, codigo on public.adminfin_cuy_proveedores
  for each row execute function public.cuy_prov_compartido_despues_trg();

revoke all on function public.compras_prov_uy_antes_trg(), public.compras_prov_uy_despues_trg(),
  public.cuy_prov_compartido_antes_trg(), public.cuy_prov_compartido_despues_trg() from public, anon;
grant execute on function public.rut_clave(text) to authenticated;

-- 5) Migración (sin datos escritos acá: sale de lo que ya está cargado).
--    Los triggers que copian el RUT hacia el diccionario UY se apagan durante la migración: acá manda el diccionario UY
--    (sus RUT están validados); el de Compras venía de Tango, truncado o de prueba.
--    Antes de tocar nada se revisa TODO junto: si algún proveedor de Uruguay tiene el mismo RUT que uno de Compras bajo otro código,
--    la migración se corta con la lista completa (hay que resolverlos antes: unificar el código).
do $$
declare r record; v_msg text := '';
begin
  for r in
    select u.codigo as cod_uy, c.codigo as cod_compras, c.razon
      from public.adminfin_cuy_proveedores u
      join public.compras_proveedores c on public.rut_clave(u.rut) = public.rut_clave(c.cuit) and upper(btrim(c.codigo)) <> upper(btrim(u.codigo))
     order by u.codigo
  loop
    v_msg := v_msg || r.cod_uy || ' (Uruguay) = ' || r.cod_compras || ' (Compras: ' || coalesce(r.razon,'') || '); ';
  end loop;
  if v_msg <> '' then
    raise exception 'Hay proveedores repetidos con otro código: %Unificá el código y volvé a correr.', v_msg;
  end if;
end $$;

alter table public.compras_proveedores disable trigger compras_prov_uy_antes;
alter table public.compras_proveedores disable trigger compras_prov_uy_despues;
--    a) los del diccionario UY que ya están en Compras (mismo código): país Uruguay y RUT del diccionario UY
update public.compras_proveedores c
   set pais = 'UY'
 where exists (select 1 from public.adminfin_cuy_proveedores u where upper(btrim(u.codigo)) = upper(btrim(c.codigo)))
   and c.pais is distinct from 'UY';

update public.compras_proveedores c
   set cuit = regexp_replace(u.rut, '\D', '', 'g')
  from public.adminfin_cuy_proveedores u
 where upper(btrim(u.codigo)) = upper(btrim(c.codigo)) and c.pais = 'UY'
   and regexp_replace(coalesce(u.rut,''), '\D', '', 'g') <> ''
   and c.cuit is distinct from regexp_replace(u.rut, '\D', '', 'g');

--    b) los que están solo en el diccionario UY se crean en Compras (origen manual, país Uruguay)
insert into public.compras_proveedores
  (codigo, razon, comercial, cuit, tel, movil, email, web, domicilio, cod_postal, tel2, origen, creado_por, creado_en, pais)
select btrim(u.codigo), u.nombre, u.nombre, coalesce(regexp_replace(u.rut, '\D', '', 'g'), ''), '', '', '', '', '', '', '',
       'manual', '(migración proveedores Uruguay)', now(), 'UY'
  from public.adminfin_cuy_proveedores u
 where not exists (select 1 from public.compras_proveedores c where upper(btrim(c.codigo)) = upper(btrim(u.codigo)));

alter table public.compras_proveedores enable trigger compras_prov_uy_antes;
alter table public.compras_proveedores enable trigger compras_prov_uy_despues;

commit;

-- Verificación: todos los del diccionario UY tienen que estar en Compras con país Uruguay y el mismo RUT (sin filas = todo bien)
select u.codigo, u.rut as rut_uy, c.codigo as cod_compras, c.cuit as cuit_compras, c.pais
from public.adminfin_cuy_proveedores u
left join public.compras_proveedores c on upper(btrim(c.codigo)) = upper(btrim(u.codigo))
where c.codigo is null or c.pais is distinct from 'UY' or coalesce(c.cuit,'') is distinct from coalesce(u.rut,'');
