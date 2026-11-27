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
