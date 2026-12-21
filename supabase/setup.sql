-- GTH: Grand Theft Heart · Supabase 설정
-- Supabase 대시보드 → SQL Editor → New query 에 전부 붙여넣고 Run 한 번.
-- 여러 번 실행해도 괜찮아 (이미 있는 건 건너뛰고, 바뀐 규칙만 새로 덮어써).

-- =====================================================================
-- 1) 프로필 (여친/남친 계정)
-- =====================================================================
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

-- 남친이 초대코드로 여친과 연결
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

-- =====================================================================
-- 2) 미션
-- =====================================================================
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
alter table public.missions add column if not exists deadline timestamptz;  -- 비어 있으면 시간 제한 없음
alter table public.missions enable row level security;

drop policy if exists "missions couple read" on public.missions;
create policy "missions couple read" on public.missions
  for select using (auth.uid() in (giver_id, doer_id));
drop policy if exists "missions send to partner" on public.missions;
create policy "missions send to partner" on public.missions
  for insert with check (
    giver_id = auth.uid()
    and doer_id = (select partner_id from public.profiles where id = auth.uid())
    and exists (select 1 from public.profiles where id = auth.uid() and role = 'gf')
  );
drop policy if exists "missions couple update" on public.missions;
create policy "missions couple update" on public.missions
  for update using (auth.uid() in (giver_id, doer_id))
  with check (auth.uid() in (giver_id, doer_id));
drop policy if exists "missions giver delete" on public.missions;
create policy "missions giver delete" on public.missions
  for delete using (giver_id = auth.uid());

-- 미션 규칙: 새로 만들 땐 항상 '새 퀘스트', 시간 제한은 최대 24시간
create or replace function public.gth_mission_before_insert()
returns trigger language plpgsql as $$
begin
  new.status := 'new';
  new.created_at := now(); new.updated_at := now();
  if new.deadline is not null then new.deadline := now() + interval '24 hours'; end if;
  return new;
end $$;
drop trigger if exists gth_mission_before_insert on public.missions;
create trigger gth_mission_before_insert before insert on public.missions
  for each row execute function public.gth_mission_before_insert();

-- 미션 규칙: 수락·성공 요청은 남친만, 성공·다시 해줘는 여친만, 시간 지나면 수락·요청 불가
create or replace function public.gth_mission_before_update()
returns trigger language plpgsql as $$
declare u uuid := auth.uid();
begin
  if u is null then return new; end if;  -- 관리자(대시보드)에서 직접 고칠 때는 통과
  if u <> old.giver_id and (new.title, new.note, new.icon, new.hearts, new.lat, new.lng, new.place, new.deadline, new.giver_id, new.doer_id)
     is distinct from (old.title, old.note, old.icon, old.hearts, old.lat, old.lng, old.place, old.deadline, old.giver_id, old.doer_id) then
    raise exception '미션 내용은 여친만 바꿀 수 있어';
  end if;
  if new.status is distinct from old.status then
    if old.deadline is not null and old.deadline < now() and new.status in ('accepted','reported') and u = old.doer_id then
      raise exception '시간이 지난 미션이야';
    end if;
    if    old.status = 'new'      and new.status = 'accepted' and u = old.doer_id  then null;
    elsif old.status = 'accepted' and new.status = 'reported' and u = old.doer_id  then null;
    elsif old.status in ('accepted','reported') and new.status = 'done' and u = old.giver_id then null;
    elsif old.status = 'reported' and new.status = 'accepted' and u = old.giver_id then null;
    else raise exception '이 단계로는 바꿀 수 없어';
    end if;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists gth_mission_before_update on public.missions;
create trigger gth_mission_before_update before update on public.missions
  for each row execute function public.gth_mission_before_update();

-- =====================================================================
-- 3) 하트 상점
-- =====================================================================
create table if not exists public.items (
  id uuid primary key default gen_random_uuid(),
  gf_id uuid not null references public.profiles(id) on delete cascade,
  title text not null check (char_length(title) between 1 and 30),
  note text,
  icon text default '🎁',
  price int not null check (price between 1 and 999),
  active boolean not null default true,
  created_at timestamptz default now()
);
alter table public.items enable row level security;
drop policy if exists "items couple read" on public.items;
create policy "items couple read" on public.items
  for select using (gf_id = auth.uid() or gf_id = (select partner_id from public.profiles where id = auth.uid()));
