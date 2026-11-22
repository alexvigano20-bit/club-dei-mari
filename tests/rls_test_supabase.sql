
set timezone = 'Europe/Rome';
create schema test;
create table test.results(n serial, name text, ok boolean, detail text);
grant usage on schema test to authenticated, anon; grant all on all tables in schema test to authenticated, anon;
grant all on all sequences in schema test to authenticated, anon;
create function test.ok(c boolean, name text) returns void language plpgsql as $$
begin insert into test.results(name, ok) values (name, coalesce(c,false)); end $$;
create function test.fails(q text, name text) returns void language plpgsql as $$
begin
  begin execute q; insert into test.results(name, ok, detail) values (name, false, 'nessun errore');
  exception when others then insert into test.results(name, ok, detail) values (name, true, sqlerrm); end;
end $$;
create function test.rows(q text) returns int language plpgsql as $$
declare n int; begin execute 'select count(*) from (' || q || ') x' into n; return n; end $$;
grant execute on all functions in schema test to authenticated, anon;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','mario@test.invalid',now()),
 ('00000000-0000-0000-0000-00000000000f','fabio@test.invalid',now()),
 ('00000000-0000-0000-0000-0000000000a1','istruttore1@test.invalid',now()),
 ('00000000-0000-0000-0000-0000000000a2','istruttore2@test.invalid',now()),
 ('00000000-0000-0000-0000-0000000000a3','istruttore3@test.invalid',now());
insert into public.profiles(id, display_name, is_admin, can_manage_workouts) values ('00000000-0000-0000-0000-00000000000a','Mario',true,true);
insert into public.profile_private(id,email) values ('00000000-0000-0000-0000-00000000000a','mario@test.invalid',now());
update public.profiles set is_admin = false where id <> '00000000-0000-0000-0000-00000000000a';
select test.fails($$select private.bootstrap_admin('fabio@test.invalid','X')$$, 'bootstrap: secondo responsabile rifiutato');
set role anon;
select test.fails('select * from public.profiles', 'anon: niente accesso ai profili');
select test.fails('select * from public.activities', 'anon: niente accesso al calendario');
select test.fails($$select public.whoami()$$, 'anon: niente RPC');
select test.ok(public.ping(), 'anon: ping consentito (keep-alive)');
reset role;
set role authenticated; select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.ok((public.whoami()->>'is_admin')::boolean, 'Mario: whoami responsabile');
select public.admin_create_profile('00000000-0000-0000-0000-00000000000f','Fabio','fabio@test.invalid', true, false);
select public.admin_create_profile('00000000-0000-0000-0000-0000000000a1','Istruttore Uno','istruttore1@test.invalid');
select public.admin_create_profile('00000000-0000-0000-0000-0000000000a2','Istruttore Due','istruttore2@test.invalid');
select public.admin_create_profile('00000000-0000-0000-0000-0000000000a3','Istruttore Tre','istruttore3@test.invalid');
select test.ok(public.admin_create_series(current_date, current_date + 30, array[1,3,5], 'allenamento') between 12 and 14, 'Mario: serie lun/mer/ven creata');
select test.ok(public.admin_create_series(current_date, current_date + 30, array[1,3,5], 'allenamento') = 0, 'Serie: nessun doppione');
select public.admin_save_activity(null, current_date - 2, 'allenamento', 'Serata passata', null, null, null, false);
create temp table ids as select (select id from public.activities where date > current_date order by date limit 1) a1,
                               (select id from public.activities where date > current_date order by date offset 1 limit 1) a2,
                               (select id from public.activities where date = current_date - 2) p1;
