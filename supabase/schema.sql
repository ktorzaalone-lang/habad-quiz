-- =====================================================================
--  770 Habad Quiz — base de données Supabase
--  À coller en entier dans Supabase → SQL Editor → New query → Run.
--  Le script peut être relancé sans risque (il ne supprime aucune donnée).
-- =====================================================================

-- ---------- Profils des joueurs (un par compte Google / Apple) ----------
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  pseudo      text not null default 'Joueur',
  avatar_url  text,
  xp          integer not null default 0 check (xp >= 0),
  best_streak integer not null default 0 check (best_streak >= 0),
  days        jsonb   not null default '{"last":"","n":0}'::jsonb,   -- jours de suite
  progress    jsonb   not null default '{}'::jsonb,                  -- question -> [vues, justes, dernière juste]
  is_admin    boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint pseudo_length check (char_length(pseudo) between 1 and 24)
);

-- profil créé automatiquement à la première connexion, avec le prénom du compte Google / Apple
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, pseudo, avatar_url)
  values (
    new.id,
    left(coalesce(nullif(split_part(coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''), ' ', 1), ''), 'Joueur'), 24),
    new.raw_user_meta_data->>'avatar_url'
  )
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;
drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ---------- Est-ce que l'utilisateur connecté est admin ? ----------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;

-- ---------- Parties jouées ----------
create table if not exists public.games (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade default auth.uid(),
  mode       text not null,
  score      integer not null default 0 check (score between 0 and 5000),
  correct    integer not null default 0 check (correct >= 0),
  total      integer not null default 0 check (total between 0 and 100),
  created_at timestamptz not null default now()
);
create index if not exists games_user_idx on public.games (user_id, created_at desc);
create index if not exists games_date_idx on public.games (created_at desc);

-- ---------- Contenu du quiz (questions, fêtes, modes) modifié depuis l'espace admin ----------
create table if not exists public.content (
  key        text primary key check (key in ('questions','fetes','modes')),
  data       jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null default auth.uid()
);
drop trigger if exists content_touch on public.content;
create trigger content_touch before update on public.content
  for each row execute function public.touch_updated_at();

-- ---------- Statistiques par question (combien de fois vue / réussie) ----------
create table if not exists public.question_stats (
  qkey    text primary key,          -- texte de la question
  seen    integer not null default 0,
  correct integer not null default 0
);

-- =====================================================================
--  Sécurité (Row Level Security) : chacun ne touche qu'à ses données
-- =====================================================================
alter table public.profiles       enable row level security;
alter table public.games          enable row level security;
alter table public.content        enable row level security;
alter table public.question_stats enable row level security;

drop policy if exists "profil : lire le sien"      on public.profiles;
drop policy if exists "profil : modifier le sien"  on public.profiles;
drop policy if exists "profil : admin lit tout"    on public.profiles;
create policy "profil : lire le sien"     on public.profiles for select using (id = auth.uid());
create policy "profil : admin lit tout"   on public.profiles for select using (public.is_admin());
create policy "profil : modifier le sien" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid());
-- un joueur ne peut jamais se donner le rôle admin lui-même
revoke update on public.profiles from authenticated, anon;
grant  update (pseudo, avatar_url, xp, best_streak, days, progress) on public.profiles to authenticated;

drop policy if exists "parties : ajouter les siennes" on public.games;
drop policy if exists "parties : lire les siennes"    on public.games;
drop policy if exists "parties : admin lit tout"      on public.games;
create policy "parties : ajouter les siennes" on public.games for insert with check (user_id = auth.uid());
create policy "parties : lire les siennes"    on public.games for select using (user_id = auth.uid());
create policy "parties : admin lit tout"      on public.games for select using (public.is_admin());

drop policy if exists "contenu : lecture publique" on public.content;
drop policy if exists "contenu : admin écrit"      on public.content;
drop policy if exists "contenu : admin modifie"    on public.content;
create policy "contenu : lecture publique" on public.content for select using (true);
create policy "contenu : admin écrit"      on public.content for insert with check (public.is_admin());
create policy "contenu : admin modifie"    on public.content for update using (public.is_admin()) with check (public.is_admin());

drop policy if exists "stats : admin lit" on public.question_stats;
create policy "stats : admin lit" on public.question_stats for select using (public.is_admin());

-- =====================================================================
--  Fonctions appelées par l'application
-- =====================================================================

-- enregistre un lot de réponses : [{"q":"texte de la question","ok":true}, …]
create or replace function public.record_answers(items jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or jsonb_typeof(items) <> 'array' or jsonb_array_length(items) > 60 then return; end if;
  insert into public.question_stats as s (qkey, seen, correct)
  select left(it->>'q', 400), count(*), count(*) filter (where (it->>'ok')::boolean)
  from jsonb_array_elements(items) it
  where coalesce(it->>'q','') <> ''
  group by left(it->>'q', 400)
  on conflict (qkey) do update set seen = s.seen + excluded.seen, correct = s.correct + excluded.correct;
end $$;

-- classement public : seulement pseudo + points (jamais l'e-mail)
-- period = 'week' (points gagnés ces 7 derniers jours) ou 'all' (points totaux)
create or replace function public.get_leaderboard(period text default 'all', max_rows int default 50)
returns table (rank bigint, user_id uuid, pseudo text, avatar_url text, points bigint)
language sql stable security definer set search_path = public as $$
  with pts as (
    select p.id, p.pseudo, p.avatar_url,
           case when period = 'week'
                then coalesce((select sum(g.score) from public.games g where g.user_id = p.id and g.created_at > now() - interval '7 days'), 0)
                else p.xp end::bigint as points
    from public.profiles p
  )
  select row_number() over (order by points desc, pseudo), id, pseudo, avatar_url, points
  from pts where points > 0
  order by points desc, pseudo
  limit least(greatest(max_rows, 1), 100)
$$;

-- tableau de bord de l'admin
create or replace function public.admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'réservé aux admins'; end if;
  return jsonb_build_object(
    'joueurs',          (select count(*) from public.profiles),
    'nouveaux_7j',      (select count(*) from public.profiles where created_at > now() - interval '7 days'),
    'parties_total',    (select count(*) from public.games),
    'parties_24h',      (select count(*) from public.games where created_at > now() - interval '1 day'),
    'parties_7j',       (select count(*) from public.games where created_at > now() - interval '7 days'),
    'actifs_7j',        (select count(distinct user_id) from public.games where created_at > now() - interval '7 days'),
    'reponses_total',   (select coalesce(sum(seen),0) from public.question_stats),
    'modes', (select coalesce(jsonb_agg(m order by m.n desc), '[]'::jsonb) from
               (select mode, count(*) n from public.games where created_at > now() - interval '30 days' group by mode) m),
    'plus_ratees', (select coalesce(jsonb_agg(r), '[]'::jsonb) from
               (select qkey, seen, correct, round(100.0*correct/seen) as taux from public.question_stats
                where seen >= 5 order by correct::float/seen asc, seen desc limit 20) r)
  );
end $$;

grant execute on function public.record_answers(jsonb)       to authenticated;
grant execute on function public.get_leaderboard(text, int)  to anon, authenticated;
grant execute on function public.admin_stats()               to authenticated;
grant execute on function public.is_admin()                  to anon, authenticated;

-- =====================================================================
--  DERNIÈRE ÉTAPE (une seule fois) : après vous être connecté une fois
--  au quiz avec votre compte Google, devenez admin avec cette ligne
--  (remplacez l'adresse) :
--
--  update public.profiles set is_admin = true
--  where id = (select id from auth.users where email = 'votre.adresse@gmail.com');
-- =====================================================================