drop policy if exists "items gf insert" on public.items;
create policy "items gf insert" on public.items
  for insert with check (gf_id = auth.uid() and exists (select 1 from public.profiles where id = auth.uid() and role = 'gf'));
drop policy if exists "items gf update" on public.items;
create policy "items gf update" on public.items
  for update using (gf_id = auth.uid()) with check (gf_id = auth.uid());
drop policy if exists "items gf delete" on public.items;
create policy "items gf delete" on public.items
  for delete using (gf_id = auth.uid());

create table if not exists public.purchases (
  id uuid primary key default gen_random_uuid(),
  item_id uuid references public.items(id) on delete set null,
  buyer_id uuid not null references public.profiles(id) on delete cascade,
  gf_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  icon text,
  price int not null,
  status text not null default 'bought' check (status in ('bought','given')),
  created_at timestamptz default now()
);
alter table public.purchases enable row level security;
drop policy if exists "purchases couple read" on public.purchases;
create policy "purchases couple read" on public.purchases
  for select using (auth.uid() in (buyer_id, gf_id));
drop policy if exists "purchases gf update" on public.purchases;
create policy "purchases gf update" on public.purchases
  for update using (gf_id = auth.uid()) with check (gf_id = auth.uid());
-- 구매(insert)는 아래 buy_item 함수로만 가능 (하트가 충분한지 서버에서 확인)

create or replace function public.gth_heart_balance(uid uuid)
returns int language sql stable security definer set search_path = public as $$
  select (coalesce((select sum(hearts) from missions where doer_id = uid and status = 'done'), 0)
        - coalesce((select sum(price) from purchases where buyer_id = uid), 0))::int
$$;

create or replace function public.buy_item(p_item uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_role text; v_partner uuid; it record; bal int; pid uuid;
begin
  select role, partner_id into v_role, v_partner from profiles where id = auth.uid();
  if v_role is distinct from 'bf' then raise exception '남친 계정만 살 수 있어'; end if;
  perform pg_advisory_xact_lock(hashtext('gth_buy_' || auth.uid()::text));
  select * into it from items where id = p_item and active and gf_id = v_partner;
  if not found then raise exception '살 수 없는 아이템이야'; end if;
  bal := gth_heart_balance(auth.uid());
  if bal < it.price then raise exception '하트가 부족해 (보유 %하트, 필요 %하트)', bal, it.price; end if;
  insert into purchases (item_id, buyer_id, gf_id, title, icon, price)
    values (it.id, auth.uid(), it.gf_id, it.title, it.icon, it.price) returning id into pid;
  return pid;
end $$;

-- =====================================================================
-- 4) 알림 (앱 안 알림 탭 + 폰 푸시)
-- =====================================================================
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  to_id uuid not null references public.profiles(id) on delete cascade,
  from_id uuid references public.profiles(id) on delete set null,
  kind text not null,
  title text not null,
  body text,
  ref_id uuid,
  read boolean not null default false,
  pushed boolean not null default false,
  created_at timestamptz default now()
);
create index if not exists notifications_to_idx on public.notifications (to_id, created_at desc);
alter table public.notifications enable row level security;
drop policy if exists "notifications own read" on public.notifications;
create policy "notifications own read" on public.notifications
  for select using (to_id = auth.uid());
drop policy if exists "notifications own update" on public.notifications;
create policy "notifications own update" on public.notifications
  for update using (to_id = auth.uid()) with check (to_id = auth.uid());
drop policy if exists "notifications own delete" on public.notifications;
create policy "notifications own delete" on public.notifications
  for delete using (to_id = auth.uid());

create or replace function public.gth_notify(p_to uuid, p_from uuid, p_kind text, p_title text, p_body text, p_ref uuid)
returns void language sql security definer set search_path = public as $$
  insert into notifications (to_id, from_id, kind, title, body, ref_id) values (p_to, p_from, p_kind, p_title, p_body, p_ref);
