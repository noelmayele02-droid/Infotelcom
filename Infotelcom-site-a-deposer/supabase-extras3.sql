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
