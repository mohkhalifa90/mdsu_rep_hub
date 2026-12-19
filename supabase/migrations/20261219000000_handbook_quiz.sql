-- SR handbook and quiz in the app (instead of a PDF on Teams and Socrative).
-- * The Head of Education uploads the handbook PDF; reps open it from the app (also at a given page).
-- * The SR quiz: the questions and right answers stay in the database (reps never receive the answers
--   list). After each answer the rep sees right/wrong and the explanation. 80 % or more → quiz_passed is
--   set automatically. Unlimited tries. A new semester resets it and asks everyone to redo the quiz.
-- * No pay without the quiz: a time report cannot be sent before the quiz is passed this semester.

-- ---------- settings ----------
alter table public.app_settings
  add column if not exists handbook_url        text check (handbook_url is null or handbook_url ~ '^https?://'),
  add column if not exists handbook_updated_at timestamptz,
  add column if not exists quiz_pass_percent   int not null default 80 check (quiz_pass_percent between 1 and 100);

-- handbook files: anyone with the link can read (it is a public guide), only the Head of Education uploads
do $outer$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public) values ('docs', 'docs', true) on conflict (id) do nothing;
    execute $p$ drop policy if exists docs_upload on storage.objects $p$;
    execute $p$ drop policy if exists docs_delete on storage.objects $p$;
    execute $p$ create policy docs_upload on storage.objects for insert to authenticated
      with check (bucket_id = 'docs' and public.is_officer()) $p$;
    execute $p$ create policy docs_delete on storage.objects for delete to authenticated
      using (bucket_id = 'docs' and public.is_officer()) $p$;
  end if;
end $outer$;

-- ---------- questions ----------
create table if not exists public.quiz_questions (
  id            uuid primary key default gen_random_uuid(),
  position      int not null default 0,
  text          text not null check (length(trim(text)) > 0),
  multi         boolean not null default false,          -- several answers allowed
  options       text[] not null check (cardinality(options) between 2 and 12),
  correct       int[] not null check (cardinality(correct) >= 1),  -- 0-based indexes into options
  explanation   text not null default '',
  handbook_page int check (handbook_page is null or handbook_page between 1 and 500),
  needs_check   boolean not null default false,          -- answer taken from the handbook, please confirm
  updated_at    timestamptz not null default now()
);
alter table public.quiz_questions enable row level security;
drop policy if exists qq_officer on public.quiz_questions;
create policy qq_officer on public.quiz_questions for all to authenticated
  using (public.is_officer()) with check (public.is_officer());
grant select, insert, update, delete on public.quiz_questions to authenticated;

create or replace function public.quiz_question_valid() returns trigger language plpgsql as $$
begin
  if exists (select 1 from unnest(new.correct) c where c < 0 or c >= cardinality(new.options)) then
    raise exception 'A right answer points to an option that does not exist';
  end if;
  if not new.multi and cardinality(new.correct) <> 1 then
    raise exception 'A one-answer question needs exactly one right answer';
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists quiz_question_valid on public.quiz_questions;
create trigger quiz_question_valid before insert or update on public.quiz_questions
  for each row execute function public.quiz_question_valid();

-- ---------- attempts ----------
create table if not exists public.quiz_attempts (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  semester_id uuid references public.semesters (id) on delete set null,
  score       int not null,
  total       int not null,
  percent     int not null,
  passed      boolean not null,
  answers     jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now()
);
create index if not exists quiz_attempts_user_idx on public.quiz_attempts (user_id, created_at desc);
alter table public.quiz_attempts enable row level security;
drop policy if exists qa_read on public.quiz_attempts;
create policy qa_read on public.quiz_attempts for select to authenticated
  using (user_id = auth.uid() or public.is_officer());
grant select on public.quiz_attempts to authenticated;

-- the quiz may set quiz_passed for the rep (only through quiz_submit)
create or replace function public.guard_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_officer() and auth.uid() is not null then
    if new.role <> old.role or new.is_member <> old.is_member
       or (new.quiz_passed <> old.quiz_passed
           and not (new.quiz_passed and coalesce(current_setting('mdsu.quiz_pass', true), '') = 'on'))
       or new.active <> old.active or new.email is distinct from old.email
       or new.approval <> old.approval then
      raise exception 'Only the Head of Education can change role, membership, quiz or status';
    end if;
  end if;
  return new;
