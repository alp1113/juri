# Moderation

Human review is part of operating Jüri, not a feature that finishes when the
queue ships. The queue hides reported content and records who did it; it does
not decide what is allowed.

## Who moderates

Alp Malkoç reviews reports initially. Another named moderator can be added later
without a client release: membership lives in the database, never in the app.

## Assigning a moderator

The `moderators` table is not writable by `anon` or `authenticated`. Insert rows
as the database owner in the Supabase SQL editor:

```sql
insert into public.moderators(user_id)
select id from public.profiles where username = 'your-username';
```

Remove with `delete from public.moderators where user_id = '...';`.

Until a row exists, Profile does not show Moderasyon, and `moderation_queue` /
`resolve_report` refuse the caller.

## Operating the queue

1. Sign in on the assigned account.
2. Open Profil → Moderasyon.
3. Each open report shows the author, the body, and the reporter's reason.
4. **İçeriği gizle** sets `hidden` on that take or reply and writes a
   `moderation_actions` row (`hide`). Hidden content leaves guest and member
   reads, and activity about it disappears.
5. **İhlal yok · kapat** leaves the content visible and writes `dismiss`.

Both actions are irreversible from the client. Reversing a hide is a database
edit, not a button.

## What the client is allowed to do

Supporters can report a take, a reply, a match verdict, or a match reply.
Duplicates from the same reporter are ignored. Guests can browse public
opinions; they cannot read reports, activity, or blocks.

Apply `supabase/migrations/20260908230000_community_experience.sql` to the live
project before the queue, guest reads, activity inbox, or community polls will
work against production.
