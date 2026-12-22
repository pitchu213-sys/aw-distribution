-- Non-destructive chauffeur UI support; no changes to commercial/stock write commands.
create table public.product_photos(
 product_id uuid primary key references public.products(id) on delete restrict,
 image_data text not null check(char_length(image_data) between 50 and 160000 and image_data ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
 updated_at timestamptz not null default now()
);
alter table public.product_photos enable row level security;
revoke all on public.product_photos from public,anon,authenticated,service_role;
grant select on public.product_photos to authenticated;
grant insert(product_id,image_data),update(image_data) on public.product_photos to authenticated;
create policy aw_photos_read on public.product_photos for select to authenticated using (
 (select aw_private.is_active_admin()) or exists(select 1 from public.locations l where l.active and l.kind='truck' and aw_private.can_read_truck(l.truck_id))
);
create policy aw_photos_insert on public.product_photos for insert to authenticated with check ((select aw_private.is_active_admin()));
create policy aw_photos_update on public.product_photos for update to authenticated using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()));
create function aw_private.aw_photo_timestamp() returns trigger language plpgsql security invoker set search_path='' as $$ begin new.updated_at:=now();return new;end $$;
revoke all on function aw_private.aw_photo_timestamp() from public,anon,authenticated,service_role;
create trigger aw_photo_updated before update on public.product_photos for each row execute function aw_private.aw_photo_timestamp();

create function aw_private.driver_daily() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare loc uuid:=aw_private.commercial_location(); day_start timestamptz:=date_trunc('day',now() at time zone 'Africa/Tunis') at time zone 'Africa/Tunis'; day_end timestamptz:=(date_trunc('day',now() at time zone 'Africa/Tunis')+interval '1 day') at time zone 'Africa/Tunis';
begin
 return jsonb_build_object('location_id',loc,'sales_count',(select count(*) from public.sales s where s.location_id=loc and s.status='confirmed' and s.created_at>=day_start and s.created_at<day_end),
 'sales_millimes',(select coalesce(sum(aw_private.commercial_net(s.id)),0) from public.sales s where s.location_id=loc and s.status='confirmed' and s.created_at>=day_start and s.created_at<day_end),
 'cash_millimes',(select coalesce(sum(e.amount_millimes),0) from public.sale_cash_entries e where e.location_id=loc and e.created_at>=day_start and e.created_at<day_end),
 'packs',(select coalesce(sum(packs),0) from public.stock_balances where location_id=loc));
end $$;
create function aw_private.commercial_document(p_sale uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare loc uuid:=aw_private.commercial_location(); admin boolean:=aw_private.is_active_admin(); s public.sales%rowtype;
begin
 select * into s from public.sales where id=p_sale;
 if not found or (not admin and s.location_id<>loc) then raise exception 'Document forbidden' using errcode='42501';end if;
 return jsonb_build_object('id',s.id,'number',s.number,'status',s.status,'created_at',s.created_at,'customer',s.customer_snapshot,'total_millimes',s.total_millimes,'paid_millimes',s.initial_paid_millimes,
 'location_name',(select name from public.locations where id=s.location_id),
 'corrected',exists(select 1 from public.sale_returns r where r.sale_id=s.id),
 'lines',coalesce((select jsonb_agg(jsonb_build_object('designation',l.designation,'packs',l.packs,'unit_millimes',l.unit_millimes) order by l.designation) from public.sale_lines l where l.sale_id=s.id),'[]'::jsonb));
end $$;
revoke all on function aw_private.driver_daily(),aw_private.commercial_document(uuid) from public,anon,authenticated,service_role;
grant execute on function aw_private.driver_daily(),aw_private.commercial_document(uuid) to authenticated;
create function public.aw_driver_daily() returns jsonb language sql stable security invoker set search_path='' as $$ select aw_private.driver_daily(); $$;
create function public.aw_commercial_document(p_sale uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select aw_private.commercial_document(p_sale); $$;
revoke all on function public.aw_driver_daily(),public.aw_commercial_document(uuid) from public,anon,authenticated,service_role;
grant execute on function public.aw_driver_daily(),public.aw_commercial_document(uuid) to authenticated;
notify pgrst,'reload schema';
