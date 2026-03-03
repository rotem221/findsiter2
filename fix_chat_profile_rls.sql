-- Fix RLS policies to allow profile visibility in chats

-- 1. Allow sitters to view parents they have a chat with
create policy "Allow sitters to view parents they have a chat with"
on public.parents
for select
to authenticated
using (
  exists (
    select 1 from public.chats
    where (chats.sitter_id = auth.uid() and chats.parent_id = parents.id)
       or (chats.sitter_id = (select id from public.sitters where auth_user_id = auth.uid()) and chats.parent_id = parents.id)
  )
);

-- 2. Allow parents to view sitters they have a chat with (if not already covered)
create policy "Allow parents to view sitters they have a chat with"
on public.sitters
for select
to authenticated
using (
  exists (
    select 1 from public.chats
    where (chats.parent_id = auth.uid() and chats.sitter_id = sitters.id)
       or (chats.parent_id = (select id from public.parents where auth_user_id = auth.uid()) and chats.sitter_id = sitters.id)
  )
);

-- Note: The auth.uid() check handles both cases where the ID in the chats table 
-- matches the auth.uid() directly (if using UUIDs) or if we need to look up 
-- the user ID from the respective table using auth_user_id. 
-- Adjust as needed based on your exact ID strategy.
