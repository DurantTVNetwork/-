-- DURANT TV V5.3: editor-controlled breaking-news ticker. Apply after migrations 002 and 003.
alter table public.articles add column if not exists is_breaking boolean not null default false;
create index if not exists articles_breaking_published_idx on public.articles (published_at desc) where status = 'published' and is_breaking = true;
-- Only publisher roles may set breaking status through the existing article RLS policies.
