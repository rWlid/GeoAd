-- Support chat inside a dispute (محادثة الدعم): the admin, the order's
-- customer and the store owner write to each other in one thread per
-- dispute. Like messages, the app can only READ this table; writing goes
-- through send_dispute_message(), which checks who you are and that the
-- dispute is still open. After it is closed, the thread stays readable.

-- 1. Table -------------------------------------------------------------------

create table public.dispute_messages (
  id bigint generated always as identity primary key,
  dispute_id bigint not null references public.disputes(id) on delete cascade,
  sender uuid not null references public.profiles(id) on delete cascade,
  body text not null
    check (char_length(body) between 1 and 500 and body = trim(body)),
  created_at timestamptz not null default now()
);

create index on public.dispute_messages (dispute_id, created_at);

-- 2. Who can read (no insert/update/delete policies) ------------------------

-- Am I one of the three people in this dispute: the admin, the order's
-- customer, or the owner of the order's branch? Used by the policy and
-- the function below, so the rule is written once.
create function public.in_dispute_chat(p_dispute bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select is_admin() or exists (
    select 1 from disputes, orders, locations
    where disputes.id = p_dispute
      and orders.id = disputes.order_id
      and locations.id = orders.location_id
      and (orders.customer = auth.uid() or locations.owner = auth.uid()));
$$;

alter table public.dispute_messages enable row level security;

create policy "the three people read the dispute chat"
on public.dispute_messages for select to authenticated
using (in_dispute_chat(dispute_messages.dispute_id));

-- 3. Function ----------------------------------------------------------------

-- One of the three: sends one message while the dispute is open.
create function public.send_dispute_message(p_dispute bigint, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare
  clean_body text := coalesce(trim(p_body), '');
begin
  -- only the admin, the order's customer and the store owner
  if not in_dispute_chat(p_dispute) then
    raise exception 'not_allowed';
  end if;
  -- only while the dispute is open (after, the thread is read only)
  if not exists (select 1 from disputes
                 where disputes.id = p_dispute and disputes.status = 'open') then
    raise exception 'dispute_closed';
  end if;
  -- not empty (the table refuses more than 500 characters)
  if clean_body = '' then
    raise exception 'empty_message';
  end if;
  -- a blocked account can't write
  if is_blocked(auth.uid()) then raise exception 'not_allowed'; end if;

  insert into dispute_messages (dispute_id, sender, body)
  values (p_dispute, auth.uid(), clean_body);
end $$;

-- 4. Who can call what -----------------------------------------------------
-- (in_dispute_chat is needed by the policy, so signed-in users get it too.)
revoke execute on function
  public.in_dispute_chat(bigint),
  public.send_dispute_message(bigint, text)
from public, anon;
grant execute on function
  public.in_dispute_chat(bigint),
  public.send_dispute_message(bigint, text)
to authenticated;