$$;

create or replace function public.gth_nick(uid uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce((select nickname from profiles where id = uid), '파트너')
$$;

-- 미션 알림
create or replace function public.gth_mission_notify()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform gth_notify(new.doer_id, new.giver_id, 'mission_new', '새 퀘스트 도착',
      new.title || case when new.deadline is not null then ' · 24시간 안에' else '' end, new.id);
  elsif new.status is distinct from old.status then
    if new.status = 'accepted' and old.status = 'new' then
      perform gth_notify(new.giver_id, new.doer_id, 'accepted', gth_nick(new.doer_id) || ' 미션 수락', new.title, new.id);
    elsif new.status = 'reported' then
      perform gth_notify(new.giver_id, new.doer_id, 'requested', '미션 성공 요청', gth_nick(new.doer_id) || ': ' || new.title, new.id);
    elsif new.status = 'done' then
      perform gth_notify(new.doer_id, new.giver_id, 'done', '미션 성공! +' || new.hearts || '하트', new.title, new.id);
    elsif new.status = 'accepted' and old.status = 'reported' then
      perform gth_notify(new.doer_id, new.giver_id, 'redo', '다시 해달래', new.title, new.id);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists gth_mission_notify on public.missions;
create trigger gth_mission_notify after insert or update on public.missions
  for each row execute function public.gth_mission_notify();

-- 상점 알림
create or replace function public.gth_shop_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare bf uuid;
begin
  if tg_table_name = 'items' then
    select partner_id into bf from profiles where id = new.gf_id;
    if bf is not null then perform gth_notify(bf, new.gf_id, 'shop_new', '상점에 새 아이템', new.title || ' · ' || new.price || '하트', new.id); end if;
  elsif tg_op = 'INSERT' then
    perform gth_notify(new.gf_id, new.buyer_id, 'bought', gth_nick(new.buyer_id) || ' 아이템 구매', new.title || ' · ' || new.price || '하트', new.id);
  elsif new.status = 'given' and old.status is distinct from 'given' then
    perform gth_notify(new.buyer_id, new.gf_id, 'given', '아이템 받기 완료', new.title, new.id);
  end if;
  return new;
end $$;
drop trigger if exists gth_items_notify on public.items;
create trigger gth_items_notify after insert on public.items
  for each row execute function public.gth_shop_notify();
drop trigger if exists gth_purchases_notify on public.purchases;
create trigger gth_purchases_notify after insert or update on public.purchases
  for each row execute function public.gth_shop_notify();

-- 폰 푸시 구독 정보
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text unique not null,
  p256dh text not null,
  auth text not null,
  created_at timestamptz default now()
);
alter table public.push_subscriptions enable row level security;
drop policy if exists "push own read" on public.push_subscriptions;
create policy "push own read" on public.push_subscriptions
  for select using (user_id = auth.uid());
drop policy if exists "push own delete" on public.push_subscriptions;
create policy "push own delete" on public.push_subscriptions
  for delete using (user_id = auth.uid());

create or replace function public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception '로그인이 필요해'; end if;
  delete from push_subscriptions where endpoint = p_endpoint;
  insert into push_subscriptions (user_id, endpoint, p256dh, auth) values (auth.uid(), p_endpoint, p_p256dh, p_auth);
end $$;

-- =====================================================================
-- 4-2) 프로필 사진 · 아이디 변경 · 내 장소 · 위치 공유
-- =====================================================================
alter table public.profiles add column if not exists avatar text;          -- 작은 JPEG 사진 (data URL)
alter table public.profiles add column if not exists login_email text;     -- 로그인용 내부 이메일 (아이디를 바꿔도 그대로)
update public.profiles set login_email = username || '@gth.app' where login_email is null;
alter table public.profiles drop constraint if exists profiles_avatar_size;
alter table public.profiles add constraint profiles_avatar_size check (avatar is null or char_length(avatar) < 200000);
alter table public.profiles drop constraint if exists profiles_username_format;
alter table public.profiles add constraint profiles_username_format check (username ~ '^[a-z0-9_]{3,20}$') not valid;
alter table public.profiles drop constraint if exists profiles_nickname_len;
alter table public.profiles add constraint profiles_nickname_len check (char_length(nickname) between 1 and 10) not valid;

