-- GTH: Grand Theft Heart · Supabase 설정
-- Supabase 대시보드 → SQL Editor → New query 에 전부 붙여넣고 Run 한 번.

-- 1) 프로필 (여친/남친 계정)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  nickname text not null,
  role text not null check (role in ('gf','bf')),
  invite_code text unique default upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6)),
  partner_id uuid references public.profiles(id),
  created_at timestamptz default now()
);
alter table public.profiles enable row level security;

drop policy if exists "profiles read self or partner" on public.profiles;
create policy "profiles read self or partner" on public.profiles
  for select using (id = auth.uid() or partner_id = auth.uid());

drop policy if exists "profiles insert self" on public.profiles;
create policy "profiles insert self" on public.profiles
  for insert with check (id = auth.uid() and partner_id is null);

drop policy if exists "profiles update self" on public.profiles;
create policy "profiles update self" on public.profiles
  for update using (id = auth.uid());

-- 닉네임만 직접 바꿀 수 있게 (파트너 연결은 아래 함수로만)
revoke update on public.profiles from authenticated, anon;
grant update (nickname) on public.profiles to authenticated;

-- 2) 남친이 초대코드로 여친과 연결하는 함수
create or replace function public.link_partner(code text)
returns uuid language plpgsql security definer set search_path = public as $$
declare gf_id uuid; my_role text;
begin
  select role into my_role from profiles where id = auth.uid();
  if my_role is distinct from 'bf' then raise exception '남친 계정만 연결할 수 있어'; end if;
  select id into gf_id from profiles where invite_code = upper(trim(code)) and role = 'gf';
  if gf_id is null then raise exception '초대코드를 찾을 수 없어'; end if;
  if exists (select 1 from profiles where id = gf_id and partner_id is not null and partner_id <> auth.uid()) then
    raise exception '이미 다른 계정과 연결된 코드야';
  end if;
  update profiles set partner_id = gf_id where id = auth.uid();
  update profiles set partner_id = auth.uid() where id = gf_id;
  return gf_id;
end $$;
revoke all on function public.link_partner(text) from public;
grant execute on function public.link_partner(text) to authenticated;

-- 3) 미션
create table if not exists public.missions (
  id uuid primary key default gen_random_uuid(),
  giver_id uuid not null references public.profiles(id) on delete cascade,
  doer_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  note text,
  icon text default '💗',
  hearts int not null default 1 check (hearts between 1 and 5),
  lat double precision not null,
  lng double precision not null,
  place text,
  status text not null default 'new' check (status in ('new','accepted','reported','done')),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
alter table public.missions enable row level security;

drop policy if exists "missions couple read" on public.missions;
create policy "missions couple read" on public.missions
  for select using (auth.uid() in (giver_id, doer_id));

drop policy if exists "missions send to partner" on public.missions;
create policy "missions send to partner" on public.missions
  for insert with check (
    giver_id = auth.uid()
    and doer_id = (select partner_id from public.profiles where id = auth.uid())
  );

drop policy if exists "missions couple update" on public.missions;
create policy "missions couple update" on public.missions
  for update using (auth.uid() in (giver_id, doer_id))
  with check (auth.uid() in (giver_id, doer_id));

drop policy if exists "missions giver delete" on public.missions;
create policy "missions giver delete" on public.missions
  for delete using (giver_id = auth.uid());

-- 4) 실시간 알림 켜기 (여러 번 실행해도 괜찮아)
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'missions') then
    alter publication supabase_realtime add table public.missions;
  end if;
end $$;
