-- TalkerShip initial schema. Run in Supabase SQL Editor.
create extension if not exists pgcrypto;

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
  invite_code text unique default encode(gen_random_bytes(8), 'hex'),
  created_at timestamptz not null default now()
);

create table if not exists public.community_members (
  community_id uuid references public.communities(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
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

alter table public.profiles enable row level security;
alter table public.communities enable row level security;
alter table public.community_members enable row level security;
alter table public.channels enable row level security;
alter table public.messages enable row level security;

create policy "profiles readable to authenticated users" on public.profiles
for select to authenticated using (true);
create policy "users create own profile" on public.profiles
for insert to authenticated with check (auth.uid() = id);
create policy "users update own profile" on public.profiles
for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

create policy "members can view their communities" on public.communities
for select to authenticated using (
  owner_id = auth.uid() or exists (
    select 1 from public.community_members cm
    where cm.community_id = id and cm.user_id = auth.uid()
  )
);
create policy "authenticated users create communities" on public.communities
for insert to authenticated with check (owner_id = auth.uid());
create policy "owners update communities" on public.communities
for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());

create policy "members view memberships" on public.community_members
for select to authenticated using (
  user_id = auth.uid() or exists (
    select 1 from public.community_members mine
    where mine.community_id = community_id and mine.user_id = auth.uid()
  )
);
create policy "users join as themselves" on public.community_members
for insert to authenticated with check (user_id = auth.uid());

create policy "members view channels" on public.channels
for select to authenticated using (
  exists (select 1 from public.community_members cm where cm.community_id = community_id and cm.user_id = auth.uid())
);
create policy "community owners create channels" on public.channels
for insert to authenticated with check (
  exists (select 1 from public.communities c where c.id = community_id and c.owner_id = auth.uid())
);

create policy "members view messages" on public.messages
for select to authenticated using (
  exists (
    select 1 from public.channels ch
    join public.community_members cm on cm.community_id = ch.community_id
    where ch.id = channel_id and cm.user_id = auth.uid()
  )
);
create policy "members send messages as themselves" on public.messages
for insert to authenticated with check (
  author_id = auth.uid() and exists (
    select 1 from public.channels ch
    join public.community_members cm on cm.community_id = ch.community_id
    where ch.id = channel_id and cm.user_id = auth.uid()
  )
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(nullif(new.raw_user_meta_data->>'display_name',''), split_part(new.email,'@',1)));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();
