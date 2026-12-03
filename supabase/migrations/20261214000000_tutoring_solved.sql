-- Tutoring board: a post can be marked solved (by its writer or the Head of Education)
alter table public.tutoring_posts add column if not exists solved_at timestamptz;
