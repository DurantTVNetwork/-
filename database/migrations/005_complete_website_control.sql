-- DURANT TV V6: centrally managed homepage, navigation and page content.
-- Run after 001/base schema and migrations 002, 003, 004 in that order.
create table if not exists public.homepage_sections (
 id uuid primary key default gen_random_uuid(),
 section_key text not null unique,
 title text not null,
 section_type text not null default 'stories' check(section_type in ('stories','videos','programmes','breaking')),
 article_ids uuid[] not null default '{}',
 enabled boolean not null default true,
 sort_order integer not null default 100,
 settings jsonb not null default '{}'::jsonb,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now()
);
create index if not exists homepage_sections_order_idx on public.homepage_sections(enabled,sort_order);

create table if not exists public.navigation_items (
 id uuid primary key default gen_random_uuid(),
 label text not null check(length(trim(label)) between 1 and 80),
 destination text not null check(length(trim(destination)) between 1 and 500),
 parent_id uuid references public.navigation_items(id) on delete cascade,
 enabled boolean not null default true,
 sort_order integer not null default 100,
 open_new_tab boolean not null default false,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now()
);
create index if not exists navigation_items_order_idx on public.navigation_items(enabled,sort_order);

create table if not exists public.managed_pages (
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(trim(title)) between 1 and 180),
 slug text not null unique check(slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'),
 description text not null default '',
 content text not null default '',
 seo_title text not null default '',
 seo_description text not null default '',
 status text not null default 'draft' check(status in ('draft','published')),
 visibility text not null default 'public' check(visibility in ('public','unlisted')),
 updated_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists managed_pages_status_idx on public.managed_pages(status,slug);

alter table public.homepage_sections enable row level security;
alter table public.navigation_items enable row level security;
alter table public.managed_pages enable row level security;

drop policy if exists "public read enabled homepage sections" on public.homepage_sections;
create policy "public read enabled homepage sections" on public.homepage_sections for select using(enabled or public.has_publish_access());
drop policy if exists "publishers manage homepage sections" on public.homepage_sections;
create policy "publishers manage homepage sections" on public.homepage_sections for all using(public.has_publish_access()) with check(public.has_publish_access());

drop policy if exists "public read enabled navigation" on public.navigation_items;
create policy "public read enabled navigation" on public.navigation_items for select using(enabled or public.has_publish_access());
drop policy if exists "publishers manage navigation" on public.navigation_items;
create policy "publishers manage navigation" on public.navigation_items for all using(public.has_publish_access()) with check(public.has_publish_access());

drop policy if exists "public read published managed pages" on public.managed_pages;
create policy "public read published managed pages" on public.managed_pages for select using((status='published' and visibility='public') or public.has_publish_access());
drop policy if exists "publishers manage managed pages" on public.managed_pages;
create policy "publishers manage managed pages" on public.managed_pages for all using(public.has_publish_access()) with check(public.has_publish_access());

-- Seed navigation only when no centrally managed navigation exists.
insert into public.navigation_items(label,destination,sort_order)
select x.label,x.destination,x.sort_order from (values
 ('Home','index.html',10),('News','news.html',20),('Africa','africa.html',30),('Nigeria','nigeria.html',40),('World','world.html',50),('Sport','sport.html',60),('Business','business.html',70),('Technology','technology.html',80),('Entertainment','entertainment.html',90),('Gaming','gaming.html',100),('Video','video.html',110),('Audio & Podcasts','audio.html',120),('Watch Live','live.html',130),('TV Schedule','schedule.html',140),('Search','search.html',150),('About','about.html',160),('Contact','contact.html',170)
) as x(label,destination,sort_order)
where not exists(select 1 from public.navigation_items);

insert into public.homepage_sections(section_key,title,section_type,sort_order,enabled)
values ('latest-news','Latest headlines','stories',10,true),('featured-stories','Featured stories','stories',20,true),('featured-video','Featured videos','videos',30,false),('programme-schedule','Upcoming programmes','programmes',40,false)
on conflict(section_key) do nothing;

-- Public settings remain public-readable; only publisher roles can update them through RLS.
-- Audit records are generated by the admin client after successful mutations.

-- Extend accepted media formats; 50 MB bucket cap remains in force.
update storage.buckets set allowed_mime_types=array['image/jpeg','image/png','image/webp','image/avif','audio/mpeg','audio/mp4','audio/ogg','audio/wav','audio/webm','video/mp4','video/webm'] where id='durant-media';

-- Additional editorial metadata for reusable media library records.
alter table public.media_assets add column if not exists caption text;
alter table public.media_assets add column if not exists file_size_bytes bigint;
alter table public.media_assets add column if not exists original_filename text;


-- First-party article engagement aggregates for popular/trending ordering.
create table if not exists public.article_metrics (
 article_id uuid primary key references public.articles(id) on delete cascade,
 view_count bigint not null default 0,
 last_viewed_at timestamptz,
 updated_at timestamptz not null default now()
);
alter table public.article_metrics enable row level security;
drop policy if exists "public read article metrics" on public.article_metrics;
create policy "public read article metrics" on public.article_metrics for select using(true);
create or replace function public.record_article_view(p_article_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.articles where id=p_article_id and status='published' and published_at<=now()) then return; end if;
 insert into public.article_metrics(article_id,view_count,last_viewed_at,updated_at)
 values(p_article_id,1,now(),now())
 on conflict(article_id) do update set view_count=article_metrics.view_count+1,last_viewed_at=now(),updated_at=now();
end $$;
revoke all on function public.record_article_view(uuid) from public;
grant execute on function public.record_article_view(uuid) to anon,authenticated;

-- Manual ordering for approved breaking headlines.
alter table public.articles add column if not exists breaking_order integer not null default 100;
create index if not exists articles_breaking_order_idx on public.articles(is_breaking,breaking_order,published_at desc) where status='published';
