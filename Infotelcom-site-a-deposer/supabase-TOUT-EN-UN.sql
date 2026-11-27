-- ════════════════════════════════════════════════════════════════════
-- INFOTELCOM — supabase-TOUT-EN-UN.sql
-- Les 8 scripts dans le bon ordre, en un seul fichier.
-- MODE D'EMPLOI : Supabase > SQL Editor > New query > coller TOUT ce fichier > Run.
-- Relançable sans risque (rien n'est supprimé, les données existantes sont conservées).
-- La dernière requête affiche un tableau de VÉRIFICATION : toutes les lignes doivent être « OK ».
-- ════════════════════════════════════════════════════════════════════

-- ████████████ supabase-setup ████████████
-- ═══════════════════════════════════════════════════════════════
-- INFOTELCOM — Supabase Database Setup COMPLET
-- Coller dans : Supabase > SQL Editor > New Query > Run
-- Project : ncssencaoacjbpakshrd
-- ═══════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════
-- 1. TABLE PROFILES (utilisateurs)
-- ═══════════════════════════════════════════
create table if not exists public.profiles (
  id              uuid references auth.users(id) on delete cascade primary key,
  first_name      text,
  last_name       text,
  full_name       text,
  email           text,
  phone           text,
  role            text default 'user' check (role in ('user','admin')),
  avatar_url      text,
  created_at      timestamptz default now(),
  updated_at      timestamptz default now()
);

-- ═══════════════════════════════════════════
-- 2. TABLE FORMATIONS
-- ═══════════════════════════════════════════
create table if not exists public.formations (
  id              uuid default gen_random_uuid() primary key,
  title           text not null,
  category        text,
  duration        text,
  price           numeric default 0,
  level           text,
  image_url       text,
  tags            text[],
  description     text,
  status          text default 'published' check (status in ('published','draft')),
  enrolled_count  integer default 0,
  created_at      timestamptz default now(),
  updated_at      timestamptz default now()
);

-- ═══════════════════════════════════════════
-- 3. TABLE MESSAGES (contact + messages dashboard)
-- ═══════════════════════════════════════════
create table if not exists public.messages (
  id              uuid default gen_random_uuid() primary key,
  user_id         uuid references public.profiles(id) on delete set null,
  from_name       text,
  from_email      text,
  phone           text,
  subject         text,
  message         text,
  status          text default 'new' check (status in ('new','read','replied')),
  reply_content   text,
  replied_at      timestamptz,
  created_at      timestamptz default now()
);

-- ═══════════════════════════════════════════
-- 4. TABLE INSCRIPTIONS
-- ═══════════════════════════════════════════
create table if not exists public.inscriptions (
  id              uuid default gen_random_uuid() primary key,
  user_id         uuid references public.profiles(id) on delete cascade,
  formation_id    uuid references public.formations(id) on delete set null,
  formation_title text,
  plan            text default 'Starter',
  status          text default 'pending' check (status in ('pending','active','completed','cancelled')),
  message         text,
  progress        integer default 0,
  created_at      timestamptz default now()
);

-- ═══════════════════════════════════════════
-- 5. TABLE CERTIFICATS ← NOUVEAU
-- ═══════════════════════════════════════════
create table if not exists public.certificats (
  id                  uuid default gen_random_uuid() primary key,
  numero_certificat   text unique not null,
  user_id             uuid references public.profiles(id) on delete set null,
  formation_id        uuid references public.formations(id) on delete set null,
  nom_titulaire       text not null,
  formation_titre     text not null,
  date_obtention      text not null,
  niveau_certification text default 'Certifié',
  created_at          timestamptz default now(),
  created_by          uuid references public.profiles(id) on delete set null
);

-- Fonction helper pour obtenir l'URL de vérification (au lieu d'une colonne générée)
create or replace function public.cert_verification_url(numero text)
returns text as $$
  select 'https://infotelcom-congo-brazza.netlify.app/?numero=' || numero || '#certification';
$$ language sql immutable;

-- Index rapide sur le numéro de certificat
create index if not exists idx_cert_numero on public.certificats(numero_certificat);
create index if not exists idx_cert_user on public.certificats(user_id);

-- ═══════════════════════════════════════════
-- 6. TABLE PAIEMENTS
-- ═══════════════════════════════════════════
create table if not exists public.paiements (
  id                  uuid default gen_random_uuid() primary key,
  inscription_id      uuid references public.inscriptions(id) on delete cascade,
  user_id             uuid references public.profiles(id) on delete set null,
  montant             numeric not null,
  methode_paiement    text default 'mobile_money' check (methode_paiement in ('mobile_money','virement','especes','carte')),
  statut_paiement     text default 'en_attente' check (statut_paiement in ('en_attente','confirme','refuse','rembourse')),
  reference           text,
  notes               text,
  created_at          timestamptz default now()
);

-- ═══════════════════════════════════════════
-- 7. TRIGGER AUTO-PROFIL à l'inscription
-- ═══════════════════════════════════════════
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, first_name, last_name, role, phone)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email,'@',1)),
    coalesce(new.raw_user_meta_data->>'first_name', ''),
    coalesce(new.raw_user_meta_data->>'last_name', ''),
    'user', -- le rôle n'est JAMAIS repris des métadonnées (sécurité)
    coalesce(new.raw_user_meta_data->>'phone', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- ═══════════════════════════════════════════
-- 8. TRIGGER auto-export certificats.json
--    (Vue Supabase pour générer le JSON)
-- ═══════════════════════════════════════════
-- (vue retirée : elle exposait la liste des titulaires de certificats ; la vérification passe par la page Vérifier)
drop view if exists public.certificats_json_export;

-- ═══════════════════════════════════════════
-- 9. RLS (Row Level Security)
-- ═══════════════════════════════════════════
alter table public.profiles       enable row level security;
alter table public.formations     enable row level security;
alter table public.messages       enable row level security;
alter table public.inscriptions   enable row level security;
alter table public.certificats    enable row level security;
alter table public.paiements      enable row level security;

-- Helper sécurisé (évite la récursion des policies sur profiles)
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

-- PROFILES
drop policy if exists "profiles_select" on public.profiles;
drop policy if exists "profiles_update" on public.profiles;
-- ⚠️ Après ce fichier, exécuter supabase-security-fix.sql (protection du rôle, invitations admin)
create policy "profiles_select" on public.profiles for select using (auth.uid() = id or public.is_admin());
create policy "profiles_update" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);

