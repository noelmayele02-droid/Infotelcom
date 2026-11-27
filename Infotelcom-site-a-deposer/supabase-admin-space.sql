-- ═══════════════════════════════════════════════════════════════
-- INFOTELCOM — ESPACE ADMIN : ateliers publics + documents CONFIDENTIELS
-- À exécuter APRÈS supabase-setup, supabase-security-fix.sql et supabase-payments.sql.
-- Relançable sans risque.
-- ═══════════════════════════════════════════════════════════════
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

-- ═══ 1. ATELIERS (visibles sur le site quand status = 'published') ═══
create table if not exists public.ateliers (
  id          uuid default gen_random_uuid() primary key,
  title       text not null,
  description text,
  starts_at   timestamptz,
  duration    text,
  mode        text default 'En ligne',
  location    text,
  price       numeric not null default 0 check (price >= 0),
  seats       integer,
  image_url   text,
  status      text not null default 'draft' check (status in ('published','draft')),
  created_at  timestamptz default now()
);
create table if not exists public.atelier_inscriptions (
  id          uuid default gen_random_uuid() primary key,
  atelier_id  uuid not null references public.ateliers(id) on delete cascade,
  name        text not null,
  email       text not null,
  phone       text,
  created_at  timestamptz default now()
);
alter table public.ateliers enable row level security;
alter table public.atelier_inscriptions enable row level security;
drop policy if exists "ateliers_public" on public.ateliers;
drop policy if exists "ateliers_admin"  on public.ateliers;
create policy "ateliers_public" on public.ateliers for select using (status = 'published' or public.is_admin());
create policy "ateliers_admin"  on public.ateliers for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "ai_insert" on public.atelier_inscriptions;
drop policy if exists "ai_admin"  on public.atelier_inscriptions;
create policy "ai_insert" on public.atelier_inscriptions for insert
  with check (char_length(name) between 2 and 100 and char_length(email) between 5 and 120
              and exists (select 1 from public.ateliers a where a.id = atelier_id and a.status = 'published'));
create policy "ai_admin" on public.atelier_inscriptions for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 2. Prix payants → catalogue de paiement (automatique) ═══
alter table public.catalogue drop constraint if exists catalogue_type_check;
alter table public.catalogue add constraint catalogue_type_check check (type in ('formation','abonnement','atelier'));

create or replace function public.sync_catalogue()
returns trigger language plpgsql security definer set search_path = public as $$
declare k text; t text; p numeric; ok boolean;
begin
  if tg_table_name = 'ateliers' then k := 'atelier-' || new.id; t := 'atelier'; p := new.price; ok := new.status = 'published';
  else k := 'formation-' || new.id; t := 'formation'; p := new.price; ok := new.status = 'published'; end if;
  if p is not null and p > 0 then
    insert into public.catalogue (id, type, title, amount, active) values (k, t, new.title, p, ok)
    on conflict (id) do update set title = excluded.title, amount = excluded.amount, active = excluded.active;
  else
    update public.catalogue set active = false where id = k;
  end if;
  return new;
end; $$;
drop trigger if exists trg_sync_atelier on public.ateliers;
create trigger trg_sync_atelier after insert or update on public.ateliers for each row execute procedure public.sync_catalogue();
drop trigger if exists trg_sync_formation on public.formations;
create trigger trg_sync_formation after insert or update on public.formations for each row execute procedure public.sync_catalogue();

