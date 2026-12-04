-- Fix: saving a new survey failed with "new row violates row-level security policy".
-- The app inserts and reads the new id back in one step; the read rule looked the survey up
-- in the table, where the new row is not visible yet. Check the row's own author instead.
drop policy if exists sv_read on public.surveys;
drop policy if exists sv_upd on public.surveys;
drop policy if exists sv_del on public.surveys;
create policy sv_read on public.surveys for select to authenticated
  using (author_id = auth.uid() or public.is_officer());
create policy sv_upd on public.surveys for update to authenticated
  using (author_id = auth.uid() or public.is_officer())
  with check (author_id = auth.uid() or public.is_officer());
create policy sv_del on public.surveys for delete to authenticated
  using (author_id = auth.uid() or public.is_officer());