grant select on ids to authenticated;
select public.admin_assign((select a1 from ids), '00000000-0000-0000-0000-0000000000a1');
select public.admin_assign((select a1 from ids), '00000000-0000-0000-0000-0000000000a1');
select public.admin_assign((select a1 from ids), '00000000-0000-0000-0000-0000000000a2');
select test.ok(test.rows('select 1 from public.assignments where removed_at is null') = 2, 'Assegnazione doppia non duplicata');
select test.fails($$select public.admin_set_active('00000000-0000-0000-0000-00000000000a', false)$$, 'Mario non può disattivare se stesso');
select test.fails($$select public.admin_set_permissions('00000000-0000-0000-0000-00000000000a', false, true, true)$$, 'Deve restare almeno un responsabile');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(test.rows('select 1 from public.activities') >= 12, 'Istruttore: vede il calendario staff');
select test.fails($$select public.admin_assign((select a2 from ids), '00000000-0000-0000-0000-0000000000a1')$$, 'Istruttore: NON può autoassegnarsi');
select test.fails($$insert into public.activities(date,kind) values (current_date+1,'corso')$$, 'Istruttore: NON crea attività');
select test.fails($$update public.profiles set is_admin = true where id = auth.uid()$$, 'Istruttore: NON si dà privilegi');
select test.fails($$update public.assignments set removed_at = now()$$, 'Istruttore: NON modifica assegnazioni');
select test.ok(test.rows('select 1 from public.profile_private') = 0, 'Istruttore: non vede le email dello staff');
select test.ok(test.rows('select 1 from public.audit_log') = 0, 'Istruttore: non vede il registro modifiche');
select test.fails($$select public.admin_export_all()$$, 'Istruttore: NON esporta i dati');
select public.respond_assignment((select id from public.assignments where profile_id = auth.uid() and removed_at is null), 'ci_sono');
select test.fails($$select public.respond_assignment((select id from public.assignments where profile_id = '00000000-0000-0000-0000-0000000000a2'), 'ci_sono')$$, 'Istruttore: NON risponde per un collega');
select public.respond_assignment((select id from public.assignments where profile_id = auth.uid() and removed_at is null), 'non_ci_sono');
select test.ok(test.rows($$select 1 from public.replacement_requests where status='aperta'$$) = 1, '«Non ci sono» apre una richiesta di sostituzione');
select test.ok(test.rows('select 1 from public.availability_responses') = 1, 'Istruttore: vede solo la propria risposta');
select test.fails($$select public.set_attendance((select a1 from ids), auth.uid(), 'presente')$$, 'Istruttore: NON registra presenze');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a2', false);
select test.ok(test.rows($$select 1 from public.replacement_requests where status='aperta'$$) = 1, 'Staff: vede la sostituzione da organizzare');
select test.ok(test.rows('select 1 from public.availability_responses') = 0, 'Staff: non vede le risposte altrui');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.admin_resolve_replacement((select id from public.replacement_requests where status='aperta'), '00000000-0000-0000-0000-0000000000a3', 'Concordato su WhatsApp');
select test.ok(test.rows($$select 1 from public.assignments where profile_id='00000000-0000-0000-0000-0000000000a3' and removed_at is null and replaces_id is not null$$) = 1, 'Sostituto assegnato e collegato al turno originale');
select test.ok(test.rows($$select 1 from public.assignments where profile_id='00000000-0000-0000-0000-0000000000a1'$$) = 1, 'Turno originale conservato nello storico');
select test.ok(test.rows($$select 1 from public.audit_log where table_name='assignments'$$) >= 4, 'Modifiche ai turni tracciate (audit)');
select test.fails($$select public.set_attendance((select a1 from ids), '00000000-0000-0000-0000-0000000000a2', 'presente')$$, 'Presenza effettiva non registrabile su date future');
select public.admin_assign((select p1 from ids), '00000000-0000-0000-0000-0000000000a2');
select public.admin_assign((select p1 from ids), '00000000-0000-0000-0000-0000000000a3');
select public.set_attendance((select p1 from ids), '00000000-0000-0000-0000-0000000000a2', 'presente', 'da registro cartaceo');
select public.set_attendance((select p1 from ids), '00000000-0000-0000-0000-0000000000a3', 'assente');
select test.ok(test.rows($$select 1 from public.attendance_sheet(current_date-5, current_date+30) where display_name='Istruttore Due' and app_response is null and attendance='presente'$$) = 1,
  'Presente senza conferma app: colonne distinte');
select test.ok(test.rows($$select 1 from public.attendance_sheet(current_date, current_date+30) where display_name='Istruttore Uno' and app_response='non_ci_sono' and attendance is null$$) = 0,
  'Assegnazione rimossa non compare nel registro');
