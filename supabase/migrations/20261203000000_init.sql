-- YT Summary 초기 스키마
-- 1인 사용 전제: 앱은 단일 계정(authenticated)으로 접근, CLI는 service_role 키로 접근한다.
-- ⚠️ Supabase 대시보드 > Authentication > Sign In / Providers 에서 "Allow new users to sign up"을 꺼서
--    본인 계정 외에는 authenticated 역할을 얻을 수 없게 한다.

create extension if not exists pgcrypto;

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
  keywords       text[] not null default '{}',
  content_type   text,
  sources        jsonb not null default '[]'::jsonb,  -- 보충 단계에서 참고한 링크
  enriched       boolean not null default false,
  confidence     real,
  model          text,
  processing_sec integer,
  is_read        boolean not null default false,
  is_bookmarked  boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index summaries_created_idx on public.summaries (created_at desc);
create index summaries_bookmarked_idx on public.summaries (is_bookmarked) where is_bookmarked;

-- ───────────────────────── iOS 공유 대기열 ─────────────────────────
-- YouTube 앱 공유 → Share Extension → Edge Function(intake)이 여기에 넣고, `ytsum sync`가 배치로 처리한다.
create table public.share_requests (
  id               uuid primary key default gen_random_uuid(),
  kind             text not null check (kind in ('summarize', 'subscribe')),
  url              text not null,
  youtube_video_id text,                    -- 파싱된 영상 ID (채널 URL 공유 시 null)
  title            text,                    -- 공유 시점 미리보기 (앱 대기열 표시용)
  thumbnail_url    text,
  status           text not null default 'pending'
                   check (status in ('pending', 'processing', 'done', 'failed')),
  video_id         uuid references public.videos(id) on delete set null, -- 처리 후 연결된 영상
  error            text,
  created_at       timestamptz not null default now(),
  handled_at       timestamptz
);

create index share_requests_pending_idx on public.share_requests (created_at) where status = 'pending';
-- 같은 영상을 여러 번 공유해도 대기 중인 요약 예약은 하나만 유지
create unique index share_requests_pending_video_uniq
  on public.share_requests (youtube_video_id)
  where status in ('pending', 'processing') and kind = 'summarize';

-- ───────────────────────── updated_at 자동 갱신 ─────────────────────────
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger videos_touch before update on public.videos
  for each row execute function public.touch_updated_at();
create trigger summaries_touch before update on public.summaries
  for each row execute function public.touch_updated_at();

-- ───────────────────────── RLS ─────────────────────────
-- service_role(CLI)은 RLS를 우회한다. 앱(authenticated)에는 필요한 권한만 연다.
alter table public.channels       enable row level security;
alter table public.videos         enable row level security;
alter table public.transcripts    enable row level security;
alter table public.summaries      enable row level security;
alter table public.share_requests enable row level security;

-- 읽기: 앱에서 피드·상세·채널·대기열 조회
create policy "app read channels"       on public.channels       for select to authenticated using (true);
create policy "app read videos"         on public.videos         for select to authenticated using (true);
create policy "app read summaries"      on public.summaries      for select to authenticated using (true);
create policy "app read share_requests" on public.share_requests for select to authenticated using (true);
-- 자막 원문은 앱에서 쓰지 않으므로 정책 없음 (service_role 전용)

-- 쓰기: 읽음/북마크 토글, 채널 활성 토글·삭제
create policy "app update summaries" on public.summaries for update to authenticated using (true) with check (true);
create policy "app update channels"  on public.channels  for update to authenticated using (true) with check (true);
create policy "app delete channels"  on public.channels  for delete to authenticated using (true);
-- 대기열: 아직 처리 전인 예약만 취소(삭제) 가능
create policy "app cancel share_requests" on public.share_requests
  for delete to authenticated using (status = 'pending');
