-- YT Summary 로컬 스키마 (SQLite)
-- 나중에 Postgres로 옮기기 쉽도록:
--   ID는 UUID 문자열(TEXT), 시각은 ISO 8601 UTC 문자열(TEXT), JSON은 TEXT로 저장한다.
-- 모든 구문은 멱등(IF NOT EXISTS)이라 연결할 때마다 적용해도 안전하다.

PRAGMA foreign_keys = ON;

-- ───────────────────────── 채널 ─────────────────────────
CREATE TABLE IF NOT EXISTS channels (
  id                 TEXT PRIMARY KEY,
  youtube_channel_id TEXT NOT NULL UNIQUE,
  title              TEXT NOT NULL,
  handle             TEXT,
  thumbnail_url      TEXT,
  is_active          INTEGER NOT NULL DEFAULT 1,
  last_checked_at    TEXT,
  created_at         TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ───────────────────────── 영상 ─────────────────────────
CREATE TABLE IF NOT EXISTS videos (
  id               TEXT PRIMARY KEY,
  channel_id       TEXT REFERENCES channels(id) ON DELETE SET NULL, -- 직접 지정한 영상은 채널 미등록일 수 있음
  youtube_video_id TEXT NOT NULL UNIQUE,
  title            TEXT NOT NULL,
  channel_title    TEXT, -- 영상 메타데이터의 채널명 (구독 채널이 아니면 channels.title이 없으므로 보관)
  description      TEXT,
  published_at     TEXT,
  duration_sec     INTEGER,
  thumbnail_url    TEXT,
  is_live_archive  INTEGER NOT NULL DEFAULT 0,
  status           TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'fetching_transcript', 'summarizing', 'enriching',
                                     'done', 'skipped', 'failed')),
  error            TEXT,
  source           TEXT NOT NULL CHECK (source IN ('rss', 'share', 'cli')),
  created_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS videos_status_idx ON videos (status);
CREATE INDEX IF NOT EXISTS videos_channel_published_idx ON videos (channel_id, published_at DESC);

-- ───────────────────────── 자막 ─────────────────────────
CREATE TABLE IF NOT EXISTS transcripts (
  video_id   TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
  language   TEXT,
  method     TEXT NOT NULL CHECK (method IN ('caption_manual', 'caption_auto', 'aside')),
  text       TEXT NOT NULL,
  char_count INTEGER NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ───────────────────────── 요약 ─────────────────────────
CREATE TABLE IF NOT EXISTS summaries (
  video_id       TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
  tldr           TEXT NOT NULL,
  key_points     TEXT NOT NULL DEFAULT '[]',  -- JSON 배열
  sections       TEXT NOT NULL DEFAULT '[]',  -- JSON: [{title, body, enriched}]
  keywords       TEXT NOT NULL DEFAULT '[]',  -- JSON 배열
  content_type   TEXT,
  sources        TEXT NOT NULL DEFAULT '[]',  -- JSON: 보충 단계에서 참고한 링크
  enriched       INTEGER NOT NULL DEFAULT 0,
  confidence     REAL,
  model          TEXT,
  processing_sec INTEGER,
  is_read        INTEGER NOT NULL DEFAULT 0,
  is_bookmarked  INTEGER NOT NULL DEFAULT 0,
  created_at     TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at     TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS summaries_created_idx ON summaries (created_at DESC);
CREATE INDEX IF NOT EXISTS summaries_bookmarked_idx ON summaries (is_bookmarked) WHERE is_bookmarked = 1;

-- ───────────────────────── 예약 대기열 ─────────────────────────
-- Share Extension → `ytsum serve`(POST /queue) 또는 `ytsum add`가 넣고, `ytsum sync`가 배치로 처리한다.
CREATE TABLE IF NOT EXISTS share_requests (
  id               TEXT PRIMARY KEY,
  kind             TEXT NOT NULL CHECK (kind IN ('summarize', 'subscribe')),
  url              TEXT NOT NULL,
  youtube_video_id TEXT,                    -- 파싱된 영상 ID (채널 URL이면 NULL)
  title            TEXT,                    -- 등록 시점 미리보기 (앱 대기열 표시용)
  thumbnail_url    TEXT,
  status           TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'processing', 'done', 'failed')),
  video_id         TEXT REFERENCES videos(id) ON DELETE SET NULL, -- 처리 후 연결된 영상
  error            TEXT,
  created_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  handled_at       TEXT
);

CREATE INDEX IF NOT EXISTS share_requests_pending_idx ON share_requests (created_at) WHERE status = 'pending';
-- 같은 영상의 대기 중 요약 예약은 하나만 유지
CREATE UNIQUE INDEX IF NOT EXISTS share_requests_pending_video_uniq
  ON share_requests (youtube_video_id)
  WHERE status IN ('pending', 'processing') AND kind = 'summarize';

-- ───────────────────────── updated_at 자동 갱신 ─────────────────────────
CREATE TRIGGER IF NOT EXISTS videos_touch AFTER UPDATE ON videos
  FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
  BEGIN
    UPDATE videos SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
  END;

CREATE TRIGGER IF NOT EXISTS summaries_touch AFTER UPDATE ON summaries
  FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
  BEGIN
    UPDATE summaries SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE video_id = NEW.video_id;
  END;