-- FORMATIONS : lecture publique, écriture admins
drop policy if exists "formations_select" on public.formations;
drop policy if exists "formations_admin" on public.formations;
create policy "formations_select" on public.formations for select using (true);
create policy "formations_admin" on public.formations for all
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- MESSAGES
drop policy if exists "messages_select" on public.messages;
drop policy if exists "messages_insert" on public.messages;
drop policy if exists "messages_update" on public.messages;
drop policy if exists "messages_delete" on public.messages;
create policy "messages_select" on public.messages for select
  using (auth.uid() = user_id or exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "messages_insert" on public.messages for insert
  with check (true);
create policy "messages_update" on public.messages for update
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "messages_delete" on public.messages for delete
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- INSCRIPTIONS
drop policy if exists "inscriptions_select" on public.inscriptions;
drop policy if exists "inscriptions_insert" on public.inscriptions;
drop policy if exists "inscriptions_update" on public.inscriptions;
create policy "inscriptions_select" on public.inscriptions for select
  using (auth.uid() = user_id or exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "inscriptions_insert" on public.inscriptions for insert
  with check (auth.uid() = user_id);
create policy "inscriptions_update" on public.inscriptions for update
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- CERTIFICATS : lecture publique (pour vérification), écriture admins seulement
drop policy if exists "certificats_select" on public.certificats;
drop policy if exists "certificats_admin" on public.certificats;
create policy "certificats_select" on public.certificats for select using (true);
create policy "certificats_admin" on public.certificats for all
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- PAIEMENTS : user voit les siens, admin voit tout
drop policy if exists "paiements_select" on public.paiements;
drop policy if exists "paiements_admin" on public.paiements;
create policy "paiements_select" on public.paiements for select
  using (auth.uid() = user_id or exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "paiements_admin" on public.paiements for all
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- ═══════════════════════════════════════════
-- 10. REALTIME
-- ═══════════════════════════════════════════
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='messages') then
    alter publication supabase_realtime add table public.messages;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='inscriptions') then
    alter publication supabase_realtime add table public.inscriptions;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='profiles') then
    alter publication supabase_realtime add table public.profiles;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='certificats') then
    alter publication supabase_realtime add table public.certificats;
  end if;
end $$;

-- ═══════════════════════════════════════════
-- 11. DONNÉES DE TEST — FORMATIONS
-- ═══════════════════════════════════════════
insert into public.formations (title, category, duration, price, level, image_url, tags, description, status) values
('Développement Web Full Stack','Dev Logiciel','6 mois',150000,'Débutant → Avancé','https://images.unsplash.com/photo-1461749280684-dccba630e2f6?w=600&q=70','{"React","Node.js","MongoDB","Cloud"}','Maîtrisez le développement web moderne de A à Z.','published'),
('Cybersécurité & Hacking Éthique','Sécurité','4 mois',180000,'Intermédiaire → Avancé','https://images.unsplash.com/photo-1550751827-4bd374c3f58b?w=600&q=70','{"Pentest","Linux","SOC","Crypto"}','Devenez expert en sécurité informatique et hacking éthique.','published'),
('Data Science & Machine Learning','Data & IA','6 mois',190000,'Avancé','https://images.unsplash.com/photo-1555949963-ff9fe0c870eb?w=600&q=70','{"Python","ML","TensorFlow","Pandas"}','Maîtrisez la data science et l''intelligence artificielle.','published'),
('UX/UI Design Avancé','Stratégie','3 mois',100000,'Intermédiaire','https://images.unsplash.com/photo-1561070791-2526d30994b5?w=600&q=70','{"Figma","Design System","Prototypage"}','Créez des interfaces utilisateur modernes et efficaces.','published'),
('Administration Cloud & DevOps','Dev Logiciel','5 mois',160000,'Intermédiaire → Avancé','https://images.unsplash.com/photo-1451187580459-43490279c0fa?w=600&q=70','{"AWS","Docker","Kubernetes","CI/CD"}','Maîtrisez le cloud et l''automatisation DevOps.','published'),
('Marketing Numérique & SEO','Stratégie','5 mois',90000,'Débutant → Intermédiaire','https://images.unsplash.com/photo-1460925895917-afdab827c52f?w=600&q=70','{"SEO","Google Ads","Analytics"}','Devenez expert en marketing digital et référencement.','published')
on conflict do nothing;

-- ═══════════════════════════════════════════
-- 12. DONNÉES DE TEST — CERTIFICAT EXEMPLE
-- ═══════════════════════════════════════════
insert into public.certificats (numero_certificat, nom_titulaire, formation_titre, date_obtention, niveau_certification)
values ('ITC-2026-0001', 'Exemple Participant', 'Formation de démonstration', '01/01/2026', 'Certifié Pro')
on conflict (numero_certificat) do nothing;

-- ═══════════════════════════════════════════
-- 13. FONCTION : Exporter certificats.json depuis Supabase
--    Usage : select * from export_certificats_json();
-- ═══════════════════════════════════════════
create or replace function public.export_certificats_json()
returns json as $$
  select json_agg(
    json_build_object(
      'numero', numero_certificat,
      'nom', nom_titulaire,
      'formation', formation_titre,
      'date', date_obtention
    ) order by created_at desc
  )
  from public.certificats;
$$ language sql security definer;

-- ═══════════════════════════════════════════
-- DONE !
-- ═══════════════════════════════════════════
select 'Setup INFOTELCOM v3 terminé avec succès ! Tables: profiles, formations, messages, inscriptions, certificats, paiements' as status;

-- ████████████ supabase-security-fix.sql ████████████
-- ═══════════════════════════════════════════════════════════════
-- INFOTELCOM — CORRECTIF DE SÉCURITÉ (à exécuter UNE fois, dès maintenant)
-- Supabase > SQL Editor > New Query > Run. Peut être relancé sans risque.
--
-- Ferme 4 failles :
--  1. Le rôle « admin » n'est plus copié depuis les métadonnées d'inscription.
--  2. Un utilisateur ne peut plus modifier son propre rôle (trigger de protection).
--  3. Le code admin n'est plus écrit dans la page : il est vérifié côté serveur,
--     c'est un code d'invitation à usage unique, avec limite d'essais.
--  4. La liste de tous les profils (emails, téléphones) n'est plus publique.
-- ═══════════════════════════════════════════════════════════════

-- Helper : l'utilisateur connecté est-il admin ?
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

-- 1. Inscription : le rôle est TOUJOURS « user »
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, email, full_name, first_name, last_name, role, phone)
  values (
    new.id, new.email,
    coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email,'@',1)),
    coalesce(new.raw_user_meta_data->>'first_name', ''),
    coalesce(new.raw_user_meta_data->>'last_name', ''),
    'user',
    coalesce(new.raw_user_meta_data->>'phone', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

-- 2. Seul un admin (ou le SQL Editor / la clé service) peut changer un rôle
create or replace function public.protect_profile_role()
returns trigger language plpgsql
as $$
begin
  if new.role is distinct from old.role then
    if not (public.is_admin() or current_user in ('postgres','supabase_admin','service_role')) then
      raise exception 'Modification du rôle interdite';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists trg_protect_profile_role on public.profiles;
create trigger trg_protect_profile_role before update on public.profiles
  for each row execute procedure public.protect_profile_role();

-- 4. Profils : chacun voit le sien, les admins voient tout
drop policy if exists "profiles_select" on public.profiles;
drop policy if exists "profiles_update" on public.profiles;
create policy "profiles_select" on public.profiles for select using (auth.uid() = id or public.is_admin());
create policy "profiles_update" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);

