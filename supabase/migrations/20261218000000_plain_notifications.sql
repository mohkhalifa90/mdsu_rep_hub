-- Posts can now have simple formatting marks (**bold**, *italic*, # title, - list, [text](link)).
-- Notifications and push messages show plain text, so the marks are taken out there.
create or replace function public.md_plain(s text) returns text
language sql immutable as $$
  select regexp_replace(
           regexp_replace(
             regexp_replace(
               replace(
                 regexp_replace(coalesce(s, ''), '\[([^]\n]+)\]\(([^)[:space:]]+)\)', '\1', 'g'),
               '**', ''),
             '(^|\n)#{1,3}[[:space:]]+', '\1', 'g'),
           '(^|\n)[[:space:]]*[-*][[:space:]]+', '\1• ', 'g'),
         '(^|[^[:alnum:]_*])\*([^[:space:]*][^*\n]*?)\*', '\1\2', 'g')
$$;

create or replace function public.notification_plain() returns trigger
language plpgsql as $$
begin
  new.body := public.md_plain(new.body);
  return new;
end $$;

drop trigger if exists notification_plain on public.notifications;
create trigger notification_plain before insert on public.notifications
  for each row execute function public.notification_plain();