select test.ok(test.rows($$select 1 from public.audit_log where table_name='attendance_records'$$) = 2, 'Modifiche alle presenze tracciate');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000f', false);
select test.fails($$select public.set_attendance((select a1 from ids), '00000000-0000-0000-0000-0000000000a2', 'assente')$$, 'Fabio: presenze bloccate finché non autorizzato');
select test.fails($$select public.attendance_sheet(current_date, current_date+30)$$, 'Fabio: registro bloccato finché non autorizzato');
select test.fails($$select public.admin_assign((select a2 from ids), '00000000-0000-0000-0000-00000000000f')$$, 'Fabio: NON assegna turni');
create temp table w as select public.create_workout('Novembre – Settimana 1') id;
grant select on w to authenticated;
select public.save_workout_version((select id from w), null, 'Novembre – Settimana 1', 'Distanza totale nuoto: 1100m',
  '[{"title":"Riscaldamento","body":"50m nuoto pinnato a stile"}]'::jsonb, 'testo originale');
select test.fails($$select public.save_workout_version((select id from w), null, 'x', null, '[]'::jsonb, null)$$, 'Conflitto di versione rilevato (nessuna sovrascrittura silenziosa)');
select test.fails($$select public.save_workout_version((select id from w), (select current_version_id from public.workouts where id=(select id from w)), 'x', null, '{"a":1}'::jsonb, null)$$, 'Struttura scheda non valida rifiutata');
insert into storage.objects(bucket_id, name) values ('workout-pdfs', 'workouts/' || (select id from w) || '/originale.pdf');
select public.register_workout_file((select id from w), 'workouts/' || (select id from w) || '/originale.pdf', 'Allenamenti.pdf', 120000);
select test.fails($$insert into storage.objects(bucket_id, name) values ('workout-pdfs', 'altro/x.pdf')$$, 'Storage: percorso non consentito');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(test.rows('select 1 from public.workouts') = 0, 'Istruttore: non vede le bozze');
select test.ok(test.rows('select 1 from public.workout_versions') = 0, 'Istruttore: non vede versioni non pubblicate');
select test.fails($$select public.create_workout('x')$$, 'Istruttore: NON crea allenamenti');
select test.fails($$select public.set_workout_week((select id from w), date '2026-11-09')$$, 'Istruttore: NON assegna la settimana a una scheda');
select test.fails($$insert into storage.objects(bucket_id, name) values ('workout-pdfs', 'workouts/' || (select id from w) || '/hack.pdf')$$, 'Istruttore: NON carica PDF');
select test.ok(test.rows($$select 1 from storage.objects where bucket_id='workout-pdfs'$$) = 0, 'Istruttore: PDF di bozza non accessibile');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000f', false);
select test.fails($$select public.publish_workout((select id from w), (select current_version_id from public.workouts where id=(select id from w)), false)$$, 'Pubblicazione senza revisione confermata rifiutata');
select public.publish_workout((select id from w), (select current_version_id from public.workouts where id=(select id from w)), true, false);
select test.fails($$select public.set_workout_week((select id from w), date '2026-11-10')$$, 'Settimana: deve iniziare di lunedì');
select public.set_workout_week((select id from w), date '2026-11-09');
select test.ok((select week_of from public.workouts where id=(select id from w)) = date '2026-11-09', 'Fabio: settimana della scheda salvata');
select test.ok((select bool_or((x->>'week_of') = '2026-11-09') from jsonb_array_elements(public.app_workouts()) x), 'Elenco allenamenti: settimana inclusa');
select public.save_workout_version((select id from w), (select current_version_id from public.workouts where id=(select id from w)), 'Novembre – Settimana 1', 'bozza', '[]'::jsonb, null);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(test.rows('select 1 from public.workouts') = 1, 'Istruttore: vede la scheda pubblicata');
select test.ok(test.rows('select 1 from public.workout_versions') = 1, 'Istruttore: vede solo la versione approvata, non la bozza successiva');
select test.ok(test.rows($$select 1 from storage.objects where bucket_id='workout-pdfs'$$) = 0, 'PDF originale non condiviso: non accessibile');
reset role;
select test.fails($$update public.workouts set share_original = true$$, 'PDF originale: condivisione con lo staff impossibile (decisione Mario)');
set role authenticated; select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(test.rows($$select 1 from public.workout_files$$) = 0, 'Istruttore: non vede i file originali');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000f', false);
select test.ok(test.rows($$select 1 from storage.objects where bucket_id='workout-pdfs'$$) = 1, 'Fabio: vede il PDF originale archiviato');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.admin_set_active('00000000-0000-0000-0000-0000000000a1', false);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);   -- stesso token, ancora "valido"
select test.ok(public.whoami() is null, 'Revoca: whoami vuoto');
select test.ok(test.rows('select 1 from public.activities') = 0, 'Revoca: niente calendario');
select test.ok(test.rows('select 1 from public.assignments') = 0, 'Revoca: niente turni');
select test.ok(test.rows('select 1 from public.workouts') = 0, 'Revoca: niente allenamenti');
select test.ok(test.rows('select 1 from public.workout_versions') = 0, 'Revoca: niente schede');
select test.ok(test.rows('select 1 from public.announcements') = 0, 'Revoca: niente comunicazioni');
select test.ok(test.rows('select 1 from public.attendance_records') = 0, 'Revoca: niente presenze');
select test.ok(test.rows('select 1 from public.profiles') = 0, 'Revoca: niente anagrafica');
select test.ok(test.rows('select 1 from public.replacement_requests') = 0, 'Revoca: niente sostituzioni');
select test.ok(test.rows($$select 1 from storage.objects$$) = 0, 'Revoca: niente PDF né nuovi link firmati');
select test.fails($$select public.respond_assignment('00000000-0000-0000-0000-000000000000','ci_sono')$$, 'Revoca: niente scritture');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.ok(test.rows($$select 1 from public.assignments where profile_id='00000000-0000-0000-0000-0000000000a1'$$) = 1, 'Revoca: storico conservato');
select public.admin_set_active('00000000-0000-0000-0000-0000000000a1', true);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(public.whoami() is not null, 'Riattivazione: accesso ripristinato');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.admin_set_permissions('00000000-0000-0000-0000-00000000000f', false, true, true);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000f', false);
select test.fails($$select public.set_attendance((select p1 from ids), '00000000-0000-0000-0000-0000000000a2', 'assente')$$, 'Fabio: presenze sempre bloccate (solo Mario)');
select test.ok((public.whoami()->>'can_manage_workouts')::boolean, 'Fabio: mantiene la gestione allenamenti');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.ok(public.admin_assign_weekday('00000000-0000-0000-0000-0000000000a3', current_date, current_date + 30, extract(isodow from (select date from public.activities where id=(select a2 from ids)))::int, 'allenamento') >= 4, 'Mario: assegna una persona a tutti i giorni X del periodo');
select test.ok(public.admin_assign_weekday('00000000-0000-0000-0000-0000000000a3', current_date, current_date + 30, extract(isodow from (select date from public.activities where id=(select a2 from ids)))::int, 'allenamento') = 0, 'Assegnazione rapida: nessun doppione');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.fails($$select public.admin_assign_weekday('00000000-0000-0000-0000-0000000000a1', current_date, current_date+30, 1, 'allenamento')$$, 'Istruttore: NON usa l''assegnazione rapida');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.admin_save_activity(null, current_date - 400, 'allenamento', 'Vecchia', null, null, null, false);
select public.set_attendance((select id from public.activities where title='Vecchia'), '00000000-0000-0000-0000-0000000000a2', 'presente');
select test.ok(public.admin_purge_expired_attendance() = 1, 'Pulizia: cancellata la presenza oltre 12 mesi');
select test.ok(test.rows($$select 1 from public.attendance_records$$) = 2, 'Pulizia: presenze recenti conservate');
select test.ok(test.rows($$select 1 from public.audit_log where table_name='attendance_records' and coalesce(new_data,old_data)->>'activity_id' = (select id::text from public.activities where title='Vecchia')$$) = 0, 'Pulizia: i dati cancellati non restano nello storico');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.fails($$select public.admin_purge_expired_attendance()$$, 'Istruttore: NON avvia la pulizia');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.admin_set_roles('00000000-0000-0000-0000-0000000000a2', false, false, true, false);   -- solo corsi
select test.fails($$select public.admin_assign((select a2 from ids), '00000000-0000-0000-0000-0000000000a2')$$, 'Istruttore solo corsi: non assegnabile agli allenamenti');
select test.fails($$select public.admin_set_roles('00000000-0000-0000-0000-0000000000a2', false, false, false, false)$$, 'Ruoli: almeno uno obbligatorio');
create temp table ss as select public.admin_save_season(null, '2026/2027', current_date + 60, current_date + 120,
  '[{"kind":"allenamento","isodow":2,"start":"21:00","end":"22:30"},{"kind":"corso","isodow":4,"start":"20:00","end":"21:30"}]'::jsonb) r;
