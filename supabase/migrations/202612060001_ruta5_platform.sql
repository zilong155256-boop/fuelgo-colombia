begin;

create table public.ruta5_settings (
  id boolean primary key default true check (id),
  support_enabled boolean not null default false
);
insert into public.ruta5_settings default values;

create table public.ruta5_profiles (
  user_id uuid primary key references auth.users on delete cascade default auth.uid(),
  display_name text not null check (char_length(btrim(display_name)) between 1 and 100),
  phone text check (phone ~ '^\+57[0-9]{10}$')
);

create table public.ruta5_offers (
  id uuid primary key default gen_random_uuid(),
  brand text not null check (char_length(btrim(brand)) between 1 and 100),
  title text not null check (char_length(btrim(title)) between 1 and 160),
  terms text not null check (char_length(btrim(terms)) between 1 and 4000),
  municipality text not null check (char_length(btrim(municipality)) > 0),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at),
  discount_cop integer check (discount_cop > 0),
  discount_percent numeric(5,2) check (discount_percent > 0 and discount_percent <= 100),
  reward_points integer not null default 0 check (reward_points >= 0),
  source_url text not null check (source_url ~ '^https://[^[:space:]]+$'),
  published boolean not null default false,
  check (num_nonnulls(discount_cop, discount_percent) = 1)
);

create table public.ruta5_offer_staff (
  offer_id uuid not null references public.ruta5_offers on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  station_name text not null check (char_length(btrim(station_name)) between 1 and 160),
  primary key (offer_id, user_id)
);

create table public.ruta5_claims (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  offer_id uuid not null references public.ruta5_offers on delete restrict,
  brand text not null,
  title text not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  redeemed_at timestamptz,
  unique (user_id, offer_id)
);

create table public.ruta5_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  claim_id uuid not null unique references public.ruta5_claims on delete cascade,
  brand text not null,
  title text not null,
  station_name text not null,
  points integer not null check (points >= 0),
  redeemed_at timestamptz not null default now()
);
create index ruta5_orders_owner_date on public.ruta5_orders (user_id, redeemed_at desc);

create table public.ruta5_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  message text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index ruta5_notifications_owner_date on public.ruta5_notifications (user_id, created_at desc);

create table public.ruta5_support (
  id uuid primary key,
  user_id uuid not null references auth.users on delete cascade,
  message text not null check (char_length(btrim(message)) between 10 and 1200),
  status text not null default 'open' check (status in ('open','closed')),
  reply text,
  created_at timestamptz not null default now()
);
create index ruta5_support_owner_date on public.ruta5_support (user_id, created_at desc);

alter table public.ruta5_settings enable row level security;
alter table public.ruta5_profiles enable row level security;
alter table public.ruta5_offers enable row level security;
alter table public.ruta5_offer_staff enable row level security;
alter table public.ruta5_claims enable row level security;
alter table public.ruta5_orders enable row level security;
alter table public.ruta5_notifications enable row level security;
alter table public.ruta5_support enable row level security;

revoke all on public.ruta5_settings, public.ruta5_profiles, public.ruta5_offers, public.ruta5_offer_staff,
  public.ruta5_claims, public.ruta5_orders, public.ruta5_notifications, public.ruta5_support
  from public, anon, authenticated;
grant select on public.ruta5_settings, public.ruta5_offers to anon, authenticated;
grant select, insert, update on public.ruta5_profiles to authenticated;
grant select on public.ruta5_offer_staff, public.ruta5_claims, public.ruta5_orders, public.ruta5_notifications, public.ruta5_support to authenticated;

create policy ruta5_settings_public on public.ruta5_settings for select using (true);
create policy ruta5_live_offers on public.ruta5_offers for select
  using (published and starts_at <= now() and ends_at > now());
create policy ruta5_profile_owner on public.ruta5_profiles for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy ruta5_staff_owner on public.ruta5_offer_staff for select to authenticated
  using (user_id = (select auth.uid()));
create policy ruta5_claim_owner on public.ruta5_claims for select to authenticated
  using (user_id = (select auth.uid()));
create policy ruta5_order_owner on public.ruta5_orders for select to authenticated
  using (user_id = (select auth.uid()));
create policy ruta5_notification_owner on public.ruta5_notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy ruta5_support_owner on public.ruta5_support for select to authenticated
  using (user_id = (select auth.uid()));

