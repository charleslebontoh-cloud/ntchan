-- N'TCHAN Gestion : base de données Supabase
-- À coller une seule fois dans Supabase > SQL Editor > New query, puis « Run ».

-- Une seule table : chaque ligne est un document (parfum, commande, facture, mouvement, réglages)
create table if not exists public.docs (
  coll text not null,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (coll, id)
);

-- Seuls les producteurs connectés (comptes créés dans Authentication) lisent et écrivent
alter table public.docs enable row level security;
drop policy if exists "equipe lit" on public.docs;
drop policy if exists "equipe ajoute" on public.docs;
drop policy if exists "equipe modifie" on public.docs;
drop policy if exists "equipe supprime" on public.docs;
create policy "equipe lit" on public.docs for select to authenticated using (true);
create policy "equipe ajoute" on public.docs for insert to authenticated with check (true);
create policy "equipe modifie" on public.docs for update to authenticated using (true) with check (true);
create policy "equipe supprime" on public.docs for delete to authenticated using (true);

-- Mise à jour partielle d'un document (sans écraser les autres champs)
create or replace function public.doc_patch(p_coll text, p_id text, p_patch jsonb)
returns void language sql security invoker as $$
  update public.docs set data = data || p_patch, updated_at = now() where coll = p_coll and id = p_id;
$$;
grant execute on function public.doc_patch(text, text, jsonb) to authenticated;

-- Droits sur la table pour les producteurs connectés (la RLS ci-dessus filtre toujours l'accès)
grant select, insert, update, delete on public.docs to authenticated;

-- Trois comptes maximum : les producteurs s'inscrivent eux-mêmes dans l'appli,
-- puis toute nouvelle inscription est refusée par la base.
drop trigger if exists limite_deux_comptes on auth.users;
drop function if exists public.limite_deux_comptes();
create or replace function public.limite_comptes()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(4242);
  if (select count(*) from auth.users) >= 3 then
    raise exception 'NTCHAN_COMPLET: trois comptes maximum';
  end if;
  return new;
end $$;
revoke execute on function public.limite_comptes() from public, anon, authenticated;
drop trigger if exists limite_comptes on auth.users;
create trigger limite_comptes before insert on auth.users
  for each row execute function public.limite_comptes();

-- Synchronisation en temps réel entre les téléphones
alter table public.docs replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;
