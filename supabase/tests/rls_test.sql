-- RLS 동작 확인 (로컬 스텁 환경). 실패하면 예외로 중단된다.
\set ON_ERROR_STOP 1
insert into auth.users values ('00000000-0000-0000-0000-00000000000a', 'owner@test'), ('00000000-0000-0000-0000-00000000000b', 'other@test');
insert into public.app_owner (user_id) values ('00000000-0000-0000-0000-00000000000a');
insert into public.channels (id, youtube_channel_id, title) values ('10000000-0000-0000-0000-000000000001', 'UCx', '채널');
insert into public.videos (id, channel_id, youtube_video_id, title, channel_title, source, status)
  values ('20000000-0000-0000-0000-000000000001', null, 'vid1', '영상', '메타채널', 'share', 'done'),
         ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 'vid2', '영상2', null, 'rss', 'done');
insert into public.summaries (video_id, tldr, keywords) values ('20000000-0000-0000-0000-000000000001', '요약', '["a"]'), ('20000000-0000-0000-0000-000000000002', '요약2', '[]');
insert into public.share_requests (kind, url, status) values ('summarize', 'https://youtu.be/x', 'pending'), ('summarize', 'https://youtu.be/y', 'done');

create or replace function pg_temp.check(cond boolean, msg text) returns void language plpgsql as
$$ begin if not cond then raise exception 'FAIL: %', msg; end if; raise notice 'ok: %', msg; end $$;

-- 소유자
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select pg_temp.check((select count(*) from public.summary_feed) = 2, '소유자는 피드 2건');
select pg_temp.check((select channel_title from public.summary_feed where youtube_video_id='vid1') = '메타채널', '비구독 영상은 메타 채널명');
select pg_temp.check((select channel_title from public.summary_feed where youtube_video_id='vid2') = '채널', '구독 영상은 채널명');
select pg_temp.check((select summary_count from public.channel_list) = 1, '채널 요약 수 1');
update public.summaries set is_bookmarked = true where video_id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check((select is_bookmarked from public.summary_feed where youtube_video_id='vid1'), '북마크 수정 가능');
delete from public.share_requests;  -- pending만 삭제되어야 함
select pg_temp.check((select count(*) from public.share_requests) = 1, 'pending만 취소됨');
select pg_temp.check((select count(*) from public.transcripts) = 0, '자막 조회 0 (정책 없음)');
reset role;

-- 소유자도 tldr 수정 불가
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  begin update public.summaries set tldr = 'x'; raise exception 'FAIL: tldr 수정이 허용됨';
  exception when insufficient_privilege then raise notice 'ok: tldr 수정 거부'; end;
  begin insert into public.share_requests (kind, url) values ('summarize', 'u'); raise exception 'FAIL: 앱 insert 허용됨';
  exception when insufficient_privilege then raise notice 'ok: 앱 대기열 insert 거부'; end;
end $$;
reset role;

-- 소유자가 아닌 로그인 사용자
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select pg_temp.check((select count(*) from public.summary_feed) = 0, '비소유자 피드 0');
select pg_temp.check((select count(*) from public.channel_list) = 0, '비소유자 채널 0');
update public.summaries set is_read = true;
reset role;
select pg_temp.check((select count(*) from public.summaries where is_read) = 0, '비소유자 수정 무효');

-- 익명
set role anon;
do $$ begin
  begin perform 1 from public.summary_feed; raise exception 'FAIL: anon 조회 허용됨';
  exception when insufficient_privilege then raise notice 'ok: anon 조회 거부'; end;
end $$;
reset role;

-- ───────── 채널 옵션·요약 삭제 (20261204 마이그레이션) ─────────
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
update public.channels set custom_title = '내 별칭', include_live = true where id = '10000000-0000-0000-0000-000000000001';
select pg_temp.check((select title from public.channel_list) = '내 별칭', '채널 목록은 별칭 우선');
select pg_temp.check((select original_title from public.channel_list) = '채널', '원래 채널명 유지');
select pg_temp.check((select include_live from public.channel_list), '라이브 포함 토글 저장');
select pg_temp.check((select channel_title from public.summary_feed where youtube_video_id='vid2') = '내 별칭', '피드 채널명도 별칭');
select pg_temp.check((select uploaded_sort_at is not null from public.summary_feed where youtube_video_id='vid1'), '업로드 정렬 키는 항상 값 있음');
do $$ begin
  begin update public.channels set title = 'x'; raise exception 'FAIL: 원래 채널명 수정 허용됨';
  exception when insufficient_privilege then raise notice 'ok: 원래 채널명 수정 거부'; end;
  begin update public.channels set custom_title = '   '; raise exception 'FAIL: 빈 별칭 허용됨';
  exception when check_violation then raise notice 'ok: 빈 별칭 거부'; end;
end $$;
delete from public.summaries where video_id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check((select count(*) from public.summary_feed) = 1, '소유자 요약 삭제');
reset role;
select pg_temp.check((select status from public.videos where youtube_video_id='vid1') = 'skipped', '삭제된 요약의 영상은 skipped');

-- 비소유자는 삭제 불가
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
delete from public.summaries;
update public.channels set custom_title = '해킹';
reset role;
select pg_temp.check((select count(*) from public.summaries) = 1, '비소유자 삭제 무효');
select pg_temp.check((select custom_title from public.channels) = '내 별칭', '비소유자 별칭 수정 무효');
