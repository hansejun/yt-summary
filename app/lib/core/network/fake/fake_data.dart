/// FakeDataSource용 샘플 데이터 (docs/api.md JSON 형태 그대로).
library;

/// 샘플 데이터 생성 기준 시각.
DateTime _base = DateTime.now();

String _iso(DateTime t) => t.toUtc().toIso8601String();

String _thumb(String ytId) => 'https://i.ytimg.com/vi/$ytId/hqdefault.jpg';

Map<String, dynamic> _summary({
  required int n,
  required String ytId,
  required String title,
  required String channelId,
  required String channelTitle,
  required int durationSec,
  required String tldr,
  required Duration age,

  /// 업로드 시점 (기본: 요약 3시간 전). 업로드순 정렬 시연용.
  Duration? uploadedAge,
  String contentType = 'talk',
  bool live = false,
  bool enriched = false,
  bool read = false,
  bool bookmarked = false,
  List<String> keyPoints = const [],
  List<Map<String, dynamic>> sections = const [],
  List<String> keywords = const [],
  List<Map<String, String>> sources = const [],
  double confidence = 0.85,
}) {
  final created = _base.subtract(age);
  return {
    'video_id': '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}',
    'youtube_video_id': ytId,
    'title': title,
    'channel_id': channelId, // 계약 외 내부 필드 (채널 필터용)
    'channel_title': channelTitle,
    'thumbnail_url': _thumb(ytId),
    'duration_sec': durationSec,
    'published_at': _iso(uploadedAge != null
        ? _base.subtract(uploadedAge)
        : created.subtract(const Duration(hours: 3))),
    'is_live_archive': live,
    'tldr': tldr,
    'content_type': contentType,
    'enriched': enriched,
    'is_read': read,
    'is_bookmarked': bookmarked,
    'created_at': _iso(created),
    'key_points': keyPoints,
    'sections': sections,
    'keywords': keywords,
    'sources': sources,
    'confidence': confidence,
    'description': '$title\n\n영상 설명란 원문 예시입니다.',
    'youtube_url': 'https://www.youtube.com/watch?v=$ytId',
  };
}

Map<String, dynamic> _sec(String title, String body, {bool enriched = false}) =>
    {'title': title, 'body': body, 'enriched': enriched};

const chIdTech = 'c0000000-0000-4000-8000-000000000001';
const chIdDev = 'c0000000-0000-4000-8000-000000000002';
const chIdEco = 'c0000000-0000-4000-8000-000000000003';

List<Map<String, dynamic>> buildFakeChannels(DateTime now) => [
      {
        'id': chIdTech,
        'youtube_channel_id': 'UC8butISFwT-Wl7EV0hUK0BQ',
        'title': '테크 인사이트',
        'handle': '@techinsight',
        'thumbnail_url': null,
        'is_active': true,
        'last_checked_at': _iso(now.subtract(const Duration(hours: 2))),
        'summary_count': 0,
      },
      {
        'id': chIdDev,
        'youtube_channel_id': 'UCXuqSBlHAE6Xw-yeJA0Tunw',
        'title': '개발자의 시간',
        'handle': '@devtime',
        'thumbnail_url': null,
        'is_active': true,
        'last_checked_at': _iso(now.subtract(const Duration(hours: 5))),
        'summary_count': 0,
      },
      {
        'id': chIdEco,
        'youtube_channel_id': 'UCsT0YIqwnpJCM-mx7-gSA4Q',
        'title': '경제 읽어주는 남자',
        'handle': null,
        'thumbnail_url': null,
        'is_active': false,
        'last_checked_at': null,
        'summary_count': 0,
      },
    ];

