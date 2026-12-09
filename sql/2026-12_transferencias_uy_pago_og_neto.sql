-- =====================================================================
-- Transferencias por Santander UY (dic 2026) — el pago de la OG se registra por el NETO
-- Proyecto Supabase: wcpkpwxhqdcdljfwzcmy. Correr A MANO en el SQL Editor, ANTES de publicar el index.html de Compras
-- que trae el modal "Pedir transferencia" con Neto + IVA + Total.
--
-- Por qué: la OG es neta de IVA. El pedido de transferencia guarda en `monto` el TOTAL de la factura (lo que se
-- transfiere) y en `iva` el IVA. Hasta ahora, al marcar Pagada, el trigger registraba el pago de la OG con `monto`
-- (el total con IVA): la OG quedaba pagada de más y el IVA contaba como costo del proyecto.
-- Ahora registra el neto = monto − iva (importe_pago y % del pago).
--
-- Solo reemplaza la función del trigger (el trigger compras_transf_uy_pago ya existe y la sigue usando).
-- No toca tablas ni policies. Los pagos ya registrados no se modifican.
--
-- Reversible: volver a correr sql/2026-11_transferencias_uy_pago_og.sql (versión anterior de la función).
-- =====================================================================

begin;

create or replace function public.compras_transf_uy_pago_trg()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_autor text := coalesce((select nullif(p.email,'') from public.perfiles p where p.id = auth.uid()), auth.jwt()->>'email', '');
  o   public.compras_ogs;
  r   public.compras_pagos;
  v_tot numeric;
  v_neto numeric;
  v_id  bigint;
begin
  if new.tipo is distinct from 'transferencia_uy' or new.og_id is null then return new; end if;

  -- Pasa a Pagada: registrar el pago de la OG
  if new.estado = 'Pagada' and coalesce(old.estado,'') <> 'Pagada' and new.compras_pago_id is null then
    select * into o from public.compras_ogs where id = new.og_id;
    if not found or o.moneda is distinct from 'Extranjera' then return new; end if;   -- solo OG en US$
    -- total de la OG (renglones con sus bonificaciones y la de la OG), para el % del pago
    select sum(coalesce((e->>'cant')::numeric,0) * coalesce((e->>'precio_unit')::numeric,0) * (1 - coalesce((e->>'bonif_pct')::numeric,0)/100))
      into v_tot from jsonb_array_elements(coalesce(o.items,'[]'::jsonb)) e;
    v_tot := coalesce(nullif(v_tot,0), o.monto_total) * (1 - coalesce(o.bonif_pct,0)/100);
    -- la OG es neta de IVA: el pago de la OG es el NETO del pedido (monto total transferido − IVA de la factura)
    v_neto := greatest(coalesce(new.monto,0) - coalesce(new.iva,0), 0);
    insert into public.compras_pagos
      (og_id, numero, fecha, pct, moneda_og, moneda_pago, tc, medio, caja_cod, sin_caja, importe_pago, observaciones, registrado_por, estado_op)
    values
      (o.id, o.numero, coalesce(new.fecha_pago, current_date),
       case when coalesce(v_tot,0) > 0 then round(v_neto / v_tot * 100, 6) end,
       'USD', 'USD', o.tc_pesos, 'Transferencia Santander UY', '11120025', true, v_neto,
       'Transferencia Santander UY · pedido N° ' || new.id || coalesce(' · CFE ' || new.nro_factura, '') || ' · neto de IVA (total transferido US$ ' || coalesce(new.monto,0) || ') · asiento en Contabilidad UY',
       v_autor, 'Pagada')
    returning id into v_id;
    new.compras_pago_id := v_id;
    new.historial := coalesce(new.historial,'[]'::jsonb) || jsonb_build_array(jsonb_build_object('fecha', now(), 'autor', v_autor,
                     'texto', 'Pago registrado en la OG ' || o.numero || ' de Compras.'));

  -- Deja de estar Pagada: se anula el pago que se había registrado
  elsif coalesce(old.estado,'') = 'Pagada' and new.estado <> 'Pagada' and new.compras_pago_id is not null then
    select * into r from public.compras_pagos where id = new.compras_pago_id for update;
    if found then
      insert into public.compras_pagos_anulados
        (pago_id, op_numero, og_id, og_numero, fecha_pago, moneda_pago, importe_pago, asiento_num, datos, motivo, anulado_por)
      values
        (r.id, r.op_numero::text, r.og_id, r.numero::text, r.fecha, r.moneda_pago, r.importe_pago,
         nullif(btrim(coalesce(r.asiento_num::text,'')),''), to_jsonb(r),
         'La transferencia Santander UY (pedido N° ' || new.id || ') volvió a En gestión en Finanzas', v_autor);
      delete from public.compras_pagos where id = r.id;
    end if;
    new.compras_pago_id := null;
  end if;
  return new;
end $$;
revoke all on function public.compras_transf_uy_pago_trg() from public, anon;

commit;

-- Verificación: la función tiene que mencionar el neto
select proname, position('v_neto' in pg_get_functiondef(oid)) > 0 as usa_neto
from pg_proc where proname = 'compras_transf_uy_pago_trg';
