-- Pictures in the support (dispute) chat, like the normal chat.
-- A message is 'text' (body = the text) or 'image' (body = the picture's
-- path in the images bucket). Old messages become 'text'.

alter table public.dispute_messages
  add column kind text not null default 'text'
    check (kind in ('text', 'image'));

-- One of the three people sends a picture they already uploaded to
-- images/<my id>/dispute/..., while the dispute is open.
create function public.send_dispute_image(p_dispute bigint, p_path text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not in_dispute_chat(p_dispute) then
    raise exception 'not_allowed';
  end if;
  if not exists (select 1 from disputes
                 where disputes.id = p_dispute and disputes.status = 'open') then
    raise exception 'dispute_closed';
  end if;
  if is_blocked(auth.uid()) then
    raise exception 'not_allowed';
  end if;
  -- only a picture in my own dispute folder
  if p_path is null or p_path not like auth.uid()::text || '/dispute/%' then
    raise exception 'bad_image';
  end if;

  insert into dispute_messages (dispute_id, sender, kind, body)
  values (p_dispute, auth.uid(), 'image', p_path);
end $$;

revoke execute on function public.send_dispute_image(bigint, text) from public, anon;
grant execute on function public.send_dispute_image(bigint, text) to authenticated;