-- 3. Invitations admin (code à usage unique, stocké sous forme chiffrée)
create table if not exists public.admin_invites (
  id          uuid default gen_random_uuid() primary key,
  code_hash   text not null unique,
  label       text,
  expires_at  timestamptz,
  used_by     uuid references auth.users(id) on delete set null,
  used_at     timestamptz,
  created_at  timestamptz default now()
);
create table if not exists public.admin_claim_attempts (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  created_at timestamptz default now()
);
alter table public.admin_invites        enable row level security;   -- aucune policy : inaccessible depuis le site
alter table public.admin_claim_attempts enable row level security;

create or replace function public.claim_admin(invite_code text)
returns boolean language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); h text; inv uuid; n int;
begin
  if uid is null then raise exception 'Connexion requise'; end if;
  select count(*) into n from public.admin_claim_attempts where user_id = uid and created_at > now() - interval '1 hour';
  if n >= 5 then raise exception 'Trop de tentatives, réessayez dans une heure'; end if;
  h := encode(sha256(convert_to(trim(coalesce(invite_code,'')), 'UTF8')), 'hex');
  select id into inv from public.admin_invites
   where code_hash = h and used_at is null and (expires_at is null or expires_at > now()) for update;
  if inv is null then
    insert into public.admin_claim_attempts(user_id) values (uid);
    return false;
  end if;
  update public.profiles set role = 'admin' where id = uid;
  if not found then return false; end if;
  update public.admin_invites set used_by = uid, used_at = now() where id = inv;
  return true;
end;
$$;
revoke all on function public.claim_admin(text) from public, anon;
grant execute on function public.claim_admin(text) to authenticated;

-- ═══ CRÉER TES CODES D'INVITATION (à faire toi-même, avec TON code) ═══
-- Remplace CHOISIS-UN-CODE-LONG par un code que toi seul connais, puis exécute :
--
--   insert into public.admin_invites (code_hash, label, expires_at)
--   values (encode(sha256(convert_to('CHOISIS-UN-CODE-LONG','UTF8')),'hex'), 'Nom de la personne', now() + interval '7 days');
--
-- Un code = une personne = un seul usage. Donne-le à la personne ; elle crée son compte sur
-- admin-login.html (onglet création) avec ce code.
--
-- Promouvoir directement un compte existant (sans code) :
--   update public.profiles set role = 'admin' where email = 'toi@exemple.com';

-- ═══ VÉRIFIER QUI EST ADMIN MAINTENANT ═══
-- L'ancienne version permettait à n'importe qui de se déclarer admin. Vérifie cette liste :
-- tout compte que tu ne reconnais pas doit être rétrogradé :
--   update public.profiles set role = 'user' where email = 'inconnu@exemple.com';
select id, email, full_name, created_at from public.profiles where role = 'admin' order by created_at;

-- ████████████ supabase-challenges.sql ████████████
-- ═══════════════════════════════════════════════════════════════
-- INFOTELCOM — Supabase : CHALLENGES + STATISTIQUES (à exécuter UNE fois)
-- Coller dans : Supabase > SQL Editor > New Query > Run
-- À exécuter APRÈS le fichier "supabase-setup" (il utilise la table profiles).
-- Peut être relancé sans risque (create ... if not exists / drop policy if exists).
-- ═══════════════════════════════════════════════════════════════

-- Petit helper : l'utilisateur connecté est-il admin ?
create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