create function public.ruta5_claim(p_offer uuid) returns public.ruta5_claims
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  offer public.ruta5_offers;
  claim public.ruta5_claims;
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into claim from public.ruta5_claims where user_id = uid and offer_id = p_offer;
  if found then return claim; end if;
  select * into offer from public.ruta5_offers where id = p_offer and published
    and starts_at <= now() and ends_at > now() for share;
  if not found then raise exception 'OFFER_UNAVAILABLE'; end if;
  insert into public.ruta5_claims (user_id,offer_id,brand,title,expires_at)
    values (uid,offer.id,offer.brand,offer.title,offer.ends_at)
    on conflict (user_id,offer_id) do nothing returning * into claim;
  if not found then
    select * into claim from public.ruta5_claims where user_id = uid and offer_id = p_offer;
  end if;
  return claim;
end;
$$;

create function public.ruta5_check_coupon(p_claim uuid)
returns table(brand text, title text, expires_at timestamptz, redeemed_at timestamptz, station_name text,
  terms text, discount_cop integer, discount_percent numeric)
language sql stable security definer set search_path = '' as $$
  select c.brand,c.title,least(c.expires_at,o.ends_at),c.redeemed_at,s.station_name,o.terms,o.discount_cop,o.discount_percent
  from public.ruta5_claims c
  join public.ruta5_offer_staff s on s.offer_id=c.offer_id and s.user_id=(select auth.uid())
  join public.ruta5_offers o on o.id=c.offer_id and o.published
  where c.id=p_claim
$$;

create function public.ruta5_redeem(p_claim uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  claim public.ruta5_claims;
  partner public.ruta5_offer_staff;
  award integer;
  order_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select c.* into claim from public.ruta5_claims c
    where c.id=p_claim and exists (
      select 1 from public.ruta5_offer_staff s where s.offer_id=c.offer_id and s.user_id=auth.uid()
    ) for update;
  if not found then raise exception 'COUPON_UNAVAILABLE'; end if;
  select * into partner from public.ruta5_offer_staff where offer_id=claim.offer_id and user_id=auth.uid() for share;
  if not found then raise exception 'COUPON_UNAVAILABLE'; end if;
  if claim.user_id=auth.uid() then raise exception 'SELF_REDEMPTION'; end if;
  if claim.redeemed_at is not null then raise exception 'COUPON_USED'; end if;
  if claim.expires_at <= now() then raise exception 'COUPON_EXPIRED'; end if;
  select reward_points into award from public.ruta5_offers where id=claim.offer_id and published and ends_at > now() for share;
  if not found then raise exception 'OFFER_UNAVAILABLE'; end if;
  update public.ruta5_claims set redeemed_at=now() where id=claim.id;
  insert into public.ruta5_orders (user_id,claim_id,brand,title,station_name,points)
    values (claim.user_id,claim.id,claim.brand,claim.title,partner.station_name,award) returning id into order_id;
  insert into public.ruta5_notifications (user_id,message)
    values (claim.user_id,'Cupón canjeado en ' || partner.station_name || '. Consulta el historial para ver el movimiento.');
  return order_id;
end;
$$;

create function public.ruta5_read_notifications() returns void
language sql security definer set search_path = '' as $$
  update public.ruta5_notifications set read_at=now() where user_id=(select auth.uid()) and read_at is null
$$;

create function public.ruta5_points() returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(points),0) from public.ruta5_orders where user_id=(select auth.uid())
$$;

create function public.ruta5_send_support(p_id uuid, p_message text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (select 1 from public.ruta5_settings where support_enabled) then raise exception 'SUPPORT_UNAVAILABLE'; end if;
  insert into public.ruta5_support (id,user_id,message) values (p_id,uid,btrim(p_message)) on conflict (id) do nothing;
  if not exists (select 1 from public.ruta5_support where id=p_id and user_id=uid) then raise exception 'REQUEST_UNAVAILABLE'; end if;
end;
$$;

revoke execute on function public.ruta5_claim(uuid), public.ruta5_check_coupon(uuid), public.ruta5_redeem(uuid),
  public.ruta5_read_notifications(), public.ruta5_points(), public.ruta5_send_support(uuid,text) from public, anon, authenticated;
grant execute on function public.ruta5_claim(uuid), public.ruta5_check_coupon(uuid), public.ruta5_redeem(uuid),
  public.ruta5_read_notifications(), public.ruta5_points(), public.ruta5_send_support(uuid,text) to authenticated;

commit;
