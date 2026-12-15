-- Run this migration in the Supabase SQL Editor before signing up in the app.
-- No precise location data is stored by this first version.

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null unique
    check (char_length(username) between 3 and 24),
  bio text not null default ''
    check (char_length(bio) <= 160),
  discoverable boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.user_settings (
  user_id uuid primary key references auth.users (id) on delete cascade,
  shield_enabled boolean not null default true,
  distance_radar_enabled boolean not null default false,
  updated_at timestamptz not null default now()
);

create table if not exists public.signals (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles (id) on delete cascade,
  receiver_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'rejected')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint signals_not_self check (sender_id <> receiver_id),
  constraint signals_one_per_pair unique (sender_id, receiver_id)
);

create or replace function public.set_love_alarm_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists user_settings_set_updated_at on public.user_settings;
create trigger user_settings_set_updated_at
  before update on public.user_settings
  for each row execute function public.set_love_alarm_updated_at();

drop trigger if exists signals_set_updated_at on public.signals;
create trigger signals_set_updated_at
  before update on public.signals
  for each row execute function public.set_love_alarm_updated_at();

create index if not exists signals_receiver_status_idx
  on public.signals (receiver_id, status, created_at desc);
create index if not exists signals_sender_idx
  on public.signals (sender_id, created_at desc);

create or replace function public.handle_new_love_alarm_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  requested_username text;
begin
  requested_username := lower(regexp_replace(
    coalesce(new.raw_user_meta_data ->> 'username', ''),
    '[^a-zA-Z0-9_.]', '', 'g'
  ));

  if char_length(requested_username) < 3 then
    requested_username := 'user_' || left(new.id::text, 8);
  end if;

  insert into public.profiles (id, username)
  values (new.id, requested_username);

  insert into public.user_settings (user_id)
  values (new.id);

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_love_alarm on auth.users;
create trigger on_auth_user_created_love_alarm
  after insert on auth.users
  for each row execute function public.handle_new_love_alarm_user();

revoke all on function public.handle_new_love_alarm_user() from public, anon, authenticated;
revoke all on function public.set_love_alarm_updated_at() from public, anon, authenticated;

create or replace function public.send_love_alarm_signal(p_receiver_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient_discoverable boolean;
  recipient_shielded boolean;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if p_receiver_id = auth.uid() then
    raise exception 'You cannot send a signal to yourself';
  end if;

  select p.discoverable, s.shield_enabled
    into recipient_discoverable, recipient_shielded
    from public.profiles p
    join public.user_settings s on s.user_id = p.id
   where p.id = p_receiver_id;

  if not found or recipient_discoverable is distinct from true then
    return 'unavailable';
  end if;

  if recipient_shielded is distinct from false then
    return 'shielded';
  end if;

  insert into public.signals (sender_id, receiver_id)
  values (auth.uid(), p_receiver_id)
  on conflict (sender_id, receiver_id) do nothing;

  if found then
    return 'sent';
  end if;
  return 'already_sent';
end;
$$;

create or replace function public.get_my_incoming_love_alarm_signals()
returns table (id uuid, status text, created_at timestamptz)
language sql
security definer
set search_path = ''
as $$
  select s.id, s.status, s.created_at
    from public.signals s
    join public.user_settings settings on settings.user_id = s.receiver_id
   where s.receiver_id = auth.uid()
     and settings.shield_enabled = false
   order by s.created_at desc;
$$;

create or replace function public.get_my_sent_love_alarm_signals()
returns table (id uuid, status text, created_at timestamptz)
language sql
security definer
set search_path = ''
as $$
  select s.id, s.status, s.created_at
    from public.signals s
   where s.sender_id = auth.uid()
   order by s.created_at desc;
$$;

alter table public.profiles enable row level security;
alter table public.user_settings enable row level security;
alter table public.signals enable row level security;

revoke all on public.profiles, public.user_settings, public.signals from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (username, bio, discoverable) on public.profiles to authenticated;
grant select on public.user_settings to authenticated;
grant update (shield_enabled, distance_radar_enabled) on public.user_settings to authenticated;
grant select (id) on public.signals to authenticated;
grant update (status) on public.signals to authenticated;
revoke all on function public.send_love_alarm_signal(uuid) from public, anon;
grant execute on function public.send_love_alarm_signal(uuid) to authenticated;
revoke all on function public.get_my_incoming_love_alarm_signals() from public, anon;
grant execute on function public.get_my_incoming_love_alarm_signals() to authenticated;
revoke all on function public.get_my_sent_love_alarm_signals() from public, anon;
grant execute on function public.get_my_sent_love_alarm_signals() to authenticated;

drop policy if exists "Discoverable profiles are visible to members" on public.profiles;
create policy "Discoverable profiles are visible to members"
  on public.profiles for select to authenticated
  using (discoverable or id = (select auth.uid()));

drop policy if exists "Members can update their own profile" on public.profiles;
create policy "Members can update their own profile"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

drop policy if exists "Members can read their own settings" on public.user_settings;
create policy "Members can read their own settings"
  on public.user_settings for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Members can update their own settings" on public.user_settings;
create policy "Members can update their own settings"
  on public.user_settings for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Members can view their own signals" on public.signals;
create policy "Members can view their own signals"
  on public.signals for select to authenticated
  using (
    sender_id = (select auth.uid())
    or (
      receiver_id = (select auth.uid())
      and exists (
        select 1 from public.user_settings s
         where s.user_id = (select auth.uid())
           and s.shield_enabled = false
      )
    )
  );

drop policy if exists "Recipients can answer unshielded pending signals" on public.signals;
create policy "Recipients can answer unshielded pending signals"
  on public.signals for update to authenticated
  using (
    receiver_id = (select auth.uid())
    and status = 'pending'
    and exists (
      select 1 from public.user_settings s
       where s.user_id = (select auth.uid())
         and s.shield_enabled = false
    )
  )
  with check (
    receiver_id = (select auth.uid())
    and status in ('accepted', 'rejected')
  );