-- ═══ 1. CHALLENGES (définis par les organisateurs) ═══
create table if not exists public.challenges (
  id            uuid default gen_random_uuid() primary key,
  type          text not null check (type in ('game','ctf','site')),
  title         text not null,
  description   text,
  rules         text,
  level         text,
  prize         text,
  starts_at     timestamptz not null,   -- début : ouverture des participations et des votes
  submit_until  timestamptz not null,   -- date limite d'envoi des projets
  vote_until    timestamptz not null,   -- fin des votes (le gagnant = plus de J'aime)
  status        text default 'draft' check (status in ('draft','published')),
  created_at    timestamptz default now(),
  check (submit_until >= starts_at and vote_until >= submit_until)
);

-- ═══ 2. PARTICIPATIONS (projets / jeux / sites envoyés) ═══
create table if not exists public.challenge_entries (
  id            uuid default gen_random_uuid() primary key,
  challenge_id  uuid not null references public.challenges(id) on delete cascade,
  user_id       uuid references public.profiles(id) on delete set null,
  author_name   text not null,
  team          text,
  title         text not null,
  description   text,
  view_url      text,    -- bouton « Voir »
  github_url    text,    -- bouton « GitHub »
  zip_url       text,    -- bouton « ZIP »
  status        text default 'pending' check (status in ('pending','approved','rejected')),
  created_at    timestamptz default now()
);
create index if not exists idx_entries_challenge on public.challenge_entries(challenge_id);

-- ═══ 3. VOTES « J'aime » : 1 vote par compte et par projet ═══
create table if not exists public.entry_votes (
  entry_id   uuid not null references public.challenge_entries(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz default now(),
  primary key (entry_id, user_id)
);

-- Compteurs publics (les votes individuels restent privés)
create or replace view public.entry_vote_counts as
  select entry_id, count(*)::int as votes from public.entry_votes group by entry_id;
grant select on public.entry_vote_counts to anon, authenticated;

-- ═══ 4. STATISTIQUES DE VISITES (sans cookie, sans IP) ═══
create table if not exists public.page_views (
  id          bigint generated always as identity primary key,
  path        text not null,
  ref         text,
  device      text,
  lang        text,
  created_at  timestamptz default now()
);
create index if not exists idx_pv_created on public.page_views(created_at);

-- ═══ 5. SÉCURITÉ (RLS) ═══
alter table public.challenges        enable row level security;
alter table public.challenge_entries enable row level security;
alter table public.entry_votes       enable row level security;
alter table public.page_views        enable row level security;

-- challenges : lecture publique des challenges publiés ; admin : tout
drop policy if exists "challenges_select" on public.challenges;
drop policy if exists "challenges_admin"  on public.challenges;
create policy "challenges_select" on public.challenges for select using (status = 'published' or public.is_admin());
create policy "challenges_admin"  on public.challenges for all using (public.is_admin()) with check (public.is_admin());

-- participations : on voit les projets approuvés (+ les siens) ; admin : tout
drop policy if exists "entries_select" on public.challenge_entries;
drop policy if exists "entries_insert" on public.challenge_entries;
drop policy if exists "entries_delete_own" on public.challenge_entries;
drop policy if exists "entries_admin"  on public.challenge_entries;
create policy "entries_select" on public.challenge_entries for select
  using (status = 'approved' or user_id = auth.uid() or public.is_admin());
-- envoi : connecté, en attente de validation, dans la période et sur un challenge publié
create policy "entries_insert" on public.challenge_entries for insert
  with check (
    auth.uid() = user_id and status = 'pending' and
    exists (select 1 from public.challenges c
            where c.id = challenge_id and c.status = 'published'
              and now() between c.starts_at and c.submit_until)
  );
create policy "entries_delete_own" on public.challenge_entries for delete
  using (user_id = auth.uid() and status = 'pending');
create policy "entries_admin" on public.challenge_entries for all
  using (public.is_admin()) with check (public.is_admin());

-- votes : connecté, projet approuvé, pendant la période de vote, pas son propre projet
drop policy if exists "votes_select_own" on public.entry_votes;
drop policy if exists "votes_insert"     on public.entry_votes;
drop policy if exists "votes_delete_own" on public.entry_votes;
create policy "votes_select_own" on public.entry_votes for select using (user_id = auth.uid() or public.is_admin());
create policy "votes_insert" on public.entry_votes for insert
  with check (
    auth.uid() = user_id and
    exists (select 1 from public.challenge_entries e
            join public.challenges c on c.id = e.challenge_id
            where e.id = entry_id and e.status = 'approved' and c.status = 'published'
              and now() between c.starts_at and c.vote_until
              and e.user_id is distinct from auth.uid())
  );
create policy "votes_delete_own" on public.entry_votes for delete
  using (
    user_id = auth.uid() and
    exists (select 1 from public.challenge_entries e
            join public.challenges c on c.id = e.challenge_id
            where e.id = entry_id and now() between c.starts_at and c.vote_until)
  );

-- statistiques : tout le monde peut ajouter une visite, seuls les admins les lisent
drop policy if exists "pv_insert" on public.page_views;
drop policy if exists "pv_select" on public.page_views;
create policy "pv_insert" on public.page_views for insert with check (char_length(path) <= 200);
create policy "pv_select" on public.page_views for select using (public.is_admin());

select 'Setup CHALLENGES + STATS terminé : challenges, challenge_entries, entry_votes, page_views' as status;

-- ████████████ supabase-payments.sql ████████████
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

-- ████████████ supabase-admin-space.sql ████████████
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

-- ████████████ supabase-extras.sql ████████████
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

-- ████████████ supabase-extras2.sql ████████████
-- ════════════════════════════════════════════════════════════════════
-- INFOTELCOM — EXTRAS 2 : rôle modérateur, équipe, partenaires, réalisations,
-- certificats étendus (envoi, badge), double authentification (2FA) admin.
-- À exécuter UNE fois, APRÈS supabase-extras.sql. Relançable sans risque.
-- ════════════════════════════════════════════════════════════════════

-- ═══ 1. RÔLES : user / moderator / admin ═══
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('user','moderator','admin'));

-- is_admin() : administrateur ; si un 2FA est activé sur son compte, la session doit être validée par code (aal2)
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

-- is_staff() : administrateur OU modérateur (même règle 2FA) — le modérateur ne gère que le blog et les avis
create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('admin','moderator'))
     and ( coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
           or not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified') );
$$;

drop policy if exists "posts_admin" on public.posts;
create policy "posts_admin" on public.posts for all using (public.is_staff()) with check (public.is_staff());
drop policy if exists "posts_public" on public.posts;
create policy "posts_public" on public.posts for select using (status = 'publie' or public.is_staff());
drop policy if exists "t_admin" on public.testimonials;
create policy "t_admin" on public.testimonials for all using (public.is_staff()) with check (public.is_staff());
drop policy if exists "t_public" on public.testimonials;
create policy "t_public" on public.testimonials for select using (status = 'publie' or public.is_staff());

-- Un administrateur peut lire tous les profils et changer un rôle (le trigger protect_profile_role reste actif)
drop policy if exists "profiles_admin_all" on public.profiles;
create policy "profiles_admin_all" on public.profiles for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 2. ÉQUIPE (affichée sur equipe.html, gérée dans l'admin) ═══
create table if not exists public.team_members (
  id         uuid default gen_random_uuid() primary key,
  full_name  text not null,
  job        text,
  role_label text,                -- Fondateur, Responsable de pôle…
  bio        text,
  photo_url  text,
  sort       int not null default 100,
  published  boolean not null default true,
  created_at timestamptz default now()
);
alter table public.team_members enable row level security;
drop policy if exists "team_public" on public.team_members;
drop policy if exists "team_admin"  on public.team_members;
create policy "team_public" on public.team_members for select using (published or public.is_admin());
create policy "team_admin"  on public.team_members for all using (public.is_admin()) with check (public.is_admin());


-- Équipe initiale (uniquement si la table est vide)
insert into public.team_members (full_name, job, role_label, photo_url, sort)
select * from (values
  ('Christ MAWANA','Administrateur réseau et support technique','Fondateur','assets/team/p_christ.png',1),
  ('Juvel Merveil NGALIKO','Développeur et analyste bases de données','Fondateur','assets/team/p_juvel.png',2),
  ('Albert Isaac MAYELE','Expert cybersécurité','Fondateur','assets/team/p_albert.png',3),
  ('Alpha Divine KIHOUASSAMO','Transformation digitale et design','Fondatrice','assets/team/p_alpha.png',4),
  ('Shalom EL-NATHAN','Coordination et supervision de l''ensemble des activités','Coordination','assets/team/p_shalom.png',5),
  ('Alfred MPIO','Expert comptable et community manager','Responsable de pôle',null,6),
  ('Marlène','Communication, relations partenariales et entreprises','Responsable de pôle','assets/team/p_marlene.png',7)
) as v(full_name, job, role_label, photo_url, sort)
where not exists (select 1 from public.team_members);

-- ═══ 3. PARTENAIRES (suivi + affichage du nombre sur le site) ═══
create table if not exists public.partners (
  id         uuid default gen_random_uuid() primary key,
  name       text not null,
  status     text not null default 'actif' check (status in ('actif','en_cours','termine')),
  kind       text,
  contact    text,
  email      text,
  phone      text,
  website    text,
  logo_url   text,
  since      date,
  agreement_until date,
  notes      text,
  public     boolean not null default true,    -- visible dans les chiffres du site
  created_at timestamptz default now()
);
alter table public.partners enable row level security;
drop policy if exists "partners_public" on public.partners;
drop policy if exists "partners_admin"  on public.partners;
-- le public ne voit que nom, statut et site des partenaires actifs marqués publics (pas les contacts : vue dédiée)
create policy "partners_admin" on public.partners for all using (public.is_admin()) with check (public.is_admin());

create or replace view public.partners_public as
  select id, name, status, website, logo_url from public.partners where public and status in ('actif','en_cours');
grant select on public.partners_public to anon, authenticated;

insert into public.partners (name, status, kind) values
  ('OAG','actif','Partenaire du réseau'),
  ('Leadership Agile','actif','Ateliers (Congo, RDC, Cameroun)'),
  ('FADJA','actif','Ateliers (Congo, RDC, Cameroun)'),
  ('KWISMO','en_cours','Protocole d''accord en cours de finalisation')
on conflict do nothing;

-- ═══ 4. RÉALISATIONS (page « Nos références », gérées dans l'admin) ═══
create table if not exists public.realisations (
  id          uuid default gen_random_uuid() primary key,
  title       text not null,
  category    text not null default 'Web',
  description text,
  url         text,
  repo        text,
  img         text,
  tags        text,                 -- séparés par des virgules
  star        boolean not null default false,
  sort        int not null default 100,
  published   boolean not null default true,
  created_at  timestamptz default now()
);
alter table public.realisations enable row level security;
drop policy if exists "real_public" on public.realisations;
drop policy if exists "real_admin"  on public.realisations;
create policy "real_public" on public.realisations for select using (published or public.is_admin());
create policy "real_admin"  on public.realisations for all using (public.is_admin()) with check (public.is_admin());


-- Références initiales (uniquement si la table est vide)
insert into public.realisations (title, category, description, url, repo, tags, star, sort)
select * from (values
  ('Teka Tech Congo','Web','Infrastructure numérique : web, mobile, réseaux, cloud et support IT.','https://tekatech-congo.netlify.app','https://github.com/INFOTELCOM/Teka-Tech-Congo','HTML,Cloud',true,10),
  ('Teka Tech Congo (mobile)','Mobile','Version mobile de la plateforme Teka Tech Congo.',null,'https://github.com/INFOTELCOM/Tekatech-congo-mobile','Dart,Flutter',false,20),
  ('Faxtrix','Outils & SaaS','Gestion d''activités d''entreprise : CRM, tickets et interventions terrain.','https://infotelcom.github.io/FAXTRIX-GitHub-Android','https://github.com/INFOTELCOM/faxtrix-android','CRM,Tickets',true,30),
  ('Faxtrix (Android)','Mobile','Application Android de Faxtrix pour le suivi terrain.',null,'https://github.com/INFOTELCOM/FAXTRIX-GitHub-Android','JavaScript,Android',false,40),
  ('Sentinel','Cybersécurité','Sécurité défensive : collecter, analyser, détecter, répondre, apprendre.',null,null,'SOC,Détection',true,50),
  ('Congo Sec Vision Enterprise','Cybersécurité','Projet de sécurité numérique pour entreprises congolaises.',null,'https://github.com/INFOTELCOM/Congo-Sec-Vision-Enterprise','Python,Sécurité',false,60),
  ('Aegis Noctis','Cybersécurité','Projet de sécurité développé par INFOTELCOM.',null,'https://github.com/INFOTELCOM/aegis-noctis','HTML,Sécurité',false,70),
  ('FHR-AI','IA & Data','IA de classification du rythme cardiaque fœtal.',null,null,'IA,Santé',true,80),
  ('CHRONOS LAB','IA & Data','Projet de laboratoire développé en Python.',null,'https://github.com/INFOTELCOM/CHRONOS-LAB','Python',false,90),
  ('Anomis','IA & Data','Projet INFOTELCOM en cours de développement.',null,'https://github.com/INFOTELCOM/anomis',null,false,100),
  ('LiveSave Congo','Web','Solution numérique conçue par INFOTELCOM.','https://life-save-congo.netlify.app','https://github.com/INFOTELCOM/lifesave','JavaScript',true,110),
  ('FADJA','Web','Plateforme web réalisée avec notre partenaire FADJA.',null,'https://github.com/INFOTELCOM/FADJA-OFFICIEL','HTML,Partenaire',false,120),
  ('FADJA (Android)','Mobile','Application Android réalisée pour FADJA.',null,'https://github.com/INFOTELCOM/FADJA-App-Android','Android,Partenaire',false,130),
  ('INFOTELCOM Connect','Web','Plateforme de mise en relation et de services INFOTELCOM.',null,'https://github.com/INFOTELCOM/INFOTELCOM-Connect','JavaScript',false,140),
  ('Site INFOTELCOM','Web','Le site officiel de l''entreprise que vous visitez.','https://infotelcom-congo-brazza.netlify.app','https://github.com/INFOTELCOM/INFOTELCOM','HTML,Supabase',false,150),
  ('Certificats INFOTELCOM','Web','Génération et vérification de certificats de formation.',null,'https://github.com/INFOTELCOM/certificat-infotelcom','HTML,QR code',false,160),
  ('UMLForge Next','Outils & SaaS','Outil de modélisation UML.',null,'https://github.com/INFOTELCOM/UMLForge-Next-Reference','UML',false,170),
  ('Ba Ndinga Ya Congo','Outils & SaaS','Projet SaaS congolais en préparation.',null,'https://github.com/INFOTELCOM/Ba-Ndinga-Ya-Congo-devient-un-projet-SaaS','SaaS',false,180)
) as v(title, category, description, url, repo, tags, star, sort)
where not exists (select 1 from public.realisations);

-- ═══ 5. CERTIFICATS : envoi, badge, PDF ═══
alter table public.certificats add column if not exists recipient_email text;
alter table public.certificats add column if not exists delivered_at timestamptz;
alter table public.certificats add column if not exists badge_style text default 'bleu';

-- Rattache automatiquement un certificat au compte portant l'e-mail du destinataire
create or replace function public.certificats_link_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if new.user_id is null and new.recipient_email is not null then
    select id into new.user_id from public.profiles where lower(email) = lower(new.recipient_email) limit 1;
  end if;
  return new;
end; $$;
drop trigger if exists trg_cert_link on public.certificats;
create trigger trg_cert_link before insert or update on public.certificats
  for each row execute procedure public.certificats_link_user();

-- Le journal couvre aussi les nouvelles tables
do $$
declare t text;
begin
  foreach t in array array['team_members','partners','realisations','profiles']
  loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists trg_audit on public.%I', t);
      execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute procedure public.log_admin_action()', t);
    end if;
  end loop;
end $$;

-- Nombre de partenaires actifs, lisible par tous (pour la page d'accueil)
create or replace function public.public_partner_count()
returns int language sql stable security definer set search_path = public
as $$ select count(*)::int from public.partners where public and status = 'actif'; $$;
grant execute on function public.public_partner_count() to anon, authenticated;

select 'Setup EXTRAS 2 terminé : rôles, équipe, partenaires, réalisations, certificats, 2FA' as status;

-- ████████████ supabase-extras3.sql ████████████
-- ════════════════════════════════════════════════════════════════════
-- INFOTELCOM — EXTRAS 3 : devis suivis, newsletter, offres d'emploi & candidatures,
-- FAQ modifiable, programmes de formation, parrainage, statistiques, « à faire aujourd'hui ».
-- À exécuter UNE fois, APRÈS supabase-extras2.sql. Relançable sans risque.
-- ════════════════════════════════════════════════════════════════════

-- ═══ 1. DEVIS SUIVIS (privé : administrateurs uniquement) ═══
create table if not exists public.quotes (
  id          uuid default gen_random_uuid() primary key,
  client_name text not null,
  email       text,
  phone       text,
  subject     text,
  amount      numeric,
  currency    text not null default 'XAF',
  status      text not null default 'nouveau' check (status in ('nouveau','envoye','accepte','refuse')),
  sent_at     date,
  follow_up   date,
  prospect_id uuid references public.prospects(id) on delete set null,
  notes       text,
  created_at  timestamptz default now(),
  updated_at  timestamptz default now()
);
alter table public.quotes enable row level security;
drop policy if exists "quotes_admin" on public.quotes;
create policy "quotes_admin" on public.quotes for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 2. NEWSLETTER (inscription publique par fonction : la liste n'est jamais lisible par le public) ═══
create table if not exists public.newsletter_subscribers (
  id         uuid default gen_random_uuid() primary key,
  email      text not null,
  name       text,
  source     text default 'site',
  active     boolean not null default true,
  created_at timestamptz default now()
);
create unique index if not exists newsletter_email_uq on public.newsletter_subscribers (lower(email));
alter table public.newsletter_subscribers enable row level security;
drop policy if exists "news_admin" on public.newsletter_subscribers;
create policy "news_admin" on public.newsletter_subscribers for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.newsletter_subscribe(p_email text, p_name text default null, p_source text default 'site')
returns boolean language plpgsql security definer set search_path = public
as $$
declare e text := lower(trim(coalesce(p_email,'')));
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(e) > 160 then return false; end if;
  insert into public.newsletter_subscribers (email, name, source)
  values (e, left(nullif(trim(coalesce(p_name,'')),''), 120), left(coalesce(p_source,'site'), 40))
  on conflict (lower(email)) do update set active = true;
  return true;
end; $$;
grant execute on function public.newsletter_subscribe(text, text, text) to anon, authenticated;

-- ═══ 3. OFFRES D'EMPLOI & CANDIDATURES ═══
create table if not exists public.jobs (
  id           uuid default gen_random_uuid() primary key,
  title        text not null,
  kind         text not null default 'Stage',          -- Stage, CDI, CDD, Freelance, Bénévolat…
  location     text default 'À distance / Brazzaville',
  description  text,
  requirements text,
  deadline     date,
  status       text not null default 'ouverte' check (status in ('ouverte','fermee')),
  created_at   timestamptz default now()
);
alter table public.jobs enable row level security;
drop policy if exists "jobs_public" on public.jobs;
drop policy if exists "jobs_admin"  on public.jobs;
create policy "jobs_public" on public.jobs for select using (status = 'ouverte' or public.is_admin());
create policy "jobs_admin"  on public.jobs for all using (public.is_admin()) with check (public.is_admin());

create table if not exists public.job_applications (
  id         uuid default gen_random_uuid() primary key,
  job_id     uuid references public.jobs(id) on delete set null,
  job_title  text,
  name       text not null,
  email      text not null,
  phone      text,
  link       text,                 -- lien vers CV / portfolio / LinkedIn
  message    text,
  status     text not null default 'nouveau' check (status in ('nouveau','etudie','entretien','retenu','refuse')),
  notes      text,
  created_at timestamptz default now()
);
alter table public.job_applications enable row level security;
drop policy if exists "apps_admin" on public.job_applications;
create policy "apps_admin" on public.job_applications for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.apply_job(p_job uuid, p_name text, p_email text, p_phone text, p_link text, p_message text)
returns boolean language plpgsql security definer set search_path = public
as $$
declare t text;
begin
  if char_length(trim(coalesce(p_name,''))) < 2 or lower(trim(coalesce(p_email,''))) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return false; end if;
  if p_job is not null then
    select title into t from public.jobs where id = p_job and status = 'ouverte';
    if not found then return false; end if;
  end if;
  insert into public.job_applications (job_id, job_title, name, email, phone, link, message)
  values (p_job, t, left(trim(p_name),120), left(lower(trim(p_email)),160), left(p_phone,40),
          case when p_link ~* '^https?://' then left(p_link,300) else null end, left(p_message,4000));
  return true;
end; $$;
grant execute on function public.apply_job(uuid, text, text, text, text, text) to anon, authenticated;

-- ═══ 4. FAQ MODIFIABLE ═══
create table if not exists public.faq_items (
  id        uuid default gen_random_uuid() primary key,
  question  text not null,
  answer    text not null,
  sort      int not null default 100,
  published boolean not null default true,
  created_at timestamptz default now()
);
alter table public.faq_items enable row level security;
drop policy if exists "faq_public" on public.faq_items;
drop policy if exists "faq_admin"  on public.faq_items;
create policy "faq_public" on public.faq_items for select using (published or public.is_admin());
create policy "faq_admin"  on public.faq_items for all using (public.is_admin()) with check (public.is_admin());

-- ═══ 5. PROGRAMMES DÉTAILLÉS DES FORMATIONS ═══
alter table public.formations add column if not exists syllabus      text;   -- un module par ligne
alter table public.formations add column if not exists prerequisites text;
alter table public.formations add column if not exists next_session  date;
alter table public.formations add column if not exists schedule      text;   -- ex. « Samedi 9h–12h, en ligne »

-- ═══ 6. PARRAINAGE (un code par apprenant, géré avec les codes promo) ═══
alter table public.promo_codes add column if not exists owner_id uuid references public.profiles(id) on delete set null;

create or replace function public.my_referral_code()
returns jsonb language plpgsql security definer set search_path = public
as $$
declare c text; r public.promo_codes%rowtype;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false); end if;
  select * into r from public.promo_codes where owner_id = auth.uid() limit 1;
  if not found then
    loop
      c := 'PARRAIN-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 5));
      exit when not exists (select 1 from public.promo_codes where code = c);
    end loop;
    insert into public.promo_codes (code, percent, owner_id, note) values (c, 5, auth.uid(), 'Parrainage')
    returning * into r;
  end if;
  return jsonb_build_object('ok', true, 'code', r.code, 'uses', r.uses, 'percent', r.percent, 'active', r.active);
end; $$;
grant execute on function public.my_referral_code() to authenticated;

-- ═══ 7. STATISTIQUES DÉTAILLÉES (administrateurs) ═══
create or replace function public.admin_stats(p_days int default 30)
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare d timestamptz := now() - make_interval(days => greatest(1, least(p_days, 365)));
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  return jsonb_build_object(
    'total',   (select count(*) from public.page_views where created_at >= d),
    'pages',   coalesce((select jsonb_agg(x) from (select path, count(*) n from public.page_views where created_at >= d group by path order by n desc limit 12) x), '[]'::jsonb),
    'refs',    coalesce((select jsonb_agg(x) from (select coalesce(nullif(ref,''),'Direct') ref, count(*) n from public.page_views where created_at >= d group by 1 order by n desc limit 10) x), '[]'::jsonb),
    'devices', coalesce((select jsonb_agg(x) from (select coalesce(nullif(device,''),'inconnu') device, count(*) n from public.page_views where created_at >= d group by 1 order by n desc) x), '[]'::jsonb),
    'langs',   coalesce((select jsonb_agg(x) from (select coalesce(nullif(lang,''),'fr') lang, count(*) n from public.page_views where created_at >= d group by 1 order by n desc) x), '[]'::jsonb),
    'days',    coalesce((select jsonb_agg(x) from (select created_at::date as day, count(*) n from public.page_views where created_at >= d group by 1 order by 1) x), '[]'::jsonb)
  );
end; $$;
grant execute on function public.admin_stats(int) to authenticated;

-- ═══ 7b. DEMANDES D'ACCÈS ADMIN (un responsable crée son compte, demande l'accès, la direction confirme) ═══
create table if not exists public.access_requests (
  id             uuid default gen_random_uuid() primary key,
  user_id        uuid not null unique references public.profiles(id) on delete cascade,
  email          text,
  full_name      text,
  requested_role text not null default 'admin' check (requested_role in ('admin','moderator')),
  message        text,
  status         text not null default 'en_attente' check (status in ('en_attente','approuvee','refusee')),
  decided_by     uuid references public.profiles(id) on delete set null,
  decided_at     timestamptz,
  created_at     timestamptz default now()
);
alter table public.access_requests enable row level security;
drop policy if exists "access_admin" on public.access_requests;
drop policy if exists "access_own"   on public.access_requests;
create policy "access_admin" on public.access_requests for all using (public.is_admin()) with check (public.is_admin());
create policy "access_own"   on public.access_requests for select using (auth.uid() = user_id);

-- Le compte connecté demande l'accès (une seule demande en attente par compte)
create or replace function public.request_access(p_name text default null, p_message text default null)
returns jsonb language plpgsql security definer set search_path = public
as $$
declare me public.profiles%rowtype; r public.access_requests%rowtype;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'connexion requise'); end if;
  select * into me from public.profiles where id = auth.uid();
  if not found then return jsonb_build_object('ok', false, 'error', 'profil introuvable'); end if;
  if me.role in ('admin','moderator') then return jsonb_build_object('ok', true, 'status', 'approuvee', 'role', me.role); end if;
  insert into public.access_requests (user_id, email, full_name, message)
  values (auth.uid(), me.email, left(coalesce(nullif(trim(p_name),''), me.full_name, me.email), 120), left(p_message, 500))
  on conflict (user_id) do update set status = 'en_attente', message = coalesce(excluded.message, public.access_requests.message),
    full_name = excluded.full_name, created_at = now(), decided_at = null
    where public.access_requests.status <> 'en_attente'
  returning * into r;
  return jsonb_build_object('ok', true, 'status', coalesce(r.status, 'en_attente'), 'role', me.role);
end; $$;
grant execute on function public.request_access(text, text) to authenticated;

-- Le demandeur interroge l'état de sa demande (sert au rafraîchissement automatique de sa page)
create or replace function public.my_access_status()
returns jsonb language sql stable security definer set search_path = public
as $$
  select jsonb_build_object('role', coalesce((select role from public.profiles where id = auth.uid()), 'user'),
                            'status', (select status from public.access_requests where user_id = auth.uid()));
$$;
grant execute on function public.my_access_status() to authenticated;

-- Un administrateur confirme (rôle admin ou moderator) ou refuse
create or replace function public.decide_access(p_id uuid, p_role text, p_approve boolean)
returns boolean language plpgsql security definer set search_path = public
as $$
declare r public.access_requests%rowtype;
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  select * into r from public.access_requests where id = p_id;
  if not found then return false; end if;
  if p_approve then
    if p_role not in ('admin','moderator') then raise exception 'Rôle invalide'; end if;
    update public.profiles set role = p_role where id = r.user_id;
    update public.access_requests set status = 'approuvee', requested_role = p_role, decided_by = auth.uid(), decided_at = now() where id = p_id;
  else
    update public.access_requests set status = 'refusee', decided_by = auth.uid(), decided_at = now() where id = p_id;
  end if;
  return true;
end; $$;
grant execute on function public.decide_access(uuid, text, boolean) to authenticated;

-- ═══ 8. « À FAIRE AUJOURD'HUI » (administrateurs) ═══
create or replace function public.admin_todo()
returns jsonb language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  return jsonb_build_object(
    'quotes',   coalesce((select jsonb_agg(x) from (select id, client_name, subject, amount, follow_up from public.quotes
                  where status in ('nouveau','envoye') and follow_up is not null and follow_up <= current_date order by follow_up limit 30) x), '[]'::jsonb),
    'ateliers', coalesce((select jsonb_agg(x) from (select id, title, starts_at from public.ateliers
                  where starts_at >= date_trunc('day', now()) and starts_at < date_trunc('day', now()) + interval '2 days' order by starts_at limit 20) x), '[]'::jsonb),
    'payments', coalesce((select jsonb_agg(x) from (select id, item_title, amount, currency, created_at from public.commandes
                  where status = 'en_attente' and created_at < now() - interval '48 hours' order by created_at limit 30) x), '[]'::jsonb),
    'prospects',coalesce((select jsonb_agg(x) from (select id, org_name, next_step, next_date from public.prospects
                  where stage not in ('signe','perdu') and next_date is not null and next_date <= current_date order by next_date limit 30) x), '[]'::jsonb),
    'access',   coalesce((select jsonb_agg(x) from (select id, email, full_name, requested_role, message, created_at from public.access_requests where status = 'en_attente' order by created_at limit 30) x), '[]'::jsonb),
    'apps',     (select count(*) from public.job_applications where status = 'nouveau'),
    'news',     (select count(*) from public.newsletter_subscribers where created_at > now() - interval '7 days')
  );
end; $$;
grant execute on function public.admin_todo() to authenticated;

grant select on public.jobs, public.faq_items to anon, authenticated;

-- ═══ 9. DONNÉES INITIALES : FAQ (uniquement si vide) ═══
insert into public.faq_items (question, answer, sort)
select * from (values
  ('Quel est le délai moyen pour développer une application web ?','Pour un MVP simple : 4 à 8 semaines. Pour une application complète avec CMS, authentification et tableau de bord : 3 à 5 mois. Nous vous fournissons un planning détaillé dès la phase de découverte, avec des livrables intermédiaires toutes les 2 semaines.',10),
  ('Proposez-vous un suivi après la livraison du projet ?','Oui, absolument. Tous nos projets incluent une période de garantie de 3 mois après la mise en production. Au-delà, nous proposons des contrats de maintenance mensuelle ou trimestrielle selon vos besoins. Notre équipe reste disponible 24/7 pour les clients entreprise.',20),
  ('Vos formations sont-elles accessibles depuis n''importe où au Congo ?','Nos formations sont disponibles 100% en ligne, accessibles depuis n''importe quelle ville du Congo et d''Afrique. Des modalités à distance sont proposées selon les parcours. Les vidéos sont téléchargeables pour une utilisation hors-connexion.',30),
  ('Comment fonctionne le système de certification INFOTELCOM ?','À la fin de chaque cursus, vous passez une évaluation finale (QCM + projet pratique). En cas de succès, vous recevez un certificat numérique avec QR code vérifiable, signé par notre équipe pédagogique. Ce certificat est hébergé sur nos serveurs et peut être partagé sur LinkedIn en un clic.',40),
  ('Peut-on payer en FCFA et en plusieurs fois ?','Oui ! Nous acceptons les paiements en FCFA via Mobile Money (MTN, Airtel), virement bancaire et cash pour les formations. Le paiement en 3 fois sans frais est disponible pour les cursus Pro. Pour les projets IT, un acompte de 30% est requis au démarrage, le solde à la livraison.',50),
  ('Avez-vous des références dans le secteur public congolais ?','Oui, nous avons accompagné plusieurs institutions et PME à Brazzaville. Par respect de la confidentialité, nous partageons nos références sur demande directe. N''hésitez pas à nous contacter pour obtenir des témoignages et études de cas adaptés à votre secteur.',60),
  ('Comment devenir partenaire d''INFOTELCOM ?','Écrivez-nous via le formulaire de contact ou à contact.infotelcom@gmail.com en présentant votre structure et vos idées de collaboration. Nous reviendrons vers vous pour échanger autour d''une ambition commune, comme nous le faisons déjà avec OAG, Leadership Agile et FADJA.',70),
  ('Dans quels pays travaillez-vous ?','Nous accompagnons les organisations et les talents en France, au Congo et à distance. Notre réseau de partenaires s''étend aujourd''hui au Congo (Brazzaville), à la République Démocratique du Congo et au Cameroun (Douala).',80)
) as v(question, answer, sort)
where not exists (select 1 from public.faq_items);

-- ═══ 10. JOURNAL D'AUDIT sur les nouvelles tables ═══
do $$
declare t text;
begin
  foreach t in array array['access_requests','quotes','jobs','job_applications','faq_items','newsletter_subscribers','promo_codes','formations']
  loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists trg_audit on public.%I', t);
      execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute procedure public.log_admin_action()', t);
    end if;
  end loop;
end $$;

-- ═══ 11. DURCISSEMENT (sécurité) ═══
-- a) Les anciennes politiques « administrateur » testaient seulement le rôle : elles passent maintenant par is_admin() (2FA respecté)
drop policy if exists "certificats_admin" on public.certificats;
create policy "certificats_admin" on public.certificats for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "formations_admin" on public.formations;
create policy "formations_admin" on public.formations for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "paiements_admin" on public.paiements;
create policy "paiements_admin" on public.paiements for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "paiements_select" on public.paiements;
create policy "paiements_select" on public.paiements for select using (auth.uid() = user_id or public.is_admin());
drop policy if exists "inscriptions_select" on public.inscriptions;
create policy "inscriptions_select" on public.inscriptions for select using (auth.uid() = user_id or public.is_admin());
drop policy if exists "inscriptions_update" on public.inscriptions;
create policy "inscriptions_update" on public.inscriptions for update using (public.is_admin());
drop policy if exists "messages_select" on public.messages;
create policy "messages_select" on public.messages for select using (auth.uid() = user_id or public.is_admin());
drop policy if exists "messages_update" on public.messages;
create policy "messages_update" on public.messages for update using (public.is_admin());
drop policy if exists "messages_delete" on public.messages;
create policy "messages_delete" on public.messages for delete using (public.is_admin());

-- b) Anti-spam : tailles limitées sur les envois publics
drop policy if exists "messages_insert" on public.messages;
create policy "messages_insert" on public.messages for insert with check (
  char_length(coalesce(message,'')) between 1 and 6000 and char_length(coalesce(subject,'')) <= 300
  and char_length(coalesce(from_name,'')) <= 150 and char_length(coalesce(from_email,'')) <= 200);
