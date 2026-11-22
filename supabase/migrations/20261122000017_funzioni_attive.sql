-- =====================================================================
-- Funzioni attive (interruttori): l'app si introduce un pezzo alla volta.
-- Nulla viene cancellato: le funzioni spente restano nel codice e nel
-- database e si riaccendono dagli sviluppatori, senza aggiornare l'app:
--   update public.app_settings set features = features || '{"miei_turni": true}' where id = 1;
-- Decisione del 22/11/2026 (Fabio e Alessandro): per ora solo calendario e allenamenti.
--   miei_turni     «I miei turni», risposte «Ci sono / Non ci sono», sostituzioni
--   disponibilita  disponibilità mensili dello staff e promemoria
--   comunicazioni  bacheca
--   corsi          corsi (serate, ruolo «Corsi», orari nella stagione): per ora come se non esistessero
-- =====================================================================

create table if not exists public.app_settings (
  id int primary key default 1 check (id = 1),
  features jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
insert into public.app_settings(id, features)
values (1, '{"miei_turni": false, "disponibilita": false, "comunicazioni": false, "corsi": false}')
on conflict (id) do nothing;

alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;

-- Lettura per chi usa l'app (utenti attivi); nessuna scrittura dall'app
create or replace function public.app_features() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when private.is_active() then (select features from public.app_settings where id = 1) else '{}'::jsonb end
$$;
revoke all on function public.app_features() from public, anon;
grant execute on function public.app_features() to authenticated;

drop trigger if exists audit_app_settings on public.app_settings;
create trigger audit_app_settings after insert or update or delete on public.app_settings
  for each row execute function private.audit();