end $$;

-- ---------- the quiz for reps ----------
-- questions without the right answers
create or replace function public.quiz_for_me()
returns table (id uuid, "position" int, text text, multi boolean, options text[], handbook_page int)
language sql stable security definer set search_path = public as $$
  select q.id, q.position, q.text, q.multi, q.options, q.handbook_page
  from public.quiz_questions q
  where public.is_active_user()
  order by q.position, q.text
$$;
grant execute on function public.quiz_for_me() to authenticated;

create or replace function public.same_answers(a int[], b int[]) returns boolean
language sql immutable as $$
  select coalesce((select array_agg(distinct x order by x) from unnest(a) x), '{}')
       = coalesce((select array_agg(distinct x order by x) from unnest(b) x), '{}')
$$;

-- check one answer: right or wrong, the right answer and why (shown after answering, as on Socrative)
create or replace function public.quiz_check(p_question uuid, p_chosen int[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare q public.quiz_questions;
begin
  if not public.is_active_user() then raise exception 'Your account is not activated yet'; end if;
  select * into q from public.quiz_questions where id = p_question;
  if q.id is null then raise exception 'Question not found'; end if;
  return jsonb_build_object('correct', public.same_answers(p_chosen, q.correct), 'answer', to_jsonb(q.correct),
                            'explanation', q.explanation, 'page', q.handbook_page);
end $$;
grant execute on function public.quiz_check(uuid, int[]) to authenticated;

-- hand in: the score is counted here, never trusted from the app
create or replace function public.quiz_submit(p_answers jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q record; total int := 0; score int := 0; pct int; need int; ok boolean; sem uuid; chosen int[];
begin
  if not public.is_active_user() then raise exception 'Your account is not activated yet'; end if;
  for q in select id, correct from public.quiz_questions loop
    total := total + 1;
    chosen := coalesce((select array_agg(value::int) from jsonb_array_elements_text(p_answers -> q.id::text)), '{}');
    if public.same_answers(chosen, q.correct) then score := score + 1; end if;
  end loop;
  if total = 0 then raise exception 'The quiz has no questions yet'; end if;
  pct := floor(score * 100.0 / total);
  select coalesce(quiz_pass_percent, 80) into need from public.app_settings;
  ok := pct >= coalesce(need, 80);
  select id into sem from public.semesters where is_current;
  insert into public.quiz_attempts (user_id, semester_id, score, total, percent, passed, answers)
  values (auth.uid(), sem, score, total, pct, ok, coalesce(p_answers, '{}'::jsonb));
  if ok then
    perform set_config('mdsu.quiz_pass', 'on', true);
    update public.profiles set quiz_passed = true where id = auth.uid() and not quiz_passed;
    perform set_config('mdsu.quiz_pass', 'off', true);
  end if;
  return jsonb_build_object('score', score, 'total', total, 'percent', pct, 'passed', ok, 'need', coalesce(need, 80));
end $$;
grant execute on function public.quiz_submit(jsonb) to authenticated;

-- results for the Head of Education: every active rep, best result this semester
create or replace function public.quiz_results()
returns table (user_id uuid, full_name text, quiz_passed boolean, best_percent int, attempts int, last_at timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.quiz_passed,
         (select max(a.percent) from public.quiz_attempts a
           where a.user_id = p.id and a.semester_id is not distinct from (select id from public.semesters where is_current)),
         (select count(*)::int from public.quiz_attempts a
           where a.user_id = p.id and a.semester_id is not distinct from (select id from public.semesters where is_current)),
         (select max(a.created_at) from public.quiz_attempts a where a.user_id = p.id)
  from public.profiles p
  where public.is_officer() and p.role = 'rep' and p.active
  order by p.quiz_passed, p.full_name
$$;
grant execute on function public.quiz_results() to authenticated;

-- ---------- no pay without the quiz ----------
create or replace function public.submit_time_report() returns public.time_reports
language plpgsql security definer set search_path = public as $$
declare s public.semesters; rep public.time_reports; n int;
begin
  if not public.is_active_user() then raise exception 'Your account is not activated yet'; end if;
  if not coalesce((select quiz_passed from public.profiles where id = auth.uid()), false) then
    raise exception 'Pass this semester''s SR quiz before you send your time report (More → Handbook & quiz)';
  end if;
  select * into s from public.semesters where is_current;
  if s.id is null then raise exception 'No active semester'; end if;
  select count(*) into n from public.time_entries where user_id = auth.uid() and semester_id = s.id;
  if n = 0 then raise exception 'Log at least one activity before submitting'; end if;

  insert into public.time_reports (user_id, semester_id) values (auth.uid(), s.id)
  on conflict (user_id, semester_id) do nothing;

  update public.time_reports
     set status = 'submitted', submitted_at = now(), reviewer_comment = null,
         is_late = public.local_today() > s.report_deadline
   where user_id = auth.uid() and semester_id = s.id and status in ('draft', 'returned')
  returning * into rep;
  if rep.id is null then raise exception 'Report is already submitted'; end if;

  insert into public.notifications (user_id, title, body, link)
  select p.id, 'Time report submitted', (select full_name from public.profiles where id = auth.uid()), 'reports'
  from public.profiles p where p.role in ('officer', 'admin') and p.active;
  return rep;
end $$;

-- ---------- new semester: the reminder opens the quiz ----------
create or replace function public.start_new_semester(p_name text, p_starts date, p_ends date,
                                                     p_deadline date, p_reminder date)
returns public.semesters
language plpgsql security definer set search_path = public as $$
declare old public.semesters; s public.semesters;
begin
  if not public.is_officer() then raise exception 'Not allowed'; end if;
  select * into old from public.semesters where is_current;
  update public.semesters set is_current = false where is_current;
  insert into public.semesters (name, starts_on, ends_on, report_deadline, reminder_date, hourly_rate,
                                half_hour_rate, escalate_after, agenda_call_days, agenda_deadline_days, is_current)
  values (p_name, p_starts, p_ends, p_deadline, p_reminder,
          coalesce(old.hourly_rate, 130), coalesce(old.half_hour_rate, 65),
          coalesce(old.escalate_after, 2), coalesce(old.agenda_call_days, 7),
          coalesce(old.agenda_deadline_days, 2), true)
  returning * into s;
  update public.profiles set quiz_passed = false where role = 'rep';
  insert into public.notifications (user_id, title, body, link)
  select id, 'New semester: take the SR quiz again',
         'Score at least 80 % to stay appointed and to be paid for your hours. It takes about 10 minutes.', 'quiz'
  from public.profiles where role = 'rep' and active;
  return s;
end $$;

-- ---------- the 26 questions of the SR quiz (handbook of 2026-10-13) ----------
-- Right answers and explanations are taken from the handbook. Questions with needs_check = true were not
-- answered word for word by the handbook: the Head of Education confirms them in the app.
-- handbook_page = page in the PDF file (the cover is page 1).
insert into public.quiz_questions (position, text, multi, options, correct, explanation, handbook_page, needs_check)
select * from (values
 (1, 'What is the main purpose of the student union according to Swedish law?', false,
  array['Host parties and events', 'Give out discounts to members', 'Work with student influence'], array[2],
  'Section 2: MDSU is a non-profit organisation whose main purpose is to work with student influence, which is regulated by Swedish law.', 4, false),
 (2, 'Who has the highest decision-making right at the student union?', true,
  array['Members', 'Chairman of the union', 'Presidium', 'The student union council', 'The student union board'], array[0, 3],
  'Section 2: the union members are at the top of the organisation with the highest decision-making power. They are represented through the MDSU Council.', 4, true),
 (3, 'Which policy document regulates student influence at MDU?', false,
  array['Policies, goals and rules for student influence at MDU', 'Policies, goals and guidelines for student influence at MDU',
        'Directives, policies and procedures for student influence at MDU', 'Guidelines, policies and objectives for student influence at MDU',
        'Regulations, objectives and guidelines for student influence at MDU'], array[0],
  'Section 3: student influence at MDU is regulated by the document "Policies, goals and rules for student influence at MDU".', 6, false),
 (4, 'What does student influence entail?', true,
  array['Students have the right to be represented in preparatory and decision-making bodies', 'Students have the right to exert influence over their education',
        'Students can control all aspects of university policies', 'Students are solely responsible for academic programme changes'], array[0, 1],
  'Section 3: all students have the right to be represented in preparatory and decision-making bodies, and a legal right to exert influence over their education. They do not control everything.', 6, false),
 (5, 'Students have the right to influence:', true,
  array['Their education', 'Their study environment', 'The university administration'], array[0, 1],
  'Section 3: students have a legal right to influence their education, and their study environment is also included.', 6, false),
 (6, 'Which Swedish laws regulate student influence?', true,
  array['Higher Education Ordinance (1993:100)', 'Student Rights Act (1990:1342)', 'Student Welfare Ordinance (1991:100)',
        'Higher Learning Act (2005:1234)', 'Educational Standards Ordinance (2006:100)', 'Higher Education Act (1992:1434)'], array[0, 5],
  'Section 3: student influence is governed by the Higher Education Act (1992:1434) and the Higher Education Ordinance (1993:100).', 6, false),
 (7, 'Who can appoint student representatives to councils?', false,
  array['Programme associations', 'Teachers', 'Professors', 'Programme coordinator', 'Head of academy', 'Faculty programme director',
        'The student union', 'The vice-chancellor'], array[6],
  'Section 3: the student union has the full mandate to recruit and appoint student representatives. Nobody else can place students in councils without the union appointing them first.', 6, false),
 (8, 'Through which ways can you formally exert student influence?', true,
  array['Course/programme evaluations', 'Student representation', 'Programme association meeting', 'Discussion groups', 'Chat with teachers after class'], array[0, 1],
  'Section 3.1: there are two formal ways – course and programme evaluations, and student representation.', 6, false),
 (9, 'What is "student participation"?', true,
  array['Course/programme evaluations', 'Student representation', 'Programme association meeting', 'Discussion groups', 'Chats with teachers after class',
        'An informal form of student influence'], array[3, 4, 5],
  'Section 3.2: informal student influence covers everything that is not legally regulated, for example spontaneous conversations with teachers and taking part in work or project groups.', 6, true),
 (10, 'Which types of councils exist at MDU?', true,
  array['Programme council', 'Academy council', 'General council', 'SIEC'], array[0, 1],
  'Section 4: there are two types of councils at MDU – programme councils and educational area / institutional councils. SIEC is a committee of the student union, not a council at MDU.', 7, true),
 (11, 'What are the core expectations of a student representative?', true,
  array['Gather input from students', 'Attend council meetings', 'Be educated by completing the quiz with at least 80 % correct',
        'Pursue individual student errands', 'Random teacher meetings/projects', 'Lead council meetings', 'Attend open house'], array[0, 1, 2],
  'Section 5.2: gather input from other students, attend council meetings and complete the quiz with at least 80 % correct. Individual errands go to the student ombudsman.', 8, false),
 (12, 'What is SIEC?', true,
  array['A non-decision-making committee established by the student union', 'Student Influence Education Committee', 'A decision-making committee',
        'A committee established by MDU'], array[0, 1],
  'Section 8: the Student Influence Education Committee (SIEC) was created by the student union and has no decision-making rights.', 11, false),
 (13, 'How often are SIEC meetings held?', true,
  array['Once a month', 'The first Monday of each month', 'Two times per term', 'Once every other week'], array[0, 1],
  'Section 8: SIEC meets on the first Monday of each month (except January, July and August) – that is, once a month.', 11, false),
 (14, 'How can you be an active student representative?', true,
  array['Skip council meetings', 'Talk to students you represent', 'Go to SIEC meetings', 'Neglect to fill in SIEC forms/agendas', 'Create a survey',
        'Read old course/programme evaluations', 'Class visits informing about parties', 'Go to class visits and inform about student influence'], array[1, 2, 4, 5, 7],
  'Sections 5.2 and 10: talk to the students you represent, go to SIEC, create surveys, read earlier evaluations and make class visits about student influence.', 8, false),
 (15, 'What rights do you have as a student representative during a meeting?', true,
  array['A voice as valuable as other attendees', 'A right to bring up problems regarding your education', 'A right to question decisions and other matters',
        'The right to come with suggestions for improvements', 'A right to act disrespectfully and unprofessionally', 'The right to leave a meeting without prior notice',
        'The right to only bring up matters that are important to you'], array[0, 1, 2, 3],
  'Section 9.2.3: it is your right to question topics, give feedback and suggest improvements – your voice is as valuable as anyone else''s.', 12, false),
 (16, 'What rights do you have as a student representative before and after a meeting?', true,
  array['The right to get meeting invites to councils', 'The right to get the agenda', 'The right to get the protocol',
        'The right to get access to Teams channels (if they have it)'], array[0, 1, 2, 3],
  'Sections 9.1 and 9.3: you have the right to attend, to get the agenda (by email or Teams) and to get the protocol afterwards.', 11, true),
 (17, 'What matters can be raised at a programme council?', true,
  array['Course literature', 'Exams', 'The classroom environment', 'Courses: content, structure, occurrence', 'Examination forms',
        'Course/programme evaluations', 'The schedule', 'Individual student errands', 'Changing the bus colour', 'Firing teachers'], array[0, 1, 2, 3, 4, 5, 6],
  'Section 4.1: the programme as a whole is discussed – courses, examinations, course literature, the schedule etc. Individual errands go to the student ombudsman.', 7, true),
 (18, 'What counts as active student representative work eligible for payment?', true,
  array['Answer emails regarding education-related questions', 'Attending councils', 'Attending SIEC', 'Preparatory work before meetings',
        'Class visits to inform about student representation and student influence', 'Creating and conducting a survey to gain input about the education',
        'Random chats with students not concerning student influence', 'Sitting on the campus bus', 'Programme association meetings',
        'Engaging in personal hobbies', 'Answer emails from friends unrelated to education'], array[0, 1, 2, 3, 4, 5],
  'Section 11.1: gathering input, class visits, council and SIEC meetings, preparation and education-related emails count. Travel time and meetings not about student influence do not.', 13, true),
 (19, 'What must you submit alongside your time report to receive payment?', false,
  array['Bank details only', 'A document with all meeting notes/materials justifying the work', 'A letter from your professor'], array[1],
  'Section 11: to be approved for payment you submit a document with your meeting notes or other material that justifies the work.', 13, false),
 (20, 'What has the student union achieved through student influence?', true,
  array['Better graduation ceremony', 'No exams on weekends', 'Anonymity on exams', 'Extended operating hours for the MDU bus', 'Free menstrual products in restrooms'],
  array[0, 1, 2, 3, 4],
  'Section 3.3: all of these – better graduation ceremony, no exams on weekends, anonymity on exams, extended MDU-bus timetables and free menstrual products.', 7, false),
 (21, 'What can the student ombudsman help students with?', true,
  array['Legal questions', 'Student rights and responsibilities', 'Individual errands', 'Change a course', 'Career counselling', 'Housing assistance'], array[0, 1, 2],
  'Section 14: the student and doctoral ombud helps with individual errands, student rights and legal questions about your education.', 16, false),
 (22, 'Where can you report an accident that happens during your studies?', false,
  array['The student union', 'Student ombudsman', 'Aj, Oj, Halloj', 'Student Health Centre', 'Student Centre'], array[2],
  'Section 14: injuries and accidents during your studies are reported through Aj, Oj, Halloj.', 17, false),
 (23, 'When should you submit the time report?', false,
  array['At the start of the term', 'At the end of the term', 'After each meeting', 'Before each meeting', 'After each month', 'Before the 25th of each month'], array[1],
  'Section 11: at the end of the semester you submit the time report and get paid. (You log your hours after each meeting, but submit once.)', 13, false),
 (24, 'What can you do if someone is withholding information from you?', false,
  array['Ignore it', 'File a complaint without discussing first', 'Demand it by asking and claim your right', 'Find the information yourself'], array[2],
  'Section 12.3.1: "Claim the cards on the table" – demand to get the same information as everyone else.', 15, false),
 (25, 'What is the hourly pay rate for an active student representative who is a member of the student union?', false,
  array['120 SEK', '150 SEK', '140 SEK', '130 SEK'], array[3],
  'Section 11: members are paid 130 SEK an hour (65 SEK per started half hour).', 13, false),
 (26, 'Who should you contact if you want to withdraw as a student representative?', false,
  array['The student ombudsman', 'The Student Centre', 'The Head of Education at the student union', 'The Head of Study Environment at the student union',
        'The vice-chancellor', 'The programme responsible'], array[2],
  'Section 13: email utbildning@mdsu.se – the Head of Education – with your reason and when it takes effect.', 16, false)
) as v(position, text, multi, options, correct, explanation, handbook_page, needs_check)
where not exists (select 1 from public.quiz_questions);
