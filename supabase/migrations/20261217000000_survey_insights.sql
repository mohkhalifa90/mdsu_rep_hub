-- Survey insights: mark written answers (good / problem / idea), pin the ones to bring to the
-- meeting, and an overview of all surveys for the Head of Education.

create table if not exists public.survey_answer_marks (
  survey_id   uuid not null references public.surveys (id) on delete cascade,
  response_id uuid not null references public.survey_responses (id) on delete cascade,
  question_id uuid not null references public.survey_questions (id) on delete cascade,
  tag         text check (tag in ('good', 'problem', 'idea')),
  pinned      boolean not null default false,
  primary key (response_id, question_id)
);
create index if not exists survey_answer_marks_survey_idx on public.survey_answer_marks (survey_id);
alter table public.survey_answer_marks enable row level security;
drop policy if exists sm_all on public.survey_answer_marks;
create policy sm_all on public.survey_answer_marks for all to authenticated
  using (public.owns_survey(survey_id)) with check (public.owns_survey(survey_id));
grant select, insert, update, delete on public.survey_answer_marks to authenticated;

-- One row per survey you may see: answers and how happy people were in the 1–5 ratings
create or replace function public.survey_dashboard()
returns table (survey_id uuid, title text, council_id uuid, author_id uuid, created_at timestamptz,
               answers int, ratings int, rating_avg numeric, happy int, unhappy int)
language sql stable security definer set search_path = public as $$
  select s.id, s.title, s.council_id, s.author_id, s.created_at,
    (select count(*)::int from public.survey_responses r where r.survey_id = s.id),
    count(v.x)::int,
    round(avg(v.x), 2),
    count(*) filter (where v.x >= 4)::int,
    count(*) filter (where v.x <= 2)::int
  from public.surveys s
  left join lateral (
    select (r.answers ->> q.id::text)::numeric as x
    from public.survey_questions q
    join public.survey_responses r on r.survey_id = q.survey_id
    where q.survey_id = s.id and q.kind = 'scale' and r.answers ? q.id::text
  ) v on true
  where public.owns_survey(s.id)
  group by s.id
$$;
grant execute on function public.survey_dashboard() to authenticated;
