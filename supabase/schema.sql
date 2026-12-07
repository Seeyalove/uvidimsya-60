-- Схема базы «Увидимся 60+» (уже применена к проекту Supabase uvidimsya-60).
-- Файл нужен, чтобы при необходимости развернуть базу заново в другом проекте.

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  birth_year int check (birth_year between 1920 and 1975),
  gender text check (gender in ('m','f')),
  city text check (char_length(city) <= 60),
  about text check (char_length(about) <= 600),
  seek text check (char_length(seek) <= 60),
  interests text[] not null default '{}',
  photo_path text,
  verified boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.profile_private (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  family_contact text check (char_length(family_contact) <= 80),
  big_font boolean not null default false
);

create table public.events (
  id bigint generated always as identity primary key,
  title text not null check (char_length(title) between 3 and 100),
  description text check (char_length(description) <= 1500),
  category text not null check (category in ('Танцы','Прогулки','Клубы','Культура','Дача','Песни','Книги','Шахматы','Другое')),
  starts_at timestamptz not null,
  city text check (char_length(city) <= 60),
  place text not null check (char_length(place) between 3 and 160),
  price text check (char_length(price) <= 40),
  created_by uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index on public.events (starts_at);
create index on public.events (created_by);

create table public.event_attendees (
  event_id bigint not null references public.events(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (event_id, user_id)
);
create index on public.event_attendees (user_id);

create table public.conversations (
  id bigint generated always as identity primary key,
  user_a uuid not null references public.profiles(id) on delete cascade,
  user_b uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  check (user_a < user_b),
  unique (user_a, user_b)
);
create index on public.conversations (user_b);

create table public.messages (
  id bigint generated always as identity primary key,
  conversation_id bigint not null references public.conversations(id) on delete cascade,
  sender_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text check (char_length(body) <= 2000),
  photo_path text,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  check (body is not null or photo_path is not null)
);
create index on public.messages (conversation_id, created_at);
create index on public.messages (sender_id);

create table public.blocks (
  blocker uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  blocked uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked)
);
create index on public.blocks (blocked);

create table public.reports (
  id bigint generated always as identity primary key,
  reporter uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  reported uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (char_length(reason) <= 500),
  created_at timestamptz not null default now()
);
create index on public.reports (reporter);
create index on public.reports (reported);

-- Вспомогательные функции (в закрытой схеме, недоступны через API)
create schema if not exists private;
grant usage on schema private to authenticated;

create or replace function private.is_blocked_between(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.blocks where (blocker = a and blocked = b) or (blocker = b and blocked = a));
$$;

create or replace function private.is_participant(conv bigint)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversations c where c.id = conv and (select auth.uid()) in (c.user_a, c.user_b));
$$;

create or replace function public.start_conversation(other uuid)
returns bigint language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); a uuid; b uuid; cid bigint;
begin
  if me is null or other is null or other = me then raise exception 'bad request'; end if;
  if private.is_blocked_between(me, other) then raise exception 'blocked'; end if;
  if not exists (select 1 from public.profiles where id = other) then raise exception 'no such user'; end if;
  a := least(me, other); b := greatest(me, other);
  insert into public.conversations (user_a, user_b) values (a, b) on conflict (user_a, user_b) do nothing;
  select id into cid from public.conversations where user_a = a and user_b = b;
  return cid;
end $$;
revoke execute on function public.start_conversation(uuid) from public, anon;
grant execute on function public.start_conversation(uuid) to authenticated;

-- Права доступа (RLS)
alter table public.profiles enable row level security;
alter table public.profile_private enable row level security;
alter table public.events enable row level security;
alter table public.event_attendees enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;
alter table public.blocks enable row level security;
alter table public.reports enable row level security;

create policy "profiles readable by signed-in" on public.profiles for select to authenticated using (true);
create policy "own profile insert" on public.profiles for insert to authenticated with check (id = (select auth.uid()));
create policy "own profile update" on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy "own profile delete" on public.profiles for delete to authenticated using (id = (select auth.uid()));
-- поле verified (отметка «Проверен») меняет только модератор
revoke insert, update on public.profiles from authenticated, anon;
grant insert (id, name, birth_year, gender, city, about, seek, interests, photo_path) on public.profiles to authenticated;
grant update (name, birth_year, gender, city, about, seek, interests, photo_path) on public.profiles to authenticated;

create policy "own private all" on public.profile_private for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "events readable" on public.events for select to authenticated using (true);
create policy "events insert own" on public.events for insert to authenticated with check (created_by = (select auth.uid()));
create policy "events update own" on public.events for update to authenticated using (created_by = (select auth.uid())) with check (created_by = (select auth.uid()));
create policy "events delete own" on public.events for delete to authenticated using (created_by = (select auth.uid()));

create policy "attendees readable" on public.event_attendees for select to authenticated using (true);
create policy "attend self" on public.event_attendees for insert to authenticated with check (user_id = (select auth.uid()));
create policy "unattend self" on public.event_attendees for delete to authenticated using (user_id = (select auth.uid()));

create policy "conversations participants" on public.conversations for select to authenticated using ((select auth.uid()) in (user_a, user_b));

create policy "messages read participants" on public.messages for select to authenticated using (private.is_participant(conversation_id));
create policy "messages send" on public.messages for insert to authenticated with check (
  sender_id = (select auth.uid()) and private.is_participant(conversation_id)
  and not exists (select 1 from public.conversations c where c.id = conversation_id and private.is_blocked_between(c.user_a, c.user_b))
);
create policy "messages mark read" on public.messages for update to authenticated using (private.is_participant(conversation_id) and sender_id <> (select auth.uid())) with check (private.is_participant(conversation_id));
revoke update on public.messages from authenticated, anon;
grant update (read_at) on public.messages to authenticated;

create policy "blocks own" on public.blocks for all to authenticated using (blocker = (select auth.uid())) with check (blocker = (select auth.uid()));
create policy "reports insert" on public.reports for insert to authenticated with check (reporter = (select auth.uid()));
create policy "reports read own" on public.reports for select to authenticated using (reporter = (select auth.uid()));

alter publication supabase_realtime add table public.messages;

-- Хранилище фото
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 3145728, array['image/jpeg','image/png','image/webp']),
       ('chat', 'chat', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy "avatars upload own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "avatars list own folder" on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "avatars update own" on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and owner_id = (select auth.uid())::text);
create policy "avatars delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and owner_id = (select auth.uid())::text);

create policy "chat upload participant" on storage.objects for insert to authenticated
  with check (bucket_id = 'chat' and private.is_participant(((storage.foldername(name))[1])::bigint));
create policy "chat read participant" on storage.objects for select to authenticated
  using (bucket_id = 'chat' and private.is_participant(((storage.foldername(name))[1])::bigint));
create policy "chat delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'chat' and owner_id = (select auth.uid())::text);