drop policy if exists "pv_insert" on public.page_views;
create policy "pv_insert" on public.page_views for insert with check (
  char_length(path) <= 200 and char_length(coalesce(ref,'')) <= 300 and char_length(coalesce(device,'')) <= 30 and char_length(coalesce(lang,'')) <= 10);

-- ═══ 12. PAYPAL comme moyen de paiement ═══
do $$
declare c text;
begin
  for c in select conname from pg_constraint where conrelid = 'public.commandes'::regclass and contype = 'c' and pg_get_constraintdef(oid) ilike '%mtn_momo%'
  loop execute format('alter table public.commandes drop constraint %I', c); end loop;
  alter table public.commandes add constraint commandes_method_check
    check (method in ('carte','paypal','mtn_momo','airtel_money','virement','whatsapp'));
end $$;

-- c) Vue d'export des certificats : jamais publique
drop view if exists public.certificats_json_export;

select 'Setup EXTRAS 3 terminé : devis, newsletter, emplois, FAQ, programmes, parrainage, statistiques' as status;

-- ════════════════════════════════════════════════════════════════════
-- COORDONNÉES BANCAIRES / RIB (OPTIONNEL — à remplir PAR VOUS, jamais dans le site)
-- Recommandé : les saisir dans Admin > Paiements. Sinon, décommentez et complétez ci-dessous.
-- Wero / virement : numéro +33 6 52 86 11 59 ; l'identifiant bancaire complet reste privé.
-- ════════════════════════════════════════════════════════════════════
-- insert into public.payment_settings (key, value) values
--   ('bank_holder','NOM DU TITULAIRE'),('bank_name','NOM DE LA BANQUE'),
--   ('bank_iban','VOTRE IBAN'),('bank_bic','VOTRE BIC')
-- on conflict (key) do update set value = excluded.value;