grant select on ss to authenticated;
select test.ok(((select r from ss)->>'created')::int between 16 and 20, 'Stagione: serate generate da giorni e orari');
select test.ok(test.rows($$select 1 from public.activities where season_id is not null and kind='corso' and extract(isodow from date)=4 and start_time='20:00'$$) between 8 and 10, 'Stagione: corsi il giorno e all''ora indicati');
select public.admin_assign((select id from public.activities where season_id is not null and kind='corso' order by date limit 1), '00000000-0000-0000-0000-0000000000a2');
create temp table ss2 as select public.admin_save_season((select (r->>'season_id')::uuid from ss), '2026/2027', current_date + 60, current_date + 120,
  '[{"kind":"allenamento","isodow":3,"start":"21:00","end":"22:30"}]'::jsonb) r;
grant select on ss2 to authenticated;
select test.ok(((select r from ss2)->>'kept_with_staff')::int = 1 and ((select r from ss2)->>'removed')::int >= 15, 'Stagione modificata: serate tolte, quelle con istruttori conservate e segnalate');
select test.fails($$select public.admin_save_season(null, 'x', current_date + 70, current_date + 90, '[{"kind":"corso","isodow":1,"start":"20:00","end":"21:00"}]'::jsonb)$$, 'Stagioni sovrapposte rifiutate');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.fails($$select public.admin_save_season(null, 'x', current_date + 500, current_date + 600, '[{"kind":"corso","isodow":1,"start":"20:00","end":"21:00"}]'::jsonb)$$, 'Istruttore: NON imposta la stagione');
select test.ok(test.rows($$select 1 from public.seasons$$) = 1, 'Staff: vede la stagione');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.admin_save_activity(null, current_date + 200, 'corso', null, null, null, null, false);
create temp table ss3 as select public.admin_save_season(null, 'Prossima', current_date + 195, current_date + 205,
  jsonb_build_array(jsonb_build_object('kind','corso','isodow',extract(isodow from current_date + 200)::int,'start','20:00','end','21:30'))) r;
