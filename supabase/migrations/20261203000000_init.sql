-- YT Summary 초기 스키마 (Phase C, PLAN §14.3)
-- 1인 사용 전제:
--   - 앱은 Supabase Auth 단일 계정(authenticated)으로 접근하며, app_owner에 등록된 사용자만 데이터에 접근한다.
--   - Mac의 ytsum CLI는 postgres 역할로 직접 연결해 RLS를 우회한다.
--   - 공유 확장의 예약 등록은 Edge Function `intake`가 service_role로 처리한다.
-- 신규 가입은 프로젝트 설정(disable_signup)으로 막는다.

create extension if not exists pgcrypto;

-- ───────────────────────── 소유자 ─────────────────────────
-- 가입 차단이 풀려도 등록된 소유자만 데이터에 접근하도록 하는 이중 장치
create table public.app_owner (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- RLS 정책에서 쓰는 소유자 판정 (security definer: app_owner 자체의 RLS와 무관하게 판정)
create or replace function public.is_app_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.app_owner where user_id = auth.uid());
$$;

revoke all on function public.is_app_owner() from public;
grant execute on function public.is_app_owner() to authenticated;

-- ───────────────────────── 채널 ─────────────────────────
create table public.channels (
  id                 uuid primary key default gen_random_uuid(),
  youtube_channel_id text not null unique,
  title              text not null,
  handle             text,
  thumbnail_url      text,
  is_active          boolean not null default true,
  last_checked_at    timestamptz,
  created_at         timestamptz not null default now()
);

