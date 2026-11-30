-- Gestión de Proyectos: diagnóstico de la imputación Tango -> sección (SOLO LECTURA, no modifica nada).
-- Correr a mano en el SQL Editor de Supabase, una consulta por vez, y revisar el resultado.
-- Caso de partida: OC 31893 que cayó en "Logística y montaje" en vez de "Consumibles & Logística".

-- 1) Todas las reglas de mapeo guardadas (clave Tango -> sección), por proyecto.
--    El importador las usa primero: tipo = subrubro / rubro / costeo / grupo / prefijo.
select p.codigo, p.nombre as proyecto, m.tipo, m.clave, m.seccion
from public.compras_gp_mapeo m
left join public.compras_gp_proyectos p on p.id = m.proyecto_id
order by p.codigo, m.seccion, m.tipo, m.clave;

-- 2) Los renglones de la OC 31893: qué campos trae de Tango y con qué criterio se imputó
--    (imputado_por = tipo de regla que decidió; 'manual' = asignado a mano; 'sin_clasificar').
select p.codigo, o.oc_numero, o.cod_articulo, o.descripcion,
       o.subrubro, o.rubro, o.costeo_tag, o.grupo, o.seccion, o.imputado_por
from public.compras_gp_oc o
left join public.compras_gp_proyectos p on p.id = o.proyecto_id
where o.oc_numero::text like '%31893%';

-- 3) Reglas que pudieron haber decidido esa OC: mapeos cuyo tipo+clave coinciden con sus campos.
--    (La app compara normalizado: sin acentos, mayúsculas, espacios colapsados; acá se aproxima con upper/trim.)
select m.tipo, m.clave, m.seccion, o.oc_numero
from public.compras_gp_oc o
join public.compras_gp_mapeo m on m.proyecto_id = o.proyecto_id
 and ( (m.tipo='subrubro' and upper(trim(m.clave)) = upper(trim(o.subrubro)))
    or (m.tipo='rubro'    and upper(trim(m.clave)) = upper(trim(o.rubro)))
    or (m.tipo='costeo'   and upper(trim(m.clave)) = upper(trim(o.costeo_tag)))
    or (m.tipo='grupo'    and upper(trim(m.clave)) = upper(trim(o.grupo))) )
where o.oc_numero::text like '%31893%';

-- 4) Repartos cargados para esa OC.
select r.*
from public.compras_gp_reparto r
where r.firma like '%31893%';

-- 5) Igual que la 3 pero con el proyecto de cada regla (para ver a qué obra pertenece cada una) y la clave completa.
select p.codigo, p.nombre as proyecto, m.tipo, m.clave, m.seccion
from public.compras_gp_mapeo m
left join public.compras_gp_proyectos p on p.id = m.proyecto_id
where m.tipo = 'costeo' and upper(m.clave) like 'LOGISTICA INTER%'
order by p.codigo;

-- 6) Reglas que mandan algo a una sección "montaje" (de dónde pudo venir "Logística y montaje").
select p.codigo, p.nombre as proyecto, m.tipo, m.clave, m.seccion
from public.compras_gp_mapeo m
left join public.compras_gp_proyectos p on p.id = m.proyecto_id
where m.seccion ilike '%montaje%'
order by p.codigo, m.tipo, m.clave;

-- 7) Secciones del presupuesto de los dos proyectos (¿existe "Logística y montaje" en alguno?).
select p.codigo, s.seccion, s.ambito
from public.compras_gp_presupuesto s
left join public.compras_gp_proyectos p on p.id = s.proyecto_id
where p.codigo in ('IF4417') or p.codigo like 'OE-V-4432%'
order by p.codigo, s.seccion;