grant select on ss3 to authenticated;
select test.ok(((select r from ss3)->>'adopted')::int = 1 and test.rows($$select 1 from public.activities where date = current_date + 200 and kind='corso'$$) = 1, 'Stagione: serata già inserita adottata, nessun doppione');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000f', false);
create temp table av as select array_agg(id order by date) ids from public.activities where kind='allenamento' and date > current_date and date <= current_date + 30;
grant select on av to authenticated;
select test.ok(public.set_my_availability((select ids[1:3] from av), false) = 3, 'Staff: dichiara le serate in cui NON c''è');
select public.set_my_availability((select ids[4:5] from av), true);
select public.set_my_availability_note(current_date, 'Lavoro a turni: il martedì finisco alle 22');
select test.fails($$select public.set_my_availability(array[(select id from public.activities where date < current_date limit 1)], true)$$, 'Disponibilità: niente dichiarazioni su serate passate');
select test.ok(test.rows($$select 1 from public.declared_availability$$) = 5, 'Staff: vede le proprie disponibilità');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(test.rows($$select 1 from public.declared_availability$$) = 0 and test.rows($$select 1 from public.availability_notes$$) = 0, 'Staff: non vede le disponibilità altrui');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.ok(test.rows($$select 1 from public.declared_availability$$) = 5 and test.rows($$select 1 from public.availability_notes$$) = 1, 'Mario: vede tutte le disponibilità e le note');
select test.ok(((public.app_availability(current_date, current_date + 40))->'items') is not null, 'Mario: lettura disponibilità per l''app');
create temp table aw as select public.admin_assign_weekday('00000000-0000-0000-0000-00000000000f', current_date, current_date + 30, extract(isodow from (select date from public.activities where id = (select ids[1] from av)))::int, 'allenamento') n;
select test.ok(not exists (select 1 from public.assignments s where s.profile_id = '00000000-0000-0000-0000-00000000000f' and s.removed_at is null and s.activity_id = (select ids[1] from av))
  and (select n from aw) >= 1,
  'Assegnazione rapida: salta le serate dichiarate «non ci sono»');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select public.log_usage((select jsonb_agg(jsonb_build_object('kind', case when g = 1 then 'apertura' else 'sezione' end, 'view', 'home', 'v', 'test')) from generate_series(1, 35) g));
