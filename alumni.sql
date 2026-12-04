-- Alumni wall: run once in Supabase -> SQL Editor.
-- 1) Put the Ambassador's Google email in alumni_admins at the bottom.

create table if not exists alumni_admins (email text primary key);

create table if not exists alumni_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  name text not null,
  cohort text,
  role text default 'Student',
  profession text,
  region text,
  university text,
  field text,
  about text,
  mentor boolean default false,
  status text not null default 'pending' check (status in ('pending','approved','blocked')),
  created_at timestamptz default now()
);

-- Already ran an earlier version? This adds the new column:
alter table alumni_members add column if not exists profession text;

-- Contacts live in their own table so the database itself hides them.
create table if not exists alumni_contacts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  phone text, whatsapp text, linkedin text, email_public text,
  visibility text not null default 'hidden' check (visibility in ('hidden','alumni'))
);

create table if not exists alumni_posts (
  id bigint generated always as identity primary key,
  author_id uuid not null references auth.users(id) on delete cascade,
  author_name text,
  kind text not null default 'Advice',
  title text not null,
  body text,
  link text,
  deadline date,
  approved boolean not null default false,
  pinned boolean not null default false,
  created_at timestamptz default now()
);

create table if not exists alumni_messages (
  id bigint generated always as identity primary key,
  channel text not null,
  author_id uuid not null references auth.users(id) on delete cascade,
  author_name text,
  body text not null check (char_length(body) <= 1000),
  created_at timestamptz default now()
);
create index if not exists alumni_messages_ch on alumni_messages(channel, created_at desc);

-- Helpers
create or replace function is_alumni_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from alumni_admins where lower(email) = lower(coalesce(auth.jwt()->>'email','')));
$$;
create or replace function is_alumni_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select is_alumni_admin() or exists (select 1 from alumni_members where user_id = auth.uid() and status = 'approved');
$$;

-- Members cannot approve themselves
create or replace function alumni_guard() returns trigger language plpgsql as $$
begin
  if not is_alumni_admin() and new.status is distinct from old.status then
    raise exception 'Only the Ambassador can change status';
  end if;
  return new;
end $$;
drop trigger if exists alumni_guard_t on alumni_members;
create trigger alumni_guard_t before update on alumni_members for each row execute function alumni_guard();

alter table alumni_admins   enable row level security;
alter table alumni_members  enable row level security;
alter table alumni_contacts enable row level security;
alter table alumni_posts    enable row level security;
alter table alumni_messages enable row level security;

create policy adm_self on alumni_admins for select using (lower(email) = lower(coalesce(auth.jwt()->>'email','')));

create policy mem_read   on alumni_members for select using (user_id = auth.uid() or is_alumni_admin() or (status = 'approved' and is_alumni_ok()));
create policy mem_insert on alumni_members for insert with check ((user_id = auth.uid() and status = 'pending') or is_alumni_admin());
create policy mem_update on alumni_members for update using (user_id = auth.uid() or is_alumni_admin());
create policy mem_delete on alumni_members for delete using (user_id = auth.uid() or is_alumni_admin());

create policy con_read   on alumni_contacts for select using (user_id = auth.uid() or is_alumni_admin() or (visibility = 'alumni' and is_alumni_ok()));
create policy con_write  on alumni_contacts for all using (user_id = auth.uid() or is_alumni_admin()) with check (user_id = auth.uid() or is_alumni_admin());

create policy post_read   on alumni_posts for select using (is_alumni_ok() and (approved or author_id = auth.uid() or is_alumni_admin()));
create policy post_insert on alumni_posts for insert with check (is_alumni_ok() and author_id = auth.uid() and (approved = false or is_alumni_admin()));
create policy post_update on alumni_posts for update using (is_alumni_admin());
create policy post_delete on alumni_posts for delete using (author_id = auth.uid() or is_alumni_admin());

create policy msg_read   on alumni_messages for select using (is_alumni_ok());
create policy msg_insert on alumni_messages for insert with check (is_alumni_ok() and author_id = auth.uid());
create policy msg_delete on alumni_messages for delete using (author_id = auth.uid() or is_alumni_admin());

alter publication supabase_realtime add table alumni_messages;

-- 2) Replace with the Ambassador's Google email:
insert into alumni_admins (email) values ('edmondeddah999@gmail.com') on conflict do nothing;
