-- DURANT TV V4 operations modules. Run AFTER supabase/schema.sql.
-- Idempotent additions: safe to run again.
create table if not exists public.correction_records (
 id uuid primary key default gen_random_uuid(), article_id uuid not null references public.articles(id) on delete cascade,
 note text not null, status text not null default 'published' check(status in ('review','published')),
 created_by uuid not null references public.profiles(id), created_at timestamptz not null default now()
);
create index if not exists correction_records_article_idx on public.correction_records(article_id,created_at desc);
create table if not exists public.contact_messages (
 id uuid primary key default gen_random_uuid(), name text not null, email text not null,
 subject text not null default '', message text not null, status text not null default 'unread' check(status in ('unread','read','closed')),
 created_at timestamptz not null default now()
);
create index if not exists contact_messages_created_idx on public.contact_messages(created_at desc);
create table if not exists public.analytics_events (
 id bigint generated always as identity primary key, path text not null, event_name text not null default 'page_view',
 referrer_host text, created_at timestamptz not null default now()
);
create index if not exists analytics_events_created_idx on public.analytics_events(created_at desc);
create index if not exists analytics_events_path_idx on public.analytics_events(path,created_at desc);
alter table public.sponsor_campaigns add column if not exists creative_url text;
alter table public.sponsor_campaigns add column if not exists click_url text;
alter table public.sponsor_campaigns add column if not exists alt_text text;
alter table public.sponsor_campaigns add column if not exists disclosure_text text;
alter table public.sponsor_campaigns add column if not exists impressions bigint not null default 0;
alter table public.sponsor_campaigns add column if not exists clicks bigint not null default 0;
alter table public.correction_records enable row level security;
alter table public.contact_messages enable row level security;
alter table public.analytics_events enable row level security;
drop policy if exists "publishers manage schedule" on public.program_schedule;
create policy "publishers manage schedule" on public.program_schedule for all using(public.current_role() in ('managing_editor','admin','super_admin')) with check(public.current_role() in ('managing_editor','admin','super_admin'));
drop policy if exists "editors manage corrections" on public.correction_records;
create policy "editors manage corrections" on public.correction_records for all using(public.current_role() in ('managing_editor','admin','super_admin')) with check(public.current_role() in ('managing_editor','admin','super_admin'));
drop policy if exists "public submit contact messages" on public.contact_messages;
create policy "public submit contact messages" on public.contact_messages for insert with check(length(trim(name)) between 1 and 120 and length(trim(email)) between 5 and 320 and length(trim(message)) between 5 and 10000);
drop policy if exists "admins read contact messages" on public.contact_messages;
create policy "admins read contact messages" on public.contact_messages for select using(public.is_admin());
drop policy if exists "admins update contact messages" on public.contact_messages;
create policy "admins update contact messages" on public.contact_messages for update using(public.is_admin()) with check(public.is_admin());
drop policy if exists "public record page views" on public.analytics_events;
create policy "public record page views" on public.analytics_events for insert with check(length(path) between 1 and 500 and event_name in ('page_view'));
drop policy if exists "admins read analytics" on public.analytics_events;
create policy "admins read analytics" on public.analytics_events for select using(public.is_admin());
drop policy if exists "public read active campaigns" on public.sponsor_campaigns;
create policy "public read active campaigns" on public.sponsor_campaigns for select using(status='active' and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>=now()));
-- Analytics deliberately stores no reader identifiers or raw email addresses.

-- Controlled, aggregate campaign metrics. Public callers can only increment counters.
create or replace function public.record_campaign_event(campaign_id uuid,event_type text)
returns void language plpgsql security definer set search_path=public as $$
begin
 if event_type not in ('impression','click') then raise exception 'Invalid event type'; end if;
 update public.sponsor_campaigns set
   impressions=impressions+case when event_type='impression' then 1 else 0 end,
   clicks=clicks+case when event_type='click' then 1 else 0 end
 where id=campaign_id and status='active'
   and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>=now());
end $$;
revoke all on function public.record_campaign_event(uuid,text) from public;
grant execute on function public.record_campaign_event(uuid,text) to anon,authenticated;

update storage.buckets set file_size_limit=52428800 where id='durant-media';
create or replace function public.broadcast_notification(p_title text,p_body text,p_target_url text default null)
returns integer language plpgsql security definer set search_path=public as $$
declare n integer;
begin
 if not (public.current_role() in ('managing_editor','admin','super_admin')) then raise exception 'Not authorised'; end if;
 if length(trim(coalesce(p_title,''))) not between 1 and 120 or length(trim(coalesce(p_body,''))) not between 1 and 500 then raise exception 'Invalid notification content'; end if;
 insert into public.user_notifications(user_id,title,body,kind,target_url)
 select id,trim(p_title),trim(p_body),'editorial',nullif(p_target_url,'') from public.profiles;
 get diagnostics n = row_count;
 return n;
end $$;
revoke all on function public.broadcast_notification(text,text,text) from public;
grant execute on function public.broadcast_notification(text,text,text) to authenticated;

create table if not exists public.broadcast_settings (
 id integer primary key check(id=1), public_playback_url text, status text not null default 'offline' check(status in ('offline','live','scheduled')),
 updated_by uuid references public.profiles(id), updated_at timestamptz not null default now()
);
alter table public.broadcast_settings enable row level security;
drop policy if exists "public read broadcast settings" on public.broadcast_settings;
create policy "public read broadcast settings" on public.broadcast_settings for select using(true);
drop policy if exists "admins manage broadcast settings" on public.broadcast_settings;
create policy "admins manage broadcast settings" on public.broadcast_settings for all using(public.is_admin()) with check(public.is_admin());
insert into public.broadcast_settings(id,status) values(1,'offline') on conflict(id) do nothing;
drop policy if exists "admins update newsletter status" on public.newsletter_subscribers;
create policy "admins update newsletter status" on public.newsletter_subscribers for update using(public.is_admin()) with check(public.is_admin());