select public.log_usage('[{"kind":"errore","view":"work","detail":"prova errore"},{"kind":"inventato","detail":"x"}]'::jsonb);
select test.fails($$select 1 from public.usage_events$$, 'Registro: lo staff non legge il registro (nemmeno il proprio)');
select test.fails($$select public.app_usage_report()$$, 'Registro: lo staff non vede il riepilogo');
select test.fails($$insert into public.usage_events(profile_id, kind) values ('00000000-0000-0000-0000-00000000000f', 'apertura')$$, 'Registro: scrittura diretta in tabella vietata');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.fails($$select 1 from public.usage_events$$, 'Registro: nemmeno il responsabile lo legge dall''app');
select test.fails($$select public.app_usage_report()$$, 'Registro: riepilogo non accessibile al responsabile');
reset role;
select test.ok((select count(*) from public.usage_events where profile_id = '00000000-0000-0000-0000-0000000000a1') = 31, 'Registro: al massimo 30 eventi per invio, tipi sconosciuti scartati');
select test.ok((select (x->>'errors_30')::int = 1 and x->>'last_open' is not null from jsonb_array_elements(public.app_usage_report()->'people') x where x->>'name' = (select display_name from public.profiles where id = '00000000-0000-0000-0000-0000000000a1')), 'Registro: riepilogo per gli sviluppatori dal database');
set role authenticated; select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select test.ok(public.app_features() ? 'miei_turni', 'Interruttori: lo staff legge quali funzioni sono attive');
select test.fails($$update public.app_settings set features = '{}' where id = 1$$, 'Interruttori: nessuno li cambia dall''app (nemmeno leggendo la tabella)');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.fails($$update public.app_settings set features = '{}' where id = 1$$, 'Interruttori: nemmeno il responsabile li cambia dall''app');
reset role;
reset role;
set role authenticated; select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select test.fails($$select dev.take_snapshot('x')$$, 'Ripristino: nessun accesso dall''app (nemmeno il responsabile)');
reset role;
create temp table snap as select dev.take_snapshot('test') id, clock_timestamp() t0;
create temp table before as select (select count(*) from public.assignments where removed_at is null) a, (select count(*) from public.attendance_records) p,
  (select jsonb_agg(to_jsonb(x) - 'updated_at' order by id) from public.activities x) acts;
set role authenticated; select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select count(public.admin_unassign(id)) from public.assignments where removed_at is null;
reset role;
update public.activities set notes = 'PASTICCIO' where true; -- come Mario (stesso utente nel registro)
select test.ok((select count(*) from dev.changes((select t0 from snap), 'Mario') where tabella = 'assignments') >= 1, 'Ripristino: «chi ha fatto cosa» elenca le modifiche di Mario');
select test.ok((select sum(da_aggiornare) from dev.restore((select id from snap), array['turni'])) >= 1
  and (select count(*) from public.assignments where removed_at is null) = 0, 'Ripristino: la prova (dry run) conta senza cambiare nulla');
select test.fails($$select * from dev.restore((select id from snap), array['inventato'], dry_run => false)$$, 'Ripristino: gruppo sconosciuto rifiutato');
select * from dev.restore((select id from snap), array['turni'], dry_run => false);
select test.ok((select count(*) from public.assignments where removed_at is null) = (select a from before)
  and exists (select 1 from public.activities where notes = 'PASTICCIO'), 'Ripristino parziale: turni ripristinati, il resto invariato');
select * from dev.undo('Mario', (select t0 from snap), array['calendario'], dry_run => false);
select test.ok((select jsonb_agg(to_jsonb(x) - 'updated_at' order by id) from public.activities x) = (select acts from before)
  and (select count(*) from public.assignments where removed_at is null) = (select a from before), 'Annulla le azioni di una persona: serate riportate com''erano');
select test.ok((select count(*) from dev.snapshots where label like 'sicurezza prima%') = 2, 'Ripristino: fotografia di sicurezza prima di ogni ripristino');
reset role;
do $$ begin raise exception 'RISULTATI % ok / % falliti || %', (select count(*) filter (where ok) from test.results), (select count(*) filter (where not ok) from test.results),
  coalesce((select string_agg(name || coalesce(' ['||detail||']',''), ' | ') from test.results where not ok), 'nessun fallimento'); end $$;
