-- DATE NEAR foundation schema
-- Run once in Supabase SQL Editor for the project configured in index.html.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 2 and 60),
  birth_date date not null,
  bio text not null default '' check (char_length(bio) <= 500),
  city text not null default '',
  country text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_adult check (birth_date <= (current_date - interval '18 years')::date)
);

-- Exact coordinates are private to the account owner. Discovery uses a server-side RPC.
create table if not exists public.private_locations (
  user_id uuid primary key references auth.users(id) on delete cascade,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  updated_at timestamptz not null default now()
);

create table if not exists public.likes (
  id uuid primary key default gen_random_uuid(),
  from_user uuid not null references auth.users(id) on delete cascade,
  to_user uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(from_user, to_user),
  check (from_user <> to_user)
);

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  user_one uuid not null references auth.users(id) on delete cascade,
  user_two uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(user_one, user_two),
  check (user_one < user_two)
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists private_locations_geo_idx on public.private_locations(latitude, longitude);
create index if not exists likes_to_user_idx on public.likes(to_user);
create index if not exists messages_match_created_idx on public.messages(match_id, created_at);

alter table public.profiles enable row level security;
alter table public.private_locations enable row level security;
alter table public.likes enable row level security;
alter table public.matches enable row level security;
alter table public.messages enable row level security;

drop policy if exists "profiles visible to signed-in members" on public.profiles;
create policy "members read own profile" on public.profiles for select to authenticated using (auth.uid() = user_id);
drop policy if exists "members manage own profile" on public.profiles;
create policy "members manage own profile" on public.profiles for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "members update own profile" on public.profiles;
create policy "members update own profile" on public.profiles for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "owner manages private location" on public.private_locations;
create policy "owner manages private location" on public.private_locations for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "users see likes they sent or received" on public.likes;
create policy "users see likes they sent or received" on public.likes for select to authenticated using (auth.uid() = from_user or auth.uid() = to_user);
drop policy if exists "users send own likes" on public.likes;
create policy "users send own likes" on public.likes for insert to authenticated with check (auth.uid() = from_user);
drop policy if exists "users remove own likes" on public.likes;
create policy "users remove own likes" on public.likes for delete to authenticated using (auth.uid() = from_user);

drop policy if exists "match participants can view" on public.matches;
create policy "match participants can view" on public.matches for select to authenticated using (auth.uid() = user_one or auth.uid() = user_two);

drop policy if exists "match participants can read messages" on public.messages;
create policy "match participants can read messages" on public.messages for select to authenticated
using (exists (select 1 from public.matches m where m.id = match_id and auth.uid() in (m.user_one, m.user_two)));
drop policy if exists "match participants can send messages" on public.messages;
create policy "match participants can send messages" on public.messages for insert to authenticated
with check (auth.uid() = sender_id and exists (select 1 from public.matches m where m.id = match_id and auth.uid() in (m.user_one, m.user_two)));

create or replace function public.make_match_after_like()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.likes l where l.from_user = new.to_user and l.to_user = new.from_user) then
    insert into public.matches(user_one, user_two)
    values (least(new.from_user, new.to_user), greatest(new.from_user, new.to_user))
    on conflict (user_one, user_two) do nothing;
  end if;
  return new;
end;
$$;
drop trigger if exists likes_create_match on public.likes;
create trigger likes_create_match after insert on public.likes
for each row execute function public.make_match_after_like();

-- Returns profile cards and rounded distance only; never returns private coordinates.
create or replace function public.discover_nearby(max_distance_km integer default 50, result_limit integer default 30)
returns table(user_id uuid, display_name text, age integer, bio text, city text, country text, distance_km integer)
language sql stable security definer set search_path = public as $$
  with me as (
    select latitude, longitude from public.private_locations where user_id = auth.uid()
  )
  select p.user_id, p.display_name, extract(year from age(current_date, p.birth_date))::integer, p.bio, p.city, p.country,
    round((6371 * 2 * asin(sqrt(
      power(sin(radians((loc.latitude - me.latitude) / 2)), 2) +
      cos(radians(me.latitude)) * cos(radians(loc.latitude)) *
      power(sin(radians((loc.longitude - me.longitude) / 2)), 2)
    )))::numeric)::integer as distance_km
  from me
  join public.private_locations loc on true
  join public.profiles p on p.user_id = loc.user_id
  where p.user_id <> auth.uid()
    and p.birth_date <= (current_date - interval '18 years')::date
    and 6371 * 2 * asin(sqrt(
      power(sin(radians((loc.latitude - me.latitude) / 2)), 2) +
      cos(radians(me.latitude)) * cos(radians(loc.latitude)) *
      power(sin(radians((loc.longitude - me.longitude) / 2)), 2)
    )) <= greatest(1, least(max_distance_km, 200))
  order by distance_km asc
  limit greatest(1, least(result_limit, 100));
$$;

grant execute on function public.discover_nearby(integer, integer) to authenticated;


create or replace function public.my_matches()
returns table(match_id uuid, other_user uuid, display_name text, age integer, bio text, city text, country text)
language sql stable security definer set search_path = public as $$
  select m.id,
    case when m.user_one = auth.uid() then m.user_two else m.user_one end,
    p.display_name,
    extract(year from age(current_date, p.birth_date))::integer,
    p.bio, p.city, p.country
  from public.matches m
  join public.profiles p on p.user_id = case when m.user_one = auth.uid() then m.user_two else m.user_one end
  where auth.uid() in (m.user_one, m.user_two)
  order by m.created_at desc;
$$;
grant execute on function public.my_matches() to authenticated;
