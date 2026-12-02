-- =========================================================
-- Blocnum - Supabase schema
-- Run in Supabase Dashboard > SQL Editor
-- =========================================================

-- 1) users : profile linked to Supabase Auth (auth.users)
create table public.users (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text unique,
  full_name   text,
  avatar_url  text,
  created_at  timestamptz not null default now()
);

-- Auto-create a profile row when a user signs up
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.users (id, email, full_name)
  values (new.id, new.email, new.raw_user_meta_data->>'full_name');
  return new;
end; $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 2) folders : parent_id optional for sub-folders
create table public.folders (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.users(id) on delete cascade,
  parent_id   uuid references public.folders(id) on delete cascade,
  name        text not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index on public.folders(user_id);
create index on public.folders(parent_id);

-- 3) notes : folder_id NULL = note not in any folder
create table public.notes (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.users(id) on delete cascade,
  folder_id   uuid references public.folders(id) on delete set null,
  title       text not null default '',
  content     text default '',
  is_pinned   boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index on public.notes(user_id);
create index on public.notes(folder_id);

-- 4) tags : e.g. important, work, idea
create table public.tags (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.users(id) on delete cascade,
  name        text not null,
  color       text,
  created_at  timestamptz not null default now(),
  unique (user_id, name)
);

-- 5) note_tags : Many-to-Many notes <-> tags
create table public.note_tags (
  note_id  uuid not null references public.notes(id) on delete cascade,
  tag_id   uuid not null references public.tags(id) on delete cascade,
  primary key (note_id, tag_id)
);
create index on public.note_tags(tag_id);

-- 6) tasks (V2) : tasks & reminders, optionally linked to a note
create table public.tasks (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.users(id) on delete cascade,
  note_id       uuid references public.notes(id) on delete set null,
  title         text not null,
  is_done       boolean not null default false,
  due_at        timestamptz,
  remind_at     timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index on public.tasks(user_id);
create index on public.tasks(note_id);

-- updated_at trigger
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end; $$;

create trigger folders_updated before update on public.folders
  for each row execute function public.set_updated_at();
create trigger notes_updated before update on public.notes
  for each row execute function public.set_updated_at();
create trigger tasks_updated before update on public.tasks
  for each row execute function public.set_updated_at();

-- =========================================================
-- Row Level Security : each user sees only their own data
-- =========================================================
alter table public.users     enable row level security;
alter table public.folders   enable row level security;
alter table public.notes     enable row level security;
alter table public.tags      enable row level security;
alter table public.note_tags enable row level security;
alter table public.tasks     enable row level security;

create policy "own profile" on public.users
  for all using (auth.uid() = id) with check (auth.uid() = id);

create policy "own folders" on public.folders
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "own notes" on public.notes
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "own tags" on public.tags
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "own tasks" on public.tasks
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "own note_tags" on public.note_tags
  for all using (
    exists (select 1 from public.notes n where n.id = note_id and n.user_id = auth.uid())
  ) with check (
    exists (select 1 from public.notes n where n.id = note_id and n.user_id = auth.uid())
    and exists (select 1 from public.tags t where t.id = tag_id and t.user_id = auth.uid())
  );
