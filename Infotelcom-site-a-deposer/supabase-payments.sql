-- ═══════════════════════════════════════════════════════════════
-- INFOTELCOM — PAIEMENTS (formations, abonnements) — à exécuter UNE fois
-- Supabase > SQL Editor > New Query > Run. Relançable sans risque.
-- À exécuter APRÈS supabase-setup et supabase-security-fix.sql.
-- ═══════════════════════════════════════════════════════════════

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

-- ═══ 1. CATALOGUE (prix officiels : la base fait foi, pas le navigateur) ═══
create table if not exists public.catalogue (
  id        text primary key,                       -- ex. formation-cyber, plan-pro
  type      text not null check (type in ('formation','abonnement')),
  title     text not null,
  amount    numeric not null check (amount > 0),
  currency  text not null default 'FCFA',
  period    text,                                   -- ex. « /mois »
  active    boolean not null default true
);

insert into public.catalogue (id, type, title, amount, period) values
  ('formation-web-fullstack', 'formation',  'Développement Web Full Stack',        150000, null),
  ('formation-cloud-devops',  'formation',  'Administration Cloud & DevOps',       160000, null),
  ('formation-cyber',         'formation',  'Cybersécurité & Hacking Éthique',     180000, null),
  ('formation-data-ml',       'formation',  'Data Science & Machine Learning',     190000, null),
  ('formation-marketing-seo', 'formation',  'Marketing Numérique & SEO',            90000, null),
  ('formation-uxui',          'formation',  'UX/UI Design Avancé',                 100000, null),
  ('plan-starter',            'abonnement', 'Abonnement Starter',                    5000, '/mois'),
  ('plan-pro',                'abonnement', 'Abonnement Pro',                       20000, '/mois')
on conflict (id) do nothing;   -- pour changer un prix : le modifier dans Table Editor > catalogue

-- ═══ 2. COMMANDES ═══
create table if not exists public.commandes (
  id              uuid default gen_random_uuid() primary key,
  reference       text not null unique,
  user_id         uuid references public.profiles(id) on delete set null,
  customer_name   text not null,
  customer_email  text not null,
  customer_phone  text,
  item_id         text not null references public.catalogue(id),
  item_title      text,
  amount          numeric not null,
  currency        text not null default 'FCFA',
  method          text not null check (method in ('carte','mtn_momo','airtel_money','virement','whatsapp')),
  status          text not null default 'en_attente' check (status in ('en_attente','paye','refuse','rembourse','annule')),
  tx_ref          text,          -- numéro de transaction communiqué par le client
  notes           text,
  created_at      timestamptz default now(),
  paid_at         timestamptz
);
create index if not exists idx_commandes_created on public.commandes(created_at desc);

-- Le montant est TOUJOURS repris du catalogue (impossible de payer moins en modifiant la page)
create or replace function public.commandes_before_insert()
returns trigger language plpgsql security definer set search_path = public
as $$
declare c public.catalogue%rowtype;
begin
  select * into c from public.catalogue where id = new.item_id and active;
  if not found then raise exception 'Article inconnu ou indisponible'; end if;
  new.amount := c.amount; new.currency := c.currency; new.item_title := c.title;
  new.status := 'en_attente'; new.paid_at := null;
  if auth.uid() is not null then new.user_id := auth.uid(); else new.user_id := null; end if;
  return new;
end;
$$;
drop trigger if exists trg_commandes_before_insert on public.commandes;
create trigger trg_commandes_before_insert before insert on public.commandes
  for each row execute procedure public.commandes_before_insert();

-- ═══ 3. SÉCURITÉ ═══
alter table public.catalogue enable row level security;
alter table public.commandes enable row level security;

drop policy if exists "catalogue_select" on public.catalogue;
drop policy if exists "catalogue_admin"  on public.catalogue;
create policy "catalogue_select" on public.catalogue for select using (active or public.is_admin());
create policy "catalogue_admin"  on public.catalogue for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "commandes_insert" on public.commandes;
drop policy if exists "commandes_select" on public.commandes;
drop policy if exists "commandes_admin"  on public.commandes;
-- n'importe qui (connecté ou non) peut passer commande ; seuls l'acheteur connecté et les admins la relisent
create policy "commandes_insert" on public.commandes for insert with check (char_length(reference) between 8 and 30);
create policy "commandes_select" on public.commandes for select using (user_id = auth.uid() or public.is_admin());
create policy "commandes_admin"  on public.commandes for all using (public.is_admin()) with check (public.is_admin());

select 'Setup PAIEMENTS terminé : catalogue (' || (select count(*) from public.catalogue) || ' articles), commandes' as status;