List<Map<String, dynamic>> buildFakeSummaries(DateTime now) {
  _base = now;
  final list = <Map<String, dynamic>>[
    // 1) 긴 라이브 다시보기 — 섹션 다수
    _summary(
      n: 1,
      ytId: 'jNQXAC9IVRw',
      title: '[라이브 다시보기] 2026 AI 에이전트 총정리 — 3시간 심층 토크',
      channelId: chIdTech,
      channelTitle: '테크 인사이트',
      durationSec: 10860,
      live: true,
      contentType: 'live',
      age: const Duration(minutes: 25),
      tldr:
          '에이전트 프레임워크의 현재와 한계, 도구 호출 안정화, 평가 방법, 비용 최적화까지 3시간 동안 다룬 라이브입니다. 핵심은 "작게 시작해 관측 가능하게 만들라"는 것입니다.',
      keyPoints: [
        '에이전트는 모델 성능보다 도구 설계와 관측성이 성패를 좌우한다.',
        '장기 작업은 체크포인트와 재시도 가능한 단계로 쪼개야 한다.',
        '평가 데이터셋 없이 프롬프트를 고치면 회귀를 놓친다.',
        '컨텍스트 압축과 캐시로 비용을 절반 이하로 줄일 수 있다.',
        '사람 승인 단계(HITL)는 위험한 작업에만 선택적으로 둔다.',
      ],
      sections: [
        _sec('오프닝: 올해 달라진 점',
            '- 모델이 **도구를 부르는 정확도**가 크게 올랐다.\n- 대신 *긴 작업*에서의 일관성 문제는 여전하다.\n\n진행자는 "데모는 쉬워졌지만 운영은 여전히 어렵다"고 정리했습니다.'),
        _sec('에이전트의 정의와 범위',
            '단순 챗봇과 에이전트를 가르는 기준은 **루프**입니다.\n\n1. 관찰\n2. 계획\n3. 도구 실행\n4. 결과 반영\n\n이 루프가 사람 개입 없이 몇 번 돌 수 있는가가 자율성의 척도입니다.'),
        _sec('프레임워크 비교',
            '| 구분 | 장점 | 단점 |\n|---|---|---|\n| 경량 라이브러리 | 이해하기 쉬움 | 직접 구현할 것이 많음 |\n| 풀스택 프레임워크 | 기능이 풍부 | 추상화가 두꺼움 |\n\n초기에는 **경량 + 직접 루프**를 권장했습니다.'),
        _sec('도구(Tool) 설계 원칙',
            '- 이름과 설명은 사람이 읽어도 이해되게\n- 인자는 적게, 반환은 짧게\n- 실패 시 *다음에 무엇을 해야 하는지*를 오류 메시지에 포함\n\n```json\n{"name": "search_docs", "args": {"query": "string"}}\n```'),
        _sec('메모리와 컨텍스트 관리',
            '요약 메모리와 원문 메모리를 분리하고, 오래된 대화는 **구조화된 노트**로 압축합니다. 컨텍스트가 80%를 넘기 전에 압축을 시작하는 것이 안전합니다.'),
        _sec('평가(Evals) 구축',
            '실패 사례를 모아 *골든 셋*을 만들고, 변경 때마다 자동으로 돌립니다. 점수 하나보다 **실패 유형별 분포**를 보는 것이 중요합니다.'),
        _sec('관측성과 디버깅',
            '모든 단계의 입력·출력·지연 시간을 트레이스로 남기세요. "왜 이 도구를 골랐는가"를 재현할 수 있어야 합니다.'),
        _sec('비용 최적화',
            '- 프롬프트 캐시 적중률 모니터링\n- 작은 모델로 라우팅 후 어려운 경우만 큰 모델\n- 불필요한 도구 설명 제거\n\n실제 사례에서 월 비용이 **58% 감소**했다고 합니다.',
            enriched: true),
        _sec('안전장치와 권한',
            '삭제·결제·외부 발송 같은 작업은 **사람 승인**을 거치고, 읽기 전용 도구는 자동 실행합니다.'),
        _sec('사례 1: 코드 리뷰 에이전트',
            '변경 파일을 읽고 위험도가 높은 부분만 코멘트하도록 제한했더니 소음이 크게 줄었습니다.'),
        _sec('사례 2: 리서치 에이전트',
            '출처 URL을 반드시 첨부하게 하고, 출처가 없는 주장은 최종 답변에서 제외했습니다.'),
        _sec('시청자 Q&A',
            '- "로컬 모델로도 가능한가요?" → 가능하지만 도구 호출 정확도 편차가 큼\n- "프레임워크 추천?" → 먼저 직접 루프를 만들어 볼 것'),
        _sec('마무리와 다음 라이브', '다음 라이브에서는 **멀티 에이전트 협업**과 평가 자동화를 다룰 예정입니다.'),
      ],
      keywords: ['AI 에이전트', '도구 호출', '평가', '관측성', '프롬프트 캐시', 'HITL'],
      sources: [
        {'title': '에이전트 구축 가이드', 'url': 'https://example.com/agents-guide'},
      ],
      confidence: 0.78,
    ),
    // 2) 보충(enriched) 섹션 + 출처
    _summary(
      n: 2,
      ytId: 'M7lc1UVf-VE',
      title: 'Rust로 백엔드를 다시 쓰고 1년, 솔직 후기',
      channelId: chIdDev,
      channelTitle: '개발자의 시간',
      durationSec: 2412,
      enriched: true,
      age: const Duration(hours: 3),
      bookmarked: true,
      tldr:
          '레거시 Node 서비스를 Rust로 이전한 팀의 1년 회고. 지연 시간과 메모리는 크게 개선됐지만 온보딩 비용과 컴파일 시간이 가장 큰 대가였습니다.',
      keyPoints: [
        'p99 지연 시간이 410ms에서 38ms로 감소',
        '메모리 사용량은 약 1/6 수준',
        '신규 팀원 온보딩에 평균 6주 소요',
        '점진적 이전(스트랭글러 패턴)이 위험을 줄였다',
      ],
      sections: [
        _sec('이전을 결정한 이유',
            '트래픽이 3배로 늘면서 Node 프로세스의 **GC 지연**이 병목이 됐습니다. 서버 비용도 매달 증가하고 있었습니다.'),
        _sec('성능 결과',
            '벤치마크 결과:\n\n- p50: 42ms → 6ms\n- p99: 410ms → 38ms\n- 메모리: 1.2GB → 210MB'),
        _sec('소유권 모델이 실제로 주는 이점',
            'Rust의 소유권 모델은 *컴파일 타임*에 데이터 레이스를 막아줍니다. 비동기 런타임(tokio)에서도 `Send` 경계가 설계를 강제합니다.',
            enriched: true),
        _sec('가장 힘들었던 점',
            '1. 컴파일 시간 (증분 빌드 8~40초)\n2. 라이프타임 에러 메시지 학습 곡선\n3. 생태계 라이브러리 성숙도 차이'),
        _sec('조언', '전체 재작성보다 **병목 구간부터 교체**하세요. 팀의 학습 시간을 일정에 반드시 포함시키세요.'),
      ],
      keywords: ['Rust', '백엔드', '마이그레이션', 'tokio', '스트랭글러 패턴'],
      sources: [
        {
          'title': 'The Rust Programming Language — Ownership',
          'url':
              'https://doc.rust-lang.org/book/ch04-00-understanding-ownership.html'
        },
        {'title': 'Tokio 공식 튜토리얼', 'url': 'https://tokio.rs/tokio/tutorial'},
        {
          'title': 'Strangler Fig Application (Martin Fowler)',
          'url': 'https://martinfowler.com/bliki/StranglerFigApplication.html'
        },
      ],
      confidence: 0.91,
    ),
    _summary(
      n: 3,
      ytId: 'ScMzIvxBSi4',
      title: '금리 인하 사이클, 2027년 자산 배분은 이렇게',
      channelId: chIdEco,
      channelTitle: '경제 읽어주는 남자',
      durationSec: 1685,
      contentType: 'lecture',
      age: const Duration(hours: 7),
      // 요약은 늦게 했지만 업로드는 가장 최근 (업로드순 정렬 시연)
      uploadedAge: const Duration(minutes: 30),
      tldr:
          '금리 인하 국면에서 채권 듀레이션 확대, 배당 성장주, 달러 비중 조절이 주요 포인트로 제시됐습니다. 단, 개인 상황에 따른 판단이 필요하다고 강조했습니다.',
      keyPoints: [
        '인하 초기에는 중기 채권이 유리',
        '배당 성장주는 방어와 성장을 동시에',
        '환율 변동성에 대비한 분할 접근'
      ],
      sections: [
        _sec('거시 환경 요약', '물가 둔화와 고용 완화가 동시에 나타나고 있습니다.'),
        _sec('자산군별 시나리오',
            '- **채권**: 듀레이션 확대\n- **주식**: 퀄리티·배당 성장\n- **현금**: 일정 비중 유지'),
      ],
      keywords: ['금리', '자산배분', '채권', '배당'],
    ),
    _summary(
      n: 4,
      ytId: 'aqz-KE-bpKQ',
      title: 'Flutter Impeller 렌더링 성능 튜닝 가이드',
      channelId: chIdDev,
      channelTitle: '개발자의 시간',
      durationSec: 1320,
      contentType: 'tutorial',
      age: const Duration(hours: 11),
      read: true,
      tldr:
          '셰이더 컴파일 지터를 없애는 Impeller의 동작 원리와, 프로파일러로 병목을 찾아 위젯 리빌드와 레이어를 줄이는 방법을 단계별로 설명합니다.',
      keyPoints: [
        'Impeller는 셰이더를 사전 컴파일해 지터를 제거',
        'saveLayer 남용은 성능 저하의 주범',
        'RepaintBoundary로 변경 영역 격리'
      ],
      sections: [
        _sec('Impeller란?', 'Skia를 대체하는 새 렌더링 엔진으로, 빌드 시점에 셰이더를 준비합니다.'),
        _sec('프로파일링 방법',
            '`flutter run --profile` 으로 실행하고 DevTools의 Performance 탭에서 프레임 차트를 확인합니다.'),
        _sec('실전 팁',
            '- 큰 `Opacity` 대신 `AnimatedOpacity` 사용\n- 리스트는 `ListView.builder`\n- 이미지 `cacheWidth` 지정'),
      ],
      keywords: ['Flutter', 'Impeller', '성능', 'DevTools'],
    ),
    _summary(
      n: 5,
      ytId: 'kJQP7kiw5Fk',
      title: '초기 스타트업 팀 빌딩: 첫 10명을 뽑는 법',
      channelId: chIdTech,
      channelTitle: '테크 인사이트',
      durationSec: 3120,
      contentType: 'interview',
      age: const Duration(days: 1, hours: 2),
      tldr:
          '창업자 3인이 말하는 초기 멤버 채용 기준. 기술 역량보다 "불확실성을 견디는 태도"와 문서화 습관을 더 중요하게 봤습니다.',
      keyPoints: ['첫 10명은 문화를 만든다', '레퍼런스 체크는 필수', '과제보다 페어 세션이 정확하다'],
      sections: [
        _sec('채용 기준', '**주도성**, 소통, 학습 속도를 순서대로 봅니다.'),
        _sec('실수 사례', '화려한 이력만 보고 뽑았다가 팀 속도가 느려진 경험을 공유했습니다.'),
      ],
      keywords: ['스타트업', '채용', '팀 빌딩'],
    ),
    _summary(
      n: 6,
      ytId: 'fJ9rUzIMcZQ',
      title: '블랙홀 정보 역설을 10분 만에 이해하기',
      channelId: chIdTech,
      channelTitle: '테크 인사이트',
      durationSec: 640,
      contentType: 'explainer',
      age: const Duration(days: 1, hours: 9),
      tldr:
          '호킹 복사로 블랙홀이 증발하면 정보도 사라지는가? 아일랜드 공식과 페이지 곡선을 통해 최근 해법의 방향을 직관적으로 설명합니다.',
      keyPoints: [
        '호킹 복사는 열적 스펙트럼',
        '정보 보존은 양자역학의 기본 원리',
        '페이지 곡선은 엔트로피가 다시 줄어드는 시점을 예측'
      ],
      sections: [
        _sec('문제의 출발', '열적 복사에 정보가 담기지 않는다면 **유니터리성**이 깨집니다.'),
        _sec('최근 진전', '아일랜드 공식은 복사 엔트로피 계산에 *양자 극단 표면*을 도입합니다.',
            enriched: true),
      ],
      keywords: ['블랙홀', '호킹 복사', '정보 역설'],
      sources: [
        {
          'title': 'Page curve — Wikipedia',
          'url': 'https://en.wikipedia.org/wiki/Black_hole_information_paradox'
        },
      ],
    ),
    _summary(
      n: 7,
      ytId: 'Tn6-PIqc4UM',
      title: 'SQLite 내부 구조 입문: B-Tree와 WAL',
      channelId: chIdDev,
      channelTitle: '개발자의 시간',
      durationSec: 2760,
      contentType: 'lecture',
      age: const Duration(days: 2, hours: 1),
      read: true,
      bookmarked: true,
      tldr:
          '페이지 단위 B-Tree 저장 구조와 WAL 모드의 체크포인트 동작을 그림과 함께 설명합니다. 동시 읽기와 쓰기 성능 차이가 핵심입니다.',
      keyPoints: [
        '테이블과 인덱스는 각각 B-Tree',
        'WAL은 읽기를 막지 않는다',
        '체크포인트가 지연되면 WAL 파일이 커진다'
      ],
      sections: [
        _sec('파일 포맷', '파일은 고정 크기 **페이지**의 배열입니다. 기본 페이지 크기는 4096바이트입니다.'),
        _sec('WAL 모드',
            '쓰기는 WAL 파일에 추가되고 읽기는 스냅샷을 봅니다.\n\n```sql\nPRAGMA journal_mode=WAL;\n```'),
      ],
      keywords: ['SQLite', 'B-Tree', 'WAL'],
    ),
    _summary(
      n: 8,
      ytId: 'ZXsQAXx_ao0',
      title: '이번 주 AI 뉴스 브리핑 (12월 1주차)',
      channelId: chIdTech,
      channelTitle: '테크 인사이트',
      durationSec: 905,
      contentType: 'news',
      age: const Duration(days: 2, hours: 14),
      tldr: '신규 모델 공개, 오픈소스 에이전트 툴킷 업데이트, 규제 동향을 한 번에 정리한 주간 브리핑입니다.',
      keyPoints: [
        '신규 모델은 긴 컨텍스트와 도구 호출 개선',
        '오픈소스 툴킷 2.0 공개',
        '규제 가이드라인 초안 발표'
      ],
      sections: [
        _sec('모델', '컨텍스트 길이와 비용이 모두 개선됐습니다.'),
        _sec('규제', '투명성 보고 의무가 핵심입니다.')
      ],
      keywords: ['AI 뉴스', '모델', '규제'],
    ),
  ];

  // 무한 스크롤 확인용 추가 데이터
  const topics = [
    ('Kubernetes 운영 체크리스트', chIdDev),
    ('거시경제 주간 점검', chIdEco),
    ('생성형 AI 활용 사례 모음', chIdTech),
    ('TypeScript 5.x 새 기능 훑어보기', chIdDev),
    ('환율과 수출입 동향 분석', chIdEco),
    ('오픈소스 LLM 서빙 비교', chIdTech),
    ('PostgreSQL 인덱스 설계', chIdDev),
    ('부동산 시장 전망 토론', chIdEco),
    ('반도체 공급망 이야기', chIdTech),
    ('CI/CD 파이프라인 개선기', chIdDev),
    ('연금 개혁안 쉽게 보기', chIdEco),
    ('엣지 컴퓨팅 입문', chIdTech),
    ('테스트 자동화 전략', chIdDev),
    ('배당주 포트폴리오 점검', chIdEco),
  ];
  for (var i = 0; i < topics.length; i++) {
    final (title, ch) = topics[i];
    final chTitle = ch == chIdDev
        ? '개발자의 시간'
        : ch == chIdEco
            ? '경제 읽어주는 남자'
            : '테크 인사이트';
    list.add(_summary(
      n: 20 + i,
      ytId: 'fake${(i + 10).toString().padLeft(7, '0')}',
      title: '$title #${i + 1}',
      channelId: ch,
      channelTitle: chTitle,
      durationSec: 600 + i * 173,
      age: Duration(days: 3 + i),
      read: i.isEven,
      tldr: '$title에 대한 핵심 내용을 정리한 샘플 요약입니다. 주요 개념과 실무 적용 포인트를 간단히 다룹니다.',
      keyPoints: ['핵심 개념 정리', '실무 적용 시 주의점'],
      sections: [_sec('개요', '$title의 배경과 목적을 설명합니다.')],
      keywords: [title.split(' ').first],
    ));
  }
  return list;
}