-- ───────────────────────── 영상 ─────────────────────────
create table public.videos (
  id               uuid primary key default gen_random_uuid(),
  channel_id       uuid references public.channels(id) on delete set null, -- 직접 지정한 영상은 채널 미등록일 수 있음
  youtube_video_id text not null unique,
  title            text not null,
  channel_title    text, -- 영상 메타데이터의 채널명 (구독 채널이 아닌 영상의 채널명 표시용)
  description      text,
  published_at     timestamptz,
  duration_sec     integer,
  thumbnail_url    text,
  is_live_archive  boolean not null default false,
  status           text not null default 'pending'
                   check (status in ('pending', 'fetching_transcript', 'summarizing', 'enriching', 'done', 'skipped', 'failed')),
  error            text,
  source           text not null check (source in ('rss', 'share', 'cli')),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index videos_status_idx on public.videos (status);
create index videos_channel_published_idx on public.videos (channel_id, published_at desc);

-- ───────────────────────── 자막 ─────────────────────────
create table public.transcripts (
  video_id   uuid primary key references public.videos(id) on delete cascade,
  language   text,
  method     text not null check (method in ('caption_manual', 'caption_auto', 'aside')),
  text       text not null,
  char_count integer not null,
  created_at timestamptz not null default now()
);

-- ───────────────────────── 요약 ─────────────────────────
create table public.summaries (
  video_id       uuid primary key references public.videos(id) on delete cascade,
  tldr           text not null,
  key_points     jsonb not null default '[]'::jsonb,
  sections       jsonb not null default '[]'::jsonb,  -- [{title, body, enriched}]
  keywords       jsonb not null default '[]'::jsonb,
  content_type   text,
  sources        jsonb not null default '[]'::jsonb,  -- 보충 단계에서 참고한 링크 [{title, url}]
  enriched       boolean not null default false,
  confidence     real,
  model          text,
  processing_sec integer,
  is_read        boolean not null default false,
  is_bookmarked  boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index summaries_created_idx on public.summaries (created_at desc, video_id desc);
create index summaries_bookmarked_idx on public.summaries (is_bookmarked) where is_bookmarked;

-- ───────────────────────── 예약 대기열 ─────────────────────────
-- 공유 확장·앱 → Edge Function `intake`가 넣고, Mac의 `ytsum sync`가 배치로 처리한다.
create table public.share_requests (
  id               uuid primary key default gen_random_uuid(),
  kind             text not null check (kind in ('summarize', 'subscribe')),
  url              text not null,
  youtube_video_id text,                    -- 파싱된 영상 ID (채널 URL이면 null)
  title            text,                    -- 등록 시점 미리보기 (앱 대기열 표시용)
  thumbnail_url    text,
  status           text not null default 'pending'
                   check (status in ('pending', 'processing', 'done', 'failed')),
  video_id         uuid references public.videos(id) on delete set null, -- 처리 후 연결된 영상
  error            text,
  created_at       timestamptz not null default now(),
  handled_at       timestamptz
);

create index share_requests_pending_idx on public.share_requests (created_at) where status = 'pending';
-- 같은 영상의 대기 중 요약 예약은 하나만 유지
create unique index share_requests_pending_video_uniq
  on public.share_requests (youtube_video_id)
  where status in ('pending', 'processing') and kind = 'summarize';

-- ───────────────────────── updated_at 자동 갱신 ─────────────────────────
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger videos_touch before update on public.videos
  for each row execute function public.touch_updated_at();
create trigger summaries_touch before update on public.summaries
  for each row execute function public.touch_updated_at();

-- ───────────────────────── 앱 조회용 뷰 ─────────────────────────
-- security_invoker: 호출자(앱 사용자)의 권한·RLS로 하부 테이블을 읽는다.

-- 피드·북마크·상세 (docs/api.md의 SummaryListItem + SummaryDetail 필드)
create view public.summary_feed
with (security_invoker = true) as
select
  s.video_id,
  v.youtube_video_id,
  v.title,
  coalesce(c.title, v.channel_title) as channel_title,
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
  s.created_at
from public.summaries s
join public.videos v on v.id = s.video_id
left join public.channels c on c.id = v.channel_id;

-- 채널 목록 (요약 개수 포함)
create view public.channel_list
with (security_invoker = true) as
select
  c.id,
  c.youtube_channel_id,
  c.title,
  c.handle,
  c.thumbnail_url,
  c.is_active,
  c.last_checked_at,
  c.created_at,
  (select count(*) from public.summaries s join public.videos v on v.id = s.video_id
    where v.channel_id = c.id)::int as summary_count
from public.channels c;

-- ───────────────────────── RLS ─────────────────────────
alter table public.app_owner      enable row level security;
alter table public.channels       enable row level security;
alter table public.videos         enable row level security;
alter table public.transcripts    enable row level security;
alter table public.summaries      enable row level security;
alter table public.share_requests enable row level security;

-- 소유자 본인 행만 확인 가능 (등록은 CLI/관리자만)
create policy "owner read self" on public.app_owner
  for select to authenticated using (user_id = auth.uid());

-- 읽기: 피드·상세·채널·대기열
create policy "owner read channels"       on public.channels       for select to authenticated using (public.is_app_owner());
create policy "owner read videos"         on public.videos         for select to authenticated using (public.is_app_owner());
create policy "owner read summaries"      on public.summaries      for select to authenticated using (public.is_app_owner());
create policy "owner read share_requests" on public.share_requests for select to authenticated using (public.is_app_owner());
-- 자막 원문은 앱에서 쓰지 않으므로 정책 없음 (CLI 전용)

-- 쓰기: 읽음/북마크 토글, 채널 활성 토글·삭제
create policy "owner update summaries" on public.summaries
  for update to authenticated using (public.is_app_owner()) with check (public.is_app_owner());
create policy "owner update channels" on public.channels
  for update to authenticated using (public.is_app_owner()) with check (public.is_app_owner());
create policy "owner delete channels" on public.channels
  for delete to authenticated using (public.is_app_owner());
-- 대기열: 아직 처리 전인 예약만 취소(삭제) 가능. 추가는 intake 함수(service_role)만.
create policy "owner cancel share_requests" on public.share_requests
  for delete to authenticated using (public.is_app_owner() and status = 'pending');

-- 앱은 읽음·북마크 외 요약 필드를 바꿀 수 없다 (컬럼 단위 권한)
revoke update on public.summaries from authenticated, anon;
grant update (is_read, is_bookmarked) on public.summaries to authenticated;
revoke update on public.channels from authenticated, anon;
grant update (is_active) on public.channels to authenticated;

-- 익명(anon)은 아무것도 못 한다
revoke all on public.app_owner, public.channels, public.videos, public.transcripts,
              public.summaries, public.share_requests, public.summary_feed, public.channel_list
  from anon;
