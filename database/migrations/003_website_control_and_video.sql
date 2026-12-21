-- DURANT TV V5: website controls and editorial video support
alter table public.articles add column if not exists video_url text;
create table if not exists public.site_settings (
  setting_key text primary key, setting_value jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users(id), updated_at timestamptz not null default now()
);
alter table public.site_settings enable row level security;
drop policy if exists "public read website settings" on public.site_settings;
create policy "public read website settings" on public.site_settings for select using (true);
drop policy if exists "publishers manage website settings" on public.site_settings;
create policy "publishers manage website settings" on public.site_settings for all using (public.has_publish_access()) with check (public.has_publish_access());
insert into public.site_settings(setting_key,setting_value) values ('global', jsonb_build_object('site_name','DURANT TV','tagline','YOUR WORLD. YOUR ENTERTAINMENT.','brand_color','#000C6D','announcement_enabled',false)) on conflict (setting_key) do nothing;