-- 아이디 → 로그인 이메일 찾기 (아이디를 바꿔도 로그인되게)
create or replace function public.login_email(p_username text)
returns text language sql stable security definer set search_path = public as $$
  select login_email from profiles where username = lower(trim(p_username))
$$;

-- 내 장소 (집, 학교 …): 만든 사람과 연인이 같이 봄
create table if not exists public.places (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null,
  name text not null check (char_length(name) between 1 and 20),
  lat double precision not null,
  lng double precision not null,
  created_at timestamptz default now()
);
alter table public.places enable row level security;
drop policy if exists "places couple read" on public.places;
create policy "places couple read" on public.places
  for select using (owner_id = auth.uid() or owner_id = (select partner_id from public.profiles where id = auth.uid()));
drop policy if exists "places own write" on public.places;
create policy "places own write" on public.places
  for insert with check (owner_id = auth.uid());
drop policy if exists "places own update" on public.places;
create policy "places own update" on public.places
  for update using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "places own delete" on public.places;
create policy "places own delete" on public.places
  for delete using (owner_id = auth.uid());

-- 위치 공유: 공유를 켠 사람의 위치만 연인이 볼 수 있음
create table if not exists public.locations (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  lat double precision not null,
  lng double precision not null,
  sharing boolean not null default true,
  updated_at timestamptz default now()
);
alter table public.locations enable row level security;
drop policy if exists "locations read" on public.locations;
create policy "locations read" on public.locations
  for select using (user_id = auth.uid() or (sharing and user_id = (select partner_id from public.profiles where id = auth.uid())));
drop policy if exists "locations own insert" on public.locations;
create policy "locations own insert" on public.locations
  for insert with check (user_id = auth.uid());
drop policy if exists "locations own update" on public.locations;
create policy "locations own update" on public.locations
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "locations own delete" on public.locations;
create policy "locations own delete" on public.locations
  for delete using (user_id = auth.uid());

-- =====================================================================
-- 5) 권한 (최근 Supabase는 자동으로 안 줘서 꼭 필요해. 실제 접근 범위는 위의 RLS가 정해)
-- =====================================================================
grant usage on schema public to anon, authenticated;
grant select on public.profiles to anon;
grant select, insert on public.profiles to authenticated;
revoke update on public.profiles from authenticated, anon;
grant update (nickname, avatar, username) on public.profiles to authenticated;
grant select, insert, update, delete on public.places to authenticated;
grant select, insert, update, delete on public.locations to authenticated;
grant select, insert, update, delete on public.missions to authenticated;
grant select, insert, update, delete on public.items to authenticated;
grant select on public.purchases to authenticated;
grant update (status) on public.purchases to authenticated;
grant select, delete on public.notifications to authenticated;
grant update (read) on public.notifications to authenticated;
grant select, delete on public.push_subscriptions to authenticated;

revoke all on function public.link_partner(text) from public;
revoke all on function public.buy_item(uuid) from public;
revoke all on function public.save_push_subscription(text, text, text) from public;
revoke all on function public.gth_heart_balance(uuid) from public, anon, authenticated;
revoke all on function public.gth_notify(uuid, uuid, text, text, text, uuid) from public, anon, authenticated;
revoke all on function public.gth_nick(uuid) from public, anon, authenticated;
grant execute on function public.link_partner(text) to authenticated;
grant execute on function public.buy_item(uuid) to authenticated;
grant execute on function public.save_push_subscription(text, text, text) to authenticated;
revoke all on function public.login_email(text) from public;
grant execute on function public.login_email(text) to anon, authenticated;

-- =====================================================================
-- 6) 실시간 업데이트 켜기
-- =====================================================================
do $$
declare t text;
begin
  foreach t in array array['missions','items','purchases','notifications','places','locations','profiles'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