List<Map<String, dynamic>> buildFakeQueue(
    DateTime now, List<Map<String, dynamic>> summaries) {
  Map<String, dynamic> q({
    required int n,
    required String kind,
    required String status,
    required String url,
    String? yt,
    String? title,
    String? videoId,
    String? error,
    required Duration age,
  }) =>
      {
        'id': 'q0000000-0000-4000-8000-${n.toString().padLeft(12, '0')}',
        'kind': kind,
        'url': url,
        'youtube_video_id': yt,
        'title': title,
        'thumbnail_url': yt == null ? null : _thumb(yt),
        'status': status,
        'video_id': videoId,
        'error': error,
        'created_at': _iso(now.subtract(age)),
        'handled_at': status == 'pending'
            ? null
            : _iso(now.subtract(age - const Duration(minutes: 8))),
      };
  return [
    q(
        n: 1,
        kind: 'summarize',
        status: 'pending',
        url: 'https://youtu.be/9bZkp7q19f0',
        yt: '9bZkp7q19f0',
        title: '[라이브] 개발자 커리어 Q&A — 시니어가 말하는 성장 전략',
        age: const Duration(minutes: 12)),
    q(
        n: 2,
        kind: 'subscribe',
        status: 'pending',
        url: 'https://www.youtube.com/@fireship',
        title: 'Fireship',
        age: const Duration(minutes: 40)),
    q(
        n: 3,
        kind: 'summarize',
        status: 'processing',
        url: 'https://www.youtube.com/watch?v=kffacxfA7G4',
        yt: 'kffacxfA7G4',
        title: 'Docker 컨테이너 네트워킹 완전 정복',
        age: const Duration(hours: 1, minutes: 30)),
    q(
        n: 4,
        kind: 'summarize',
        status: 'done',
        url: 'https://youtu.be/M7lc1UVf-VE',
        yt: 'M7lc1UVf-VE',
        title: 'Rust로 백엔드를 다시 쓰고 1년, 솔직 후기',
        videoId: summaries[1]['video_id'] as String,
        age: const Duration(hours: 4)),
    q(
        n: 5,
        kind: 'summarize',
        status: 'failed',
        url: 'https://www.youtube.com/live/5qap5aO4i9A',
        yt: '5qap5aO4i9A',
        title: '24시간 로파이 라이브 스트림',
        error: '자막을 가져올 수 없습니다 (자막 비활성화)',
        age: const Duration(hours: 6)),
  ];
}
