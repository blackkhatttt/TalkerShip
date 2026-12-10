-- TalkerShip database schema (secure initial setup / safe policy refresh).
-- This script creates tables if missing and refreshes RLS policies/functions.
-- It does NOT drop tables or delete application data.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 2 and 32),
  avatar_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.communities (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 60),
  owner_id uuid not null references auth.users(id) on delete cascade,
  is_private boolean not null default true,
  invite_code text unique not null default replace(gen_random_uuid()::text, '-', ''),
  created_at timestamptz not null default now()
);

create table if not exists public.community_members (
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member')),
  joined_at timestamptz not null default now(),
  primary key (community_id, user_id)
);

create table if not exists public.channels (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 50),
  kind text not null default 'text' check (kind in ('text','voice')),
  created_at timestamptz not null default now()
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  channel_id uuid not null references public.channels(id) on delete cascade,
  author_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(content) between 1 and 4000),
  created_at timestamptz not null default now()
);

-- SECURITY DEFINER helpers avoid recursive RLS checks on community_members.
create or replace function public.is_community_member(p_community_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.community_members cm
    where cm.community_id = p_community_id
      and cm.user_id = auth.uid()
  );
$$;

create or replace function public.is_community_admin(p_community_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.community_members cm
    where cm.community_id = p_community_id
      and cm.user_id = auth.uid()
      and cm.role in ('owner', 'admin')
  );
$$;

-- Automatically make the creator a community owner/member.
create or replace function public.add_community_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.community_members (community_id, user_id, role)
  values (new.id, new.owner_id, 'owner')
  on conflict (community_id, user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_community_created_add_owner on public.communities;
create trigger on_community_created_add_owner
after insert on public.communities
for each row execute function public.add_community_owner();

-- Join only with a valid invite code. Direct membership inserts are not allowed.
create or replace function public.join_community(p_invite_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_community_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select c.id into v_community_id
  from public.communities c
  where c.invite_code = p_invite_code;

  if v_community_id is null then
    raise exception 'Invalid invite code';
  end if;

  insert into public.community_members (community_id, user_id, role)
  values (v_community_id, v_user_id, 'member')
  on conflict (community_id, user_id) do nothing;

  return v_community_id;
end;
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_display_name text;
begin
  v_display_name := left(
    coalesce(
      nullif(btrim(new.raw_user_meta_data ->> 'display_name'), ''),
      nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
      'User'
    ),
    32
  );

  if char_length(v_display_name) < 2 then
    v_display_name := 'User';
  end if;

  insert into public.profiles (id, display_name)
  values (new.id, v_display_name)
  on conflict (id) do nothing;

  return new;
end;
$$;

-- Replace only the auth trigger, never the users or profiles tables.
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.communities enable row level security;
alter table public.community_members enable row level security;
alter table public.channels enable row level security;
alter table public.messages enable row level security;

-- Remove policies from the earlier prototype and this version before recreating them.
drop policy if exists "profiles readable to authenticated users" on public.profiles;
drop policy if exists "users create own profile" on public.profiles;
drop policy if exists "users update own profile" on public.profiles;
drop policy if exists "members can view their communities" on public.communities;
drop policy if exists "authenticated users create communities" on public.communities;
drop policy if exists "owners update communities" on public.communities;
drop policy if exists "members view memberships" on public.community_members;
drop policy if exists "users join as themselves" on public.community_members;
drop policy if exists "members view channels" on public.channels;
drop policy if exists "community owners create channels" on public.channels;
drop policy if exists "members view messages" on public.messages;
drop policy if exists "members send messages as themselves" on public.messages;

drop policy if exists "profiles_select_authenticated" on public.profiles;
drop policy if exists "profiles_insert_self" on public.profiles;
drop policy if exists "profiles_update_self" on public.profiles;
drop policy if exists "communities_select_visible" on public.communities;
drop policy if exists "communities_insert_owner" on public.communities;
drop policy if exists "communities_update_owner" on public.communities;
drop policy if exists "members_select_community" on public.community_members;
drop policy if exists "members_delete_admin" on public.community_members;
drop policy if exists "members_leave_self" on public.community_members;
drop policy if exists "channels_select_member" on public.channels;
drop policy if exists "channels_insert_admin" on public.channels;
drop policy if exists "messages_select_member" on public.messages;
drop policy if exists "messages_insert_member" on public.messages;

create policy "profiles_select_authenticated" on public.profiles
for select to authenticated using (true);

create policy "profiles_insert_self" on public.profiles
for insert to authenticated with check (auth.uid() = id);

create policy "profiles_update_self" on public.profiles
for update to authenticated
using (auth.uid() = id)
with check (auth.uid() = id);

create policy "communities_select_visible" on public.communities
for select to authenticated
using (
  not is_private
  or owner_id = auth.uid()
  or public.is_community_member(id)
);

create policy "communities_insert_owner" on public.communities
for insert to authenticated
with check (owner_id = auth.uid());

create policy "communities_update_owner" on public.communities
for update to authenticated
using (owner_id = auth.uid())
with check (owner_id = auth.uid());

create policy "members_select_community" on public.community_members
for select to authenticated
using (
  user_id = auth.uid()
  or public.is_community_member(community_id)
);

create policy "members_delete_admin" on public.community_members
for delete to authenticated
using (
  public.is_community_admin(community_id)
  and user_id <> auth.uid()
);

create policy "members_leave_self" on public.community_members
for delete to authenticated
using (user_id = auth.uid() and role <> 'owner');

create policy "channels_select_member" on public.channels
for select to authenticated
using (public.is_community_member(community_id));

create policy "channels_insert_admin" on public.channels
for insert to authenticated
with check (public.is_community_admin(community_id));

create policy "messages_select_member" on public.messages
for select to authenticated
using (
  exists (
    select 1 from public.channels ch
    where ch.id = channel_id
      and public.is_community_member(ch.community_id)
  )
);

create policy "messages_insert_member" on public.messages
for insert to authenticated
with check (
  author_id = auth.uid()
  and exists (
    select 1 from public.channels ch
    where ch.id = channel_id
      and public.is_community_member(ch.community_id)
  )
);

-- Explicit table privileges; RLS still decides which rows are accessible.
grant select, insert, update on public.profiles to authenticated;
grant select, insert, update on public.communities to authenticated;
grant select, delete on public.community_members to authenticated;
grant select, insert on public.channels to authenticated;
grant select, insert on public.messages to authenticated;

revoke all on function public.is_community_member(uuid) from public;
revoke all on function public.is_community_admin(uuid) from public;
revoke all on function public.join_community(text) from public;
grant execute on function public.is_community_member(uuid) to authenticated;
grant execute on function public.is_community_admin(uuid) to authenticated;
grant execute on function public.join_community(text) to authenticated;

revoke all on function public.add_community_owner() from public;
revoke all on function public.handle_new_user() from public;
