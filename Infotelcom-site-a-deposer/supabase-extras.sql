-- ════════════════════════════════════════════════════════════════════
-- INFOTELCOM — EXTRAS : partenaires, témoignages, blog, prospects, codes promo,
-- journal d'actions admin. À exécuter UNE fois (relançable sans risque).
-- Supabase > SQL Editor > New Query > Run.
-- À exécuter APRÈS : supabase-setup, supabase-security-fix, supabase-challenges,
-- supabase-payments et supabase-admin-space.
-- ════════════════════════════════════════════════════════════════════

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

-- ═══ 1. DEMANDES DE PARTENARIAT ═══
create table if not exists public.partner_requests (
  id           uuid default gen_random_uuid() primary key,
  org_name     text not null check (char_length(org_name) between 2 and 160),
  legal_status text,
  registration text,
  rep_name     text not null,
  rep_role     text,
  email        text not null,
  phone        text,
  country      text,
  collab_type  text,
  project      text not null check (char_length(project) >= 20),
  website      text,
  accepted     boolean not null default false,        -- a accepté les 10 conditions
  status       text not null default 'nouvelle' check (status in ('nouvelle','verification','discussion','validee','refusee')),
  notes        text,
  created_at   timestamptz default now()
);
alter table public.partner_requests enable row level security;
drop policy if exists "pr_insert" on public.partner_requests;
drop policy if exists "pr_admin"  on public.partner_requests;
create policy "pr_insert" on public.partner_requests for insert with check (accepted = true and status = 'nouvelle');
create policy "pr_admin"  on public.partner_requests for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 2. TÉMOIGNAGES (publiés seulement après validation par l'admin) ═══
create table if not exists public.testimonials (
  id         uuid default gen_random_uuid() primary key,
  name       text not null check (char_length(name) between 2 and 80),
  role       text,
  rating     int  not null default 5 check (rating between 1 and 5),
  message    text not null check (char_length(message) between 20 and 700),
  status     text not null default 'en_attente' check (status in ('en_attente','publie','refuse')),
  created_at timestamptz default now()
);
alter table public.testimonials enable row level security;
drop policy if exists "t_public" on public.testimonials;
drop policy if exists "t_insert" on public.testimonials;
drop policy if exists "t_admin"  on public.testimonials;
create policy "t_public" on public.testimonials for select using (status = 'publie' or public.is_admin());
create policy "t_insert" on public.testimonials for insert with check (status = 'en_attente');
create policy "t_admin"  on public.testimonials for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 3. BLOG / ACTUALITÉS ═══
create table if not exists public.posts (
  id           uuid default gen_random_uuid() primary key,
  slug         text unique not null check (slug ~ '^[a-z0-9-]{3,80}$'),
  title        text not null,
  category     text default 'Actualités',
  excerpt      text,
  content      text not null,
  cover_url    text,
  status       text not null default 'brouillon' check (status in ('brouillon','publie')),
  published_at timestamptz,
  created_at   timestamptz default now()
);
alter table public.posts enable row level security;
drop policy if exists "posts_public" on public.posts;
drop policy if exists "posts_admin"  on public.posts;
create policy "posts_public" on public.posts for select using (status = 'publie' or public.is_admin());
create policy "posts_admin"  on public.posts for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 4. SUIVI DES CLIENTS ET PROSPECTS (admin uniquement) ═══
create table if not exists public.prospects (
  id         uuid default gen_random_uuid() primary key,
  org_name   text not null,
  contact    text,
  email      text,
  phone      text,
  sector     text,
  source     text,
  stage      text not null default 'a_contacter' check (stage in ('a_contacter','contacte','discussion','signe','perdu')),
  value      numeric,
  next_step  text,
  next_date  date,
  notes      text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
alter table public.prospects enable row level security;
drop policy if exists "prospects_admin" on public.prospects;
create policy "prospects_admin" on public.prospects for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 5. CODES PROMO (appliqués côté base : impossible de tricher depuis le navigateur) ═══
create table if not exists public.promo_codes (
  code       text primary key check (code = upper(code) and char_length(code) between 3 and 30),
  percent    int  check (percent between 1 and 100),
  fixed      numeric check (fixed > 0),
  max_uses   int,
  uses       int not null default 0,
  expires_at date,
  active     boolean not null default true,
  note       text,
  created_at timestamptz default now(),
  check ((percent is not null) <> (fixed is not null))
);
alter table public.promo_codes enable row level security;
drop policy if exists "promo_admin" on public.promo_codes;
create policy "promo_admin" on public.promo_codes for all using (public.is_admin()) with check (public.is_admin());

alter table public.commandes add column if not exists promo_code text;
alter table public.commandes add column if not exists discount   numeric not null default 0;

-- Vérification publique d'un code (sans révéler la liste des codes)
create or replace function public.check_promo(p_code text, p_item text)
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare pc public.promo_codes%rowtype; c public.catalogue%rowtype; d numeric;
begin
  select * into pc from public.promo_codes where code = upper(trim(p_code)) and active;
  if not found or (pc.expires_at is not null and pc.expires_at < current_date) or (pc.max_uses is not null and pc.uses >= pc.max_uses) then
    return jsonb_build_object('ok', false);
  end if;
  select * into c from public.catalogue where id = p_item and active;
  if not found then return jsonb_build_object('ok', false); end if;
  d := case when pc.percent is not null then round(c.amount * pc.percent / 100.0) else least(pc.fixed, c.amount - 1) end;
  return jsonb_build_object('ok', true, 'discount', d, 'amount', c.amount - d, 'label', case when pc.percent is not null then '-' || pc.percent || ' %' else '-' || pc.fixed || ' FCFA' end);
end; $$;
grant execute on function public.check_promo(text, text) to anon, authenticated;

-- Le prix reste imposé par la base ; le code promo est revalidé à l'insertion
create or replace function public.commandes_before_insert()
returns trigger language plpgsql security definer set search_path = public
as $$
declare c public.catalogue%rowtype; pc public.promo_codes%rowtype; d numeric := 0;
begin
  select * into c from public.catalogue where id = new.item_id and active;
  if not found then raise exception 'Article inconnu ou indisponible'; end if;
  if new.promo_code is not null and trim(new.promo_code) <> '' then
    select * into pc from public.promo_codes where code = upper(trim(new.promo_code)) and active;
    if found and (pc.expires_at is null or pc.expires_at >= current_date) and (pc.max_uses is null or pc.uses < pc.max_uses) then
      d := case when pc.percent is not null then round(c.amount * pc.percent / 100.0) else least(pc.fixed, c.amount - 1) end;
      update public.promo_codes set uses = uses + 1 where code = pc.code;
      new.promo_code := pc.code;
    else
      new.promo_code := null;
    end if;
  else
    new.promo_code := null;
  end if;
  new.discount := d;
  new.amount := c.amount - d; new.currency := c.currency; new.item_title := c.title;
  new.status := 'en_attente'; new.paid_at := null;
  if auth.uid() is not null then new.user_id := auth.uid(); else new.user_id := null; end if;
  return new;
end;
$$;
drop trigger if exists trg_commandes_before_insert on public.commandes;
create trigger trg_commandes_before_insert before insert on public.commandes
  for each row execute procedure public.commandes_before_insert();

-- ═══ 6. JOURNAL DES ACTIONS ADMIN (rempli automatiquement par la base) ═══
create table if not exists public.admin_audit (
  id         bigint generated always as identity primary key,
  at         timestamptz not null default now(),
  actor      uuid,
  actor_mail text,
  action     text not null,      -- INSERT / UPDATE / DELETE
  tbl        text not null,
  row_id     text,
  detail     text
);
alter table public.admin_audit enable row level security;
drop policy if exists "audit_admin_read" on public.admin_audit;
create policy "audit_admin_read" on public.admin_audit for select using (public.is_admin());
-- aucune politique d'écriture : seul le trigger (security definer) écrit

create or replace function public.log_admin_action()
returns trigger language plpgsql security definer set search_path = public
as $$
declare r jsonb; mail text;
begin
  if not public.is_admin() then return coalesce(new, old); end if;   -- on ne journalise que les actions d'un admin
  r := to_jsonb(coalesce(new, old));
  select email into mail from auth.users where id = auth.uid();
  insert into public.admin_audit(actor, actor_mail, action, tbl, row_id, detail)
  values (auth.uid(), mail, tg_op, tg_table_name, coalesce(r->>'id', r->>'code', r->>'reference'),
          left(coalesce(r->>'title', r->>'org_name', r->>'name', r->>'reference', r->>'code', r->>'status', ''), 120));
  return coalesce(new, old);
end; $$;

do $$
declare t text;
begin
  foreach t in array array['commandes','catalogue','ateliers','posts','testimonials','prospects','promo_codes','partner_requests','certificats','formations','admin_documents','documents_emis']
  loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists trg_audit on public.%I', t);
      execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute procedure public.log_admin_action()', t);
    end if;
  end loop;
end $$;

-- ═══ 7. ESPACE APPRENANT : mes ateliers (par e-mail du compte) ═══
create or replace function public.my_atelier_registrations()
returns table(title text, starts_at timestamptz, created_at timestamptz)
language sql stable security definer set search_path = public
as $$
  select a.title, a.starts_at, i.created_at
  from public.atelier_inscriptions i join public.ateliers a on a.id = i.atelier_id
  where lower(i.email) = lower((select email from auth.users where id = auth.uid()))
  order by i.created_at desc;
$$;
grant execute on function public.my_atelier_registrations() to authenticated;

-- ═══ 8. TABLEAU DE BORD : chiffres agrégés (admin uniquement) ═══
create or replace function public.admin_dashboard()
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare res jsonb;
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  select jsonb_build_object(
    'orders_total',   (select count(*) from public.commandes),
    'orders_paid',    (select count(*) from public.commandes where status = 'paye'),
    'orders_pending', (select count(*) from public.commandes where status = 'en_attente'),
    'revenue',        (select coalesce(sum(amount),0) from public.commandes where status = 'paye'),
    'revenue_30d',    (select coalesce(sum(amount),0) from public.commandes where status = 'paye' and coalesce(paid_at, created_at) > now() - interval '30 days'),
    'registrations',  (select count(*) from public.atelier_inscriptions),
    'messages',       (select count(*) from public.messages),
    'partner_new',    (select count(*) from public.partner_requests where status = 'nouvelle'),
    'testimonials_pending', (select count(*) from public.testimonials where status = 'en_attente'),
    'prospects_open', (select count(*) from public.prospects where stage in ('a_contacter','contacte','discussion')),
    'views_30d',      (select count(*) from public.page_views where created_at > now() - interval '30 days'),
    'revenue_by_month', (select coalesce(jsonb_agg(x order by x->>'m'), '[]'::jsonb) from (
        select jsonb_build_object('m', to_char(date_trunc('month', coalesce(paid_at, created_at)), 'YYYY-MM'), 'v', sum(amount)) x
        from public.commandes where status = 'paye' and coalesce(paid_at, created_at) > now() - interval '6 months' group by 1) s),
    'orders_by_status', (select coalesce(jsonb_object_agg(status, n), '{}'::jsonb) from (select status, count(*) n from public.commandes group by status) s),
    'views_by_day',     (select coalesce(jsonb_agg(x order by x->>'d'), '[]'::jsonb) from (
        select jsonb_build_object('d', to_char(created_at::date, 'MM-DD'), 'v', count(*)) x
        from public.page_views where created_at > now() - interval '14 days' group by created_at::date) s)
  ) into res;
  return res;
end; $$;
grant execute on function public.admin_dashboard() to authenticated;

select 'Setup EXTRAS terminé : partenaires, témoignages, blog, prospects, codes promo, journal' as status;
