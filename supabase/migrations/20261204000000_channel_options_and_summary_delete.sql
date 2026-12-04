-- 채널 옵션(라이브 포함·별칭)과 요약 삭제 (PLAN §15)
--   - channels.include_live: 켜면 자동 수집에서 라이브 다시보기도 대기열(pending)에 넣는다.
--   - channels.custom_title: 앱에서 지정한 채널 별칭. 원래 이름(title)은 ytsum이 관리한다.
--   - 요약 삭제: 앱이 summaries 행을 지우면 영상은 'skipped'로 바뀌어 자동 수집이 다시 요약하지 않는다.
--     (다시 공유하면 sync가 skipped 영상을 재예약하므로 재요약 가능)

alter table public.channels add column include_live boolean not null default false;
alter table public.channels add column custom_title text
  check (custom_title is null or length(btrim(custom_title)) between 1 and 80);

-- ───────────────────────── 뷰 재생성 ─────────────────────────
drop view public.summary_feed;
drop view public.channel_list;

-- 피드·북마크·상세. uploaded_sort_at: 업로드순 정렬 키 (업로드일이 없으면 요약 시각)
create view public.summary_feed
with (security_invoker = true) as
select
  s.video_id,
  v.youtube_video_id,
  v.title,
  coalesce(c.custom_title, c.title, v.channel_title) as channel_title,
  v.channel_id,
  v.thumbnail_url,
  v.duration_sec,
  v.published_at,
  v.is_live_archive,
  v.description,
  'https://www.youtube.com/watch?v=' || v.youtube_video_id as youtube_url,
  s.tldr,
  s.content_type,
  s.enriched,
  s.is_read,
  s.is_bookmarked,
  s.key_points,
  s.sections,
  s.keywords,
  s.sources,
  s.confidence,
  s.created_at,
  coalesce(v.published_at, s.created_at) as uploaded_sort_at
from public.summaries s
join public.videos v on v.id = s.video_id
left join public.channels c on c.id = v.channel_id;

-- 채널 목록: title은 표시 이름(별칭 우선), original_title은 YouTube 채널명
create view public.channel_list
with (security_invoker = true) as
select
  c.id,
  c.youtube_channel_id,
  coalesce(c.custom_title, c.title) as title,
  c.handle,
  c.thumbnail_url,
  c.is_active,
  c.last_checked_at,
  c.created_at,
  (select count(*) from public.summaries s join public.videos v on v.id = s.video_id
    where v.channel_id = c.id)::int as summary_count,
  c.title as original_title,
  c.custom_title,
  c.include_live,
  (select count(*) from public.summaries s join public.videos v on v.id = s.video_id
    where v.channel_id = c.id and v.is_live_archive)::int as live_summary_count
from public.channels c;

revoke all on public.summary_feed, public.channel_list from anon;
grant select on public.summary_feed, public.channel_list to authenticated;

-- ───────────────────────── 권한 ─────────────────────────
-- 앱이 바꿀 수 있는 채널 컬럼: 활성, 라이브 포함, 별칭
revoke update on public.channels from authenticated, anon;
grant update (is_active, include_live, custom_title) on public.channels to authenticated;

-- 요약 삭제
create policy "owner delete summaries" on public.summaries
  for delete to authenticated using (public.is_app_owner());
grant delete on public.summaries to authenticated;

-- 삭제된 요약의 영상은 skipped로 표시해 자동 수집이 다시 처리하지 않게 한다.
-- 앱(authenticated)은 videos를 수정할 수 없으므로 security definer로 실행한다.
create or replace function public.mark_video_summary_removed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.videos
     set status = 'skipped', error = '사용자가 요약을 삭제함'
   where id = old.video_id;
  return old;
end;
$$;

revoke all on function public.mark_video_summary_removed() from public;

create trigger summaries_mark_removed after delete on public.summaries
  for each row execute function public.mark_video_summary_removed();