-- Les formations publiées sont lisibles par tous (pour l'affichage sur le site)
alter table public.formations enable row level security;
drop policy if exists "formations_public_read" on public.formations;
create policy "formations_public_read" on public.formations for select using (status = 'published' or public.is_admin());
drop policy if exists "formations_admin_write" on public.formations;
create policy "formations_admin_write" on public.formations for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 3. DOCUMENTS CONFIDENTIELS (jamais publics) ═══
-- Bucket PRIVÉ : aucun lien public, lecture uniquement via lien temporaire signé pour un admin connecté.
insert into storage.buckets (id, name, public) values ('admin-docs', 'admin-docs', false)
on conflict (id) do update set public = false;

create table if not exists public.admin_documents (
  id          uuid default gen_random_uuid() primary key,
  title       text not null,
  category    text default 'Administratif',
  file_path   text not null,
  file_name   text,
  size_bytes  bigint,
  uploaded_by uuid references public.profiles(id) on delete set null,
  created_at  timestamptz default now()
);
alter table public.admin_documents enable row level security;
drop policy if exists "docs_admin" on public.admin_documents;
create policy "docs_admin" on public.admin_documents for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admin_docs_select" on storage.objects;
drop policy if exists "admin_docs_insert" on storage.objects;
drop policy if exists "admin_docs_update" on storage.objects;
drop policy if exists "admin_docs_delete" on storage.objects;
create policy "admin_docs_select" on storage.objects for select using (bucket_id = 'admin-docs' and public.is_admin());
create policy "admin_docs_insert" on storage.objects for insert with check (bucket_id = 'admin-docs' and public.is_admin());
create policy "admin_docs_update" on storage.objects for update using (bucket_id = 'admin-docs' and public.is_admin());
create policy "admin_docs_delete" on storage.objects for delete using (bucket_id = 'admin-docs' and public.is_admin());

select 'Espace admin prêt : ateliers, documents privés, formations publiques' as status;

-- ═══ 4. COORDONNÉES BANCAIRES PROTÉGÉES (IBAN jamais dans le code du site) ═══
create table if not exists public.payment_settings (key text primary key, value text);
alter table public.payment_settings enable row level security;
drop policy if exists "ps_admin" on public.payment_settings;
create policy "ps_admin" on public.payment_settings for all using (public.is_admin()) with check (public.is_admin());

-- Un client ne reçoit l'IBAN que s'il vient de passer une commande « virement » (référence valide, moins de 48 h, en attente)
create or replace function public.get_bank_info(p_ref text)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.commandes where reference = p_ref and method = 'virement'
                 and status = 'en_attente' and created_at > now() - interval '48 hours') then
    return null;
  end if;
  return (select json_object_agg(key, value) from public.payment_settings where key in ('bank_holder','bank_name','bank_iban','bank_bic'));
end; $$;
revoke all on function public.get_bank_info(text) from public;
grant execute on function public.get_bank_info(text) to anon, authenticated;

-- ═══ 5. DOCUMENTS ÉMIS (reçus, factures, attestations) : numérotation automatique, admin uniquement ═══
create table if not exists public.doc_counters (key text primary key, n integer not null default 0);
alter table public.doc_counters enable row level security;
create table if not exists public.documents_emis (
  id          uuid default gen_random_uuid() primary key,
  numero      text not null unique,
  type        text not null check (type in ('recu','facture','attestation','atelier')),
  client_name text,
  amount      numeric,
  data        jsonb not null default '{}'::jsonb,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz default now()
);
alter table public.documents_emis enable row level security;
drop policy if exists "docs_emis_admin" on public.documents_emis;
create policy "docs_emis_admin" on public.documents_emis for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.next_doc_number(p_type text)
returns text language plpgsql security definer set search_path = public as $$
declare pre text; k text; v integer;
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  pre := case p_type when 'recu' then 'REC' when 'facture' then 'FAC' when 'attestation' then 'ATT' when 'atelier' then 'ATE' else null end;
  if pre is null then raise exception 'Type inconnu'; end if;
  k := pre || '-' || to_char(now(), 'YYYY');
  insert into public.doc_counters (key, n) values (k, 1)
  on conflict (key) do update set n = public.doc_counters.n + 1 returning n into v;
  return k || '-' || lpad(v::text, 4, '0');
end; $$;
revoke all on function public.next_doc_number(text) from public, anon;
grant execute on function public.next_doc_number(text) to authenticated;
