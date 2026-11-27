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
