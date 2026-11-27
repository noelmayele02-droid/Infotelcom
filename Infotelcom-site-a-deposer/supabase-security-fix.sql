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