-- ════════════════════════════════════════════════════════════════════
-- VÉRIFICATION FINALE
-- ════════════════════════════════════════════════════════════════════
with need_tables(t) as (values ('profiles'),('formations'),('messages'),('page_views'),('commandes'),('catalogue'),('ateliers'),('atelier_inscriptions'),('certificats'),
  ('prospects'),('promo_codes'),('posts'),('testimonials'),('partner_requests'),('admin_audit'),('team_members'),('partners'),('realisations'),
  ('quotes'),('newsletter_subscribers'),('jobs'),('job_applications'),('faq_items'),('access_requests'),('payment_settings')),
need_fn(f) as (values ('is_admin'),('is_staff'),('check_promo'),('admin_dashboard'),('my_atelier_registrations'),('newsletter_subscribe'),('apply_job'),('my_referral_code'),('admin_stats'),('admin_todo'),('request_access'),('decide_access'),('my_access_status'),('public_partner_count'))
select 'Table ' || t as element,
       case when c.oid is null then 'MANQUANTE' when not c.relrowsecurity then 'RLS DÉSACTIVÉ' else 'OK' end as etat
from need_tables left join pg_class c on c.relname = t and c.relnamespace = 'public'::regnamespace
union all
select 'Fonction ' || f, case when exists (select 1 from pg_proc p where p.proname = f and p.pronamespace = 'public'::regnamespace) then 'OK' else 'MANQUANTE' end from need_fn
union all
select 'Données : FAQ', case when (select count(*) from public.faq_items) > 0 then 'OK' else 'VIDE' end
union all
select 'Données : équipe', case when (select count(*) from public.team_members) > 0 then 'OK' else 'VIDE' end
union all
select 'Coordonnées bancaires (Admin > Paiements)', case when exists (select 1 from public.payment_settings where key = 'bank_iban' and coalesce(value,'') <> '') then 'OK' else 'À SAISIR' end
order by 2 desc, 1;
