-- Questions and quick facts point to a handbook SECTION (e.g. "11.1"), not to a page.
-- One small table says on which page of the PDF each section starts. When a new version of the
-- handbook moves things around, the Head of Education only updates that table – not every question.

alter table public.app_settings
  add column if not exists handbook_sections jsonb,
  add column if not exists handbook_pages_checked_at timestamptz;

-- sections of the handbook of 2026-10-13 (page = page in the PDF file, the cover is page 1)
update public.app_settings set handbook_sections = '[
  {"section":"1","title":"Purpose","page":4},
  {"section":"2","title":"Mälardalen Student Union (MDSU)","page":4},
  {"section":"3","title":"Student influence","page":6},
  {"section":"3.1","title":"Formal student influence","page":6},
  {"section":"3.2","title":"Informal student influence","page":6},
  {"section":"3.3","title":"Examples of student influence","page":7},
  {"section":"4","title":"The councils at the university","page":7},
  {"section":"4.1","title":"Program council","page":7},
  {"section":"4.2","title":"Educational areas / institutional councils","page":7},
  {"section":"5","title":"To be a student representative","page":8},
  {"section":"5.1","title":"How to become a student representative","page":8},
  {"section":"5.2","title":"Expectations as a student representative","page":8},
  {"section":"6","title":"How to work as a student representative","page":9},
  {"section":"7","title":"How to strengthen student influence","page":10},
  {"section":"8","title":"Student influence education committee (SIEC)","page":11},
  {"section":"9","title":"Meeting etiquette","page":11},
  {"section":"9.1","title":"Before meetings","page":11},
  {"section":"9.2","title":"During meetings","page":12},
  {"section":"9.2.3","title":"Speaking and participating in discussions","page":12},
  {"section":"9.3","title":"After meetings","page":12},
  {"section":"10","title":"Summary of how to gather student input","page":13},
  {"section":"11","title":"Work hours","page":13},
  {"section":"11.1","title":"What counts as work?","page":13},
  {"section":"11.2","title":"What does not count as work?","page":13},
  {"section":"11.5","title":"Do you want my bank details?","page":14},
  {"section":"12","title":"Communication techniques","page":14},
  {"section":"12.3","title":"Withholding information","page":15},
  {"section":"13","title":"Withdrawal from the position & certificate","page":16},
  {"section":"14","title":"Who to turn to for help","page":16},
  {"section":"15","title":"Guidelines for the quiz","page":17},
  {"section":"16","title":"Vocabulary list","page":18},
  {"section":"17","title":"Quick links","page":19}
]'::jsonb, handbook_pages_checked_at = now()
where handbook_sections is null;

alter table public.quiz_questions
  add column if not exists handbook_section text check (handbook_section is null or handbook_section ~ '^[0-9]+(\.[0-9]+)*$');

-- the sections of the 26 questions as they were added
update public.quiz_questions q set handbook_section = v.sec
from (values (1,'2'),(2,'2'),(3,'3'),(4,'3'),(5,'3'),(6,'3'),(7,'3'),(8,'3.1'),(9,'3.2'),(10,'4'),(11,'5.2'),(12,'8'),
             (13,'8'),(14,'5.2'),(15,'9.2.3'),(16,'9.1'),(17,'4.1'),(18,'11.1'),(19,'11'),(20,'3.3'),(21,'14'),(22,'14'),
             (23,'11'),(24,'12.3'),(25,'11'),(26,'13')) v(pos, sec)
where q.position = v.pos and q.handbook_section is null;

-- page where a section starts; "11.4" falls back to "11" if 11.4 is not in the table
create or replace function public.handbook_page_for(p_section text) returns int
language plpgsql stable security definer set search_path = public as $$
declare s text := trim(coalesce(p_section, '')); pg int; secs jsonb;
begin
  select handbook_sections into secs from public.app_settings;
  while s <> '' loop
    select (e ->> 'page')::int into pg from jsonb_array_elements(coalesce(secs, '[]'::jsonb)) e where e ->> 'section' = s limit 1;
    if pg is not null then return pg; end if;
    if position('.' in s) = 0 then exit; end if;
    s := regexp_replace(s, '\.[^.]*$', '');
  end loop;
  return null;
end $$;
grant execute on function public.handbook_page_for(text) to authenticated;

drop function if exists public.quiz_for_me();
create function public.quiz_for_me()
returns table (id uuid, "position" int, text text, multi boolean, options text[], handbook_section text, handbook_page int)
language sql stable security definer set search_path = public as $$
  select q.id, q.position, q.text, q.multi, q.options, q.handbook_section,
         coalesce(public.handbook_page_for(q.handbook_section), q.handbook_page)
  from public.quiz_questions q
  where public.is_active_user()
  order by q.position, q.text
$$;
grant execute on function public.quiz_for_me() to authenticated;

create or replace function public.quiz_check(p_question uuid, p_chosen int[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare q public.quiz_questions;
begin
  if not public.is_active_user() then raise exception 'Your account is not activated yet'; end if;
  select * into q from public.quiz_questions where id = p_question;
  if q.id is null then raise exception 'Question not found'; end if;
  return jsonb_build_object('correct', public.same_answers(p_chosen, q.correct), 'answer', to_jsonb(q.correct),
                            'explanation', q.explanation, 'section', q.handbook_section,
                            'page', coalesce(public.handbook_page_for(q.handbook_section), q.handbook_page));
end $$;
