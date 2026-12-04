-- Surveys
-- Reps and the Head of Education make short surveys; students answer through a public link
-- (or QR code) without an account, anonymously. The writer and the Head of Education see the
-- results. A survey can (optionally) belong to a council and to a meeting.

create table if not exists public.surveys (
  id          uuid primary key default gen_random_uuid(),
  slug        text not null unique default substr(replace(gen_random_uuid()::text, '-', ''), 1, 10),
  title       text not null,
  description text not null default '',
  author_id   uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  council_id  uuid references public.councils (id) on delete set null,
  meeting_id  uuid references public.meetings (id) on delete set null,
  status      text not null default 'open' check (status in ('open', 'closed')),
  closes_on   date,
  created_at  timestamptz not null default now()
);

create table if not exists public.survey_questions (
  id         uuid primary key default gen_random_uuid(),
  survey_id  uuid not null references public.surveys (id) on delete cascade,
  position   int not null default 0,
  kind       text not null check (kind in ('choice', 'multi', 'scale', 'text')),
  text       text not null,
  options    text[] not null default '{}',
  required   boolean not null default true
);

create table if not exists public.survey_responses (
  id         uuid primary key default gen_random_uuid(),
  survey_id  uuid not null references public.surveys (id) on delete cascade,
  answers    jsonb not null default '{}'::jsonb,   -- question id → text / list of texts / number
  client     text,                                  -- a hashed network address, only to slow down spam
  created_at timestamptz not null default now()
);
create index if not exists survey_responses_survey_idx on public.survey_responses (survey_id, created_at);
create index if not exists survey_questions_survey_idx on public.survey_questions (survey_id, position);

alter table public.surveys enable row level security;
alter table public.survey_questions enable row level security;
alter table public.survey_responses enable row level security;

-- who may see / manage a survey: its writer and the Head of Education
create or replace function public.owns_survey(p_survey uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_officer() or exists (select 1 from public.surveys s where s.id = p_survey and s.author_id = auth.uid())
$$;
grant execute on function public.owns_survey(uuid) to authenticated;

drop policy if exists sv_read on public.surveys;
drop policy if exists sv_ins on public.surveys;
drop policy if exists sv_upd on public.surveys;
drop policy if exists sv_del on public.surveys;
create policy sv_read on public.surveys for select to authenticated using (public.owns_survey(id));
create policy sv_ins  on public.surveys for insert to authenticated with check (author_id = auth.uid() and public.is_active_user());
create policy sv_upd  on public.surveys for update to authenticated using (public.owns_survey(id)) with check (public.owns_survey(id));
create policy sv_del  on public.surveys for delete to authenticated using (public.owns_survey(id));

drop policy if exists sq_all on public.survey_questions;
create policy sq_all on public.survey_questions for all to authenticated
  using (public.owns_survey(survey_id)) with check (public.owns_survey(survey_id));

drop policy if exists sr_read on public.survey_responses;
drop policy if exists sr_del on public.survey_responses;
create policy sr_read on public.survey_responses for select to authenticated using (public.owns_survey(survey_id));
create policy sr_del  on public.survey_responses for delete to authenticated using (public.owns_survey(survey_id));
grant select, insert, update, delete on public.surveys, public.survey_questions to authenticated;
grant select, delete on public.survey_responses to authenticated;

-- ---------- the public side (no account needed) ----------
create or replace function public.survey_is_open(s public.surveys) returns boolean
language sql stable as $$
  select s.status = 'open' and (s.closes_on is null or (now() at time zone 'Europe/Stockholm')::date <= s.closes_on)
$$;

-- the survey and its questions, for the answer page
create or replace function public.public_survey(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.surveys;
begin
  select * into s from public.surveys where slug = p_slug;
  if s.id is null then return null; end if;
  return jsonb_build_object(
    'title', s.title, 'description', s.description, 'open', public.survey_is_open(s),
    'questions', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'kind', q.kind, 'text', q.text,
                                            'options', q.options, 'required', q.required) order by q.position)
                           from public.survey_questions q where q.survey_id = s.id), '[]'::jsonb));
end $$;
revoke execute on function public.public_survey(text) from public;
grant execute on function public.public_survey(text) to anon, authenticated;

-- send the answers; anonymous. At most 30 answers an hour from one network address per survey.
create or replace function public.submit_survey(p_slug text, p_answers jsonb) returns void
language plpgsql volatile security definer set search_path = public as $$
declare
  s public.surveys;
  q record;
  v jsonb;
  clean jsonb := '{}'::jsonb;
  who text;
begin
  select * into s from public.surveys where slug = p_slug;
  if s.id is null then raise exception 'Survey not found'; end if;
  if not public.survey_is_open(s) then raise exception 'This survey is closed'; end if;
  begin
    who := md5(coalesce(split_part(current_setting('request.headers', true)::jsonb ->> 'x-forwarded-for', ',', 1), '')
               || s.id::text);
  exception when others then who := null; end;
  if who is not null and (select count(*) from public.survey_responses
                          where survey_id = s.id and client = who and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Too many answers from this network – try again later';
  end if;
  for q in select * from public.survey_questions where survey_id = s.id loop
    v := p_answers -> q.id::text;
    if v is null or v = 'null'::jsonb or v = '""'::jsonb or v = '[]'::jsonb then
      if q.required then raise exception 'Please answer: %', q.text; end if;
      continue;
    end if;
    if q.kind = 'text' then
      clean := clean || jsonb_build_object(q.id::text, left(v #>> '{}', 2000));
    elsif q.kind = 'scale' then
      if jsonb_typeof(v) <> 'number' or (v::text)::int not between 1 and 5 then raise exception 'Bad rating'; end if;
      clean := clean || jsonb_build_object(q.id::text, (v::text)::int);
    elsif q.kind = 'choice' then
      if not (v #>> '{}') = any (q.options) then raise exception 'Bad choice'; end if;
      clean := clean || jsonb_build_object(q.id::text, v #>> '{}');
    else -- multi
      if jsonb_typeof(v) <> 'array' then raise exception 'Bad choice'; end if;
      clean := clean || jsonb_build_object(q.id::text,
        (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements_text(v) x where x = any (q.options)));
    end if;
  end loop;
  insert into public.survey_responses (survey_id, answers, client) values (s.id, clean, who);
end $$;
revoke execute on function public.submit_survey(text, jsonb) from public;
grant execute on function public.submit_survey(text, jsonb) to anon, authenticated;

-- number of answers per survey (for the list)
create or replace function public.survey_counts() returns table (survey_id uuid, answers int, last_at timestamptz)
language sql stable security definer set search_path = public as $$
  select r.survey_id, count(*)::int, max(r.created_at) from public.survey_responses r
  where public.owns_survey(r.survey_id) group by r.survey_id
$$;
grant execute on function public.survey_counts() to authenticated;
