# CLAUDE.md

마이플래너(MyPlanner): 일정·할 일·게임(메이플) 관리 Flutter 앱. Android · Windows · 웹.
사용자에게는 **한국어로** 답한다. 기능 설명은 `README.md`, 폴더 구조는 README의 "구조" 섹션.

## 앱을 잇는 통로 (공유 채널)

**통로 규칙의 정본은 `CHANNEL.md`** — 새 앱·프로그램을 붙일 때는 거기 순서대로 한다. 아래는 마이플래너 쪽에서 본 요약.

Supabase 프로젝트 `game-planner`(서울)의 `public.items` 테이블 하나를 여러 앱이 같이 쓴다.

- **MyPlanner** (이 레포): 일정·할 일 등을 쓰고 읽음
- **그 밖의 앱·프로그램** (앞으로 만들 때마다 붙임, 할 일 앱 등 — `CHANNEL.md`)
- **PC 마을** (별도 Next.js 프로젝트 `llm-wiki`): 일정·할 일을 읽고, 아래 `event`·`inbox` 행을 처리함

`items` 행: `{ user_id, id, kind, data(jsonb), deleted, updated_at }`, 기본키 `(user_id, id)`, RLS로 본인 행만.

`kind` 값 (DB 제약 `items_kind_check`, `supabase/schema.sql`에 기록):

| kind | 누가 씀 | 내용 |
|---|---|---|
| `schedule` `game` `task` `maple` `mark` `ai` | MyPlanner | 앱 데이터 (모델별 `toJson()`) |
| `inbox` | MyPlanner가 쓰고, 수집함 화면에서 **할 일로·버리기** | 📥 수집: `data = { text, source: 'planner', at: <ISO> }`. PC 마을이 디스코드 DM(할 일로 / 마을 서재로 / 버리기)으로 처리한 뒤 `deleted: true` + 새 `updated_at` (앱은 이걸 '처리됨'으로 표시). 앱에서 정리할 때(`AppStore.resolveCapture`)도 똑같이 `deleted: true`로 올린다 |
| `ask` | MyPlanner가 쓰고, 답을 **보여주기만** | 🏘 마을에 묻기: `data = { to, toName?, text, source: 'planner', at }` (`AppStore.addAsk`, `to` 빈 값 = 교황). PC 마을이 같은 행에 `status`·`answer`·`answeredAt`·`error`를 채운다. `applyRemote` → `_applyAsk`로 `asks`(최근 `maxAsks` 30개)에. id `ask:directory:<마을 id>`는 PC 마을이 올리는 주민 목록 → `villageDirectory`. 앱은 ask 행을 수정·삭제하지 않는다, `_known`에도 안 넣음. 화면 `lib/screens/village_ask_screen.dart`(비서 "마을" 칸, 추가 시트 "🏘 마을에 묻기") |
| `event` | PC 마을이 처리, MyPlanner도 **쓰기만** | 폰 푸시 + 디스코드 DM 알림 `{ title, body, url, source: 'planner', at }`. PC 마을이 보내고 `deleted: true`. 앱은 `AppStore.addEvent`로 아침 브리핑·주간 리포트·(선택) 폰 질문 답 알림을 보냄. 앱의 `applyRemote`는 event를 무시 |

규칙:
- `data`는 일반 JSON만.
- 병합은 `updated_at`이 더 최신인 쪽이 이김 (DB 트리거 `items_keep_newer`가 오래된 업데이트를 버림).
- 앱이 모르는 `kind`(`event` 등)는 `AppStore.applyRemote`에서 **무시**한다 (지우거나 덮어쓰지 말 것).
- 새 `kind`를 추가하려면 실제 DB 제약도 바꿔야 함 — 라이브 DB는 사용자 확인 없이 건드리지 않는다. `schema.sql`은 기록용. 수집·알림 같은 공용 통로는 새 `kind` 없이 `source`만 적어서 쓴다 (`CHANNEL.md`).

### `schedule`·`task` 행의 추가 필드 (다른 앱이 읽을 때)

- 모르는 필드는 모델이 `extra`로 보관했다가 그대로 다시 저장한다 (다른 앱·새 버전이 넣은 필드가 앱 저장으로 지워지지 않음). **다른 앱도 모르는 필드를 지우지 말 것.**
- `repeat`: `{freq: 'daily'|'weekdays'|'weekly'|'monthly', interval?: n, until?: 'YYYY-MM-DD'}` (`lib/models/repeat.dart`).
  - 일정: 한 행이 반복 전체. `start`는 첫 회차, 날짜마다 펼쳐서 보여 준다. 회차별 완료 `doneDates`, 이날만 빼기 `skipDates` (`['YYYY-MM-DD']`). **반복을 모르는 앱은 첫 날짜에만 보인다** (PC 마을 `agenda`는 2026-11-23부터 같은 `occursOn` 규칙으로 펼친다, llm-wiki `lib/planner.ts`).
  - 할 일: 끝내면 `due`가 다음 회차로 바뀌고 `done`은 false 그대로.
- `steps` (할 일): `[{title, done}]` 하위 단계.
- 할 일 `doneLog` (`extra`, `['YYYY-MM-DD']` 최근 60개): 끝낸 날짜 기록 (반복 할 일은 회차마다), 통계 화면용.
- 할 일 `focusLog` (`extra`, `{'YYYY-MM-DD': 분}` 최근 120일): ⏱ 집중한 시간.
- 일정 `remind` (`extra`, 분): 이 일정만 따로 정한 알림. 보스 파티 일정 id `party-<숙제 id>` (매주 반복 게임 일정, `lib/widgets/game_widgets.dart` `showPartyTimeDialog`).
- 메이플 캐릭터 행 `order`(정수, 칩 순서. 한 번도 안 옮겼으면 없음 → 맨 뒤). `off`(true면 잠시 비활성화, 한 번도 안 바꿨으면 없음 → 받은 행에 없으면 내 값을 이어받는다). 세거나 보여 주는 곳은 `store.activeCharacters`·`g.activeChores`·`incomeTotals`를, 저장·기록·메소 목표 계산은 `characters`·`chores`를 쓴다. 결정석 기록 행 `who`(잡은 캐릭터 이름, 2026-12-25부터. 없으면 숙제의 `charName`, 그것도 없으면 통계에서 '예전 기록'). 숙제는 캐릭터 id가 아니라 **이름**(`charName`)으로 묶이므로 닉네임이 바뀌면 `AppStore.upsertCharacter`가 따라 바꾸고, `deleteCharacter`는 같은 이름이 안 남을 때만 숙제·보스를 같이 지운다.
- 메이플 캐릭터 행 `gear`: `[{slot, name, star?, grade?, addGrade?}]` 장비 요약 (장비창을 불러올 때 저장, 스펙업 체크 `specUpAdvice`·AI 코치 문맥). 게임 행 `itemPrices`: `{아이템 이름: 메소}` 메소 목표 가격 기억. 게임 행 `mainMesoPrice`·`eosMesoPrice`(원/1억, 에오스는 수수료 뗀 값): 에오스 환산 `eosRate` = 에오스 ÷ 본캐 (`Game.setMesoPrices`, 기본 2343·1197). 시세가 없던 게임은 예전 기본 ×0.55로 적힌 에오스 보스 기록을 한 번 새 비율로 맞춘다 (`AppStore._fixOldEosIncome`).
- 메이플 캐릭터 행 `scores`: `[{date, score?, hexa?}]` 직접 적은 환산·헥사환산 (하루 1개, 2026-12-30). 화면 `lib/screens/score_section.dart`. **환산주스탯(maplescouter.com)에는 자동으로 접속하거나 화면을 읽지 않는다** — 이용약관 제15조가 자동화 수단과 다른 앱의 데이터로 쓰는 것을 금지. 링크로 열고, 사용자가 복사한 숫자만 쓴다.
- 메이플 게임 행 `goals`의 결정석 목표(`autoMetric: 'crystal'`)는 **리스트 순서가 우선순위**(위가 1순위). 모은 돈(가장 먼저 만든 목표의 `autoSince`부터)을 1순위부터 채운다 (`Game.recomputeCrystals`). 산 목표는 `crystalSpent: [{since, amount}]`에 남기고 그만큼 뺀다.
- 메이플 게임 행 `choreTiers`: 숙제 표의 등급 `{줄: 0 꼭 | 1 틈나면 | 2 안 봄}` (2026-12-30). 줄 이름은 묶음 `b:gr`, 하나짜리 `c:<d|w>:<이름>`, 묶음 안의 것은 `c:… = 3`(묶음을 따라감), `picked` = 처음 고르기를 마침. 이 필드가 없는 게임 행을 받으면 내 것을 이어받는다 (`AppStore.applyRemote`). '안 봄'이어도 숙제·완료 기록은 지우지 않는다.
- 메이플 게임 행 (2026-12-30, 보스·스펙·일정 칸): `mapleRev`(1 = 이 필드들을 아는 버전이 저장함), `walls` `{캐릭터 id: 보스 이름 | 's:환산'}` 다음 벽, `stars` `{이벤트 공지 번호: {title, end}}` 챙기는 이벤트, `picks` `{'캐릭터|자리|아이템|별': 순서}` 담은 것, `itemPriceDates` `{아이템: yyyy-MM-dd}`. 완료 기록 행 `boss`(잡은 보스 이름)·`power`(그때 전투력). 캐릭터 행 `gear`의 `icon`·`level`. **옛 버전이 저장한 행에는 이 칸이 없어서** 받을 때 내 것을 이어받는다 (`Game.inheritFrom`, `MapleCharacter.inheritGear`). 모르는 칸은 `Game.extra`에 두었다가 그대로 저장하니, 새 칸을 만들면 이 두 함수도 같이 고친다. 담은 것이 만든 메소 목표 id는 `up-<picks 열쇠>`.
- 메이플 게임 행 `wishes` (2026-12-31): `{id: 아이템 메이커가 만든 살 아이템}` (모양은 `MadeItem.toJson`). 만드는 메소 목표 id는 `wish-<id>`이고 지우거나 사면 같이 없어진다. 터졌을 때 다시 산 값(`nx_rebuy`)과 메이커의 장비 목록(`nx_item_bases`, 내 장비와 표본에서 본 것)은 이 기기에만 둔다.
- 자동으로 만드는 메이플 게임 행 id는 고정 `maple-game` (`AppStore.mapleGameId`) — 기기마다 따로 만들어 중복되던 문제 방지 (2026-12-13).
- 메이플 게임 행의 자동 숙제 id `sym-<캐릭터 id>-<지역>`(심볼 일일, 예전의 캐릭터마다 한 줄 `sym-<캐릭터 id>`은 지역별로 나누며 없앰), 썬데이 메이플 일정 id `nx-evt-<공지 번호>`(그날 종일 게임 일정) — id가 정해져 있어 여러 기기에서 겹치지 않음. 다른 넥슨 이벤트는 일정으로 저장하지 않고 기기마다 받아서 '메이플 이벤트' 칸·캘린더(끝나는 날)에만 보여 준다 (`MapleService.others`, 캐시 `nx_events_cache`).

### 그 밖의 공유 자원

- **Supabase Storage `voice` 버킷** (비공개, 최대 5MB, mp3/wav): AI 답을 '내 목소리'로 만든 음성. 경로 `<user_id>/<노트 id>.mp3`, RLS로 본인 폴더만. 재생은 서명 URL(10분). 대화를 지우면 파일도 지움 (`AiService.deleteChats`·`deleteChatPart`). PC 앱이 켠 지 1분 뒤 어느 노트에도 안 쓰이는 파일을 정리한다 (SQL로는 storage 파일을 못 지움 — Storage API만).
- **`ai` 행 type `auto`** (id `auto:<날짜>`): 그날 AI 자동 실행을 잡은 PC 표시 (`by`·`claimedAt`, 여러 PC 중 한 대만). id `brief:<날짜>`(같은 type `auto`, `body` = 긴 브리핑 `briefingText(full: true)`): 설정 "마을 아침 칙서에 합치기"(`Autopilot.mergeDecree`, `auto_merge_decree`)를 켜면 브리핑 event 대신 이걸 남기고 PC 마을 칙서가 읽어 한 통으로 보낸다 (llm-wiki `plannerBrief`, 요즘 오던 브리핑이 없으면 칙서 시각부터 1시간 반까지 기다림). 주간 정산 event를 보낸 표시는 id `settle:<게임 id>:<주 키>`. 화면엔 안 보임.
- **`ai` 행 type `memory`** (id `mem:<시각>`, `title` = 한 줄, `pinned` = 고정): AI 대화 기억. 대화 답 JSON의 `remember`(새 기억)·`revise`(`{from,to}` 고쳐 쓰기)로 바뀌고, 대화·오늘 계획 프롬프트에 `[기억]`으로 들어간다. 고정 안 한 것은 최대 40개, 고정은 10개. 대화 노트에는 `remembered`(기억 id들)·`memoryChanges`(`{id,from,to,state?}`, 고정한 기억이면 `ask`로 물어봄)가 남아 답 아래에 보인다. 화면은 `lib/screens/memory_sheet.dart`(폰·웹도).
- `inbox` 행에는 PC 마을이 DM을 보낸 뒤 `announced: true`가 붙는다 (버튼을 누르기 전까지 `deleted`는 false).
- 대화 한쪽만 지우면 `title`(내 말) 또는 `body`(답)를 빈 글로 저장, 둘 다 비면 행을 지운다.
- **`ai` 행의 대화 상태** (`AiNote.status`): 폰·웹은 질문을 `{type:'chat', status:'pending'}`로 쓰고, PC 앱이 `'working'`으로 잡은 뒤 답을 채우며 `status`를 지운다 (`null` = 답 완료, `'error'` = 실패). 내 목소리를 쓰면 글 답을 먼저 `'voice'`로 저장하고(글은 보이되 아직 안 읽음), 음성이 붙으면 `null`. 여러 PC가 켜져 있으면 `by`(기기 id)로 한 대만 답한다. 다른 앱이 `ai` 행을 읽을 때 이 값을 참고.

## AI · 음성 구조

- AI는 **PC 앱에서만** 사용자 PC의 Claude Code CLI로 실행 (`lib/ai/claude_cli*.dart`, API 키 없음). 폰·웹은 위 `pending` 중계로 PC에게 묻는다.
- **PC가 꺼져 있을 때**: 폰·웹이 `relayWait`(10초) 기다려도 아무 PC도 안 잡으면 스스로 `working`으로 잡고 Supabase 함수 `claude-relay`(`supabase/functions/`)로 Claude API에 묻는다 (`AiService.relay`, 요금이 듦). 비밀값 `ANTHROPIC_API_KEY`·`OWNER_USER_ID`는 Supabase Edge Function Secrets에만 있고, 하나라도 없거나 주인 계정이 아니면 `{off:true}` → 앱은 예전처럼 PC를 기다린다. 이 레포는 공개라 **주인 확인을 빼지 말 것** (다른 가입자가 요금을 쓰게 된다). 대화만 되고, 오늘 계획·리포트·코치·자동 실행은 아직 PC에서만.
- 음성: 폰·웹 음성 인식(`speech_to_text`) + 읽기(`flutter_tts`), PC의 '내 목소리'는 `voice_server/`. 읽는 순서는 내 목소리 파일 → 앱 안 목소리(Android, `lib/ai/app_voice.dart` + `voice_engine*.dart`, sherpa_onnx로 Supertonic 3을 폰에서 돌림, 모델은 설정에서 받음) → 폰 기본 음성(`flutter_tts`).
- 🎤 말로 바로 추가는 AI 없이 `lib/ai/quick_parse.dart` `parseQuickKorean`(오늘·내일·요일·N월 N일·오전/오후 N시 반, "까지"=할 일) → `lib/screens/voice_add.dart`.
- 주간 정산 `weeklySettlement`(`lib/notify/reminders.dart`): 폰 알림 + PC `Autopilot.settle`이 `event`로.
- Android 홈 위젯: `lib/data/home_widget_sync.dart`(`home_widget`, `w_title`·`w_body`·체크 줄 `w_items` `[{i, t}]`) → `android/.../MyPlannerWidget.kt`, 레이아웃 `res/layout/myplanner_widget.xml`. 동그라미를 누르면 앱을 열지 않고 `myplanner://check?i=t|<할 일 id>` 또는 `c|<게임 id>|<숙제 id>` → 백그라운드 `widgetCheckCallback`: 앱이 켜져 있으면 `IsolateNameServer` 포트로 넘기고, 꺼져 있으면 `w_queue`에 쌓아 다음 `push()`(켤 때·돌아올 때)가 `applyWidgetCheck`로 반영 (이미 끝난 건 그대로).
- Android 앱 안 업데이트 `lib/data/phone_update.dart` `PhoneUpdate`: 켤 때·돌아올 때(한 시간에 한 번) `latest` 릴리스의 `MyPlanner.apk`(`releaseAsset`: 주소·크기·GitHub `digest`)와 `BUILD_ID` 비교 → 아래 줄 `lib/widgets/update_bar.dart`(설정 → 화면도 같은 `UpdateSteps`) → 캐시 폴더 `update/`에 받기 → `AppUpdate.kt`(채널 `myplanner/update`)가 **SHA-256이 같을 때만** 설치 화면을 연다. 설치 허용을 켜고 돌아오면 이어서. 안 되면 브라우저로 받기. APK 이름을 바꾸지 말 것.
- AI 자동 실행 `lib/ai/autopilot.dart`(PC, 1분마다 확인): 정한 시각 이후 하루 한 번 오늘 계획 → `event`. 대화 말투(비서·친구·연인)는 `AiService.persona`, 대화 모델(빠르게 haiku·보통 sonnet·기본)은 `AiService.chatModel` (CLI `--model`, 대화에만). CLI는 `--strict-mcp-config`로 사용자 MCP 서버를 안 띄운다(속도).
- '내 목소리' 엔진은 둘 (`MyVoice.engine`, 기기별): `server` = `voice_server/`, `voicestudio` = VoiceStudio 앱의 ElevenLabs 호환 로컬 API (`127.0.0.1:3900/elevenlabs/v1/text-to-speech/{voice_id}?output_format=mp3_44100_128`, 키는 `xi-api-key`, 이 기기 prefs에만).
- **`voice_server/`**: 앱과 따로 도는 PC용 Python 서버 (`127.0.0.1:9800`, GPT-SoVITS api_v2 또는 Qwen3-TTS). CI는 빌드하지 않음. 테스트는 `cd voice_server && python -m unittest test_server.py`. 설치·학습 보조 스크립트(`install_windows.ps1`, `setup_voice.py`, `asr_korean.py`, `fix_korean_mecab.py`)도 여기.

## 동기화 구조 (`lib/data/`)

- `AppStore`: 로컬 상태(SharedPreferences JSON). `commit()` → `_diff()`가 바뀐 레코드를 `pending`에 쌓음.
- `SyncService`: 로그인·앱 복귀·로컬 변경 시 전체 받아 `applyRemote` → `pending` 업로드(upsert). Realtime으로 즉시 반영.
- `AppStore.addCapture(text)`: `inbox` 행을 `pending`에 넣고 `captures`(최근 수집 목록)에도 추가. `_known`에는 안 넣어서 `_diff`가 삭제로 오해하지 않음.
- 서버의 `inbox` 행은 `applyRemote` → `_applyCapture`로 `captures`에 반영 (`deleted` = 마을이나 앱에서 처리함). 최근 `AppStore.maxCaptures`(50)개만 로컬 저장, 화면은 `lib/screens/capture_screen.dart`.
- Android 공유(`text/plain`) → `MainActivity.kt` → MethodChannel `myplanner/share` → `lib/data/capture.dart`의 `ShareIntake`.
- 백업: `AppStore.exportData()`/`importData(replace:)` (되돌리면 `commit()`으로 평소처럼 동기화), 파일은 `lib/data/backup_file*.dart`(io/web/stub), PC 자동 백업 `문서\MyPlanner\backups`.

## 화면

- **디자인은 A안 (2026-12)**: 정본 `docs/design/A안-적용-가이드.md` + `docs/design/A안-프로토타입.html`(브라우저로 열어 눌러 보기). 글꼴 Pretendard(`assets/fonts/`, SIL OFL, `tool/subset_fonts.py`로 KS X 1001 한글 2,350자 + `lib/`·`test/`의 한글만 남김 — 드문 음절은 기기 글꼴로 그려짐. 원본에서 다시 만들 때 이 스크립트), 숫자는 `Ui.tabular`.
  - 공통 틀: 아래 입력창 `CommandBar`(누르면 추가 시트 `showAddSheet`) + 탭, 각 화면 제목 `ScreenHeader` + 내 메뉴 `MeButton`/`showMeSheet`(회사 모드·수집함·비서·통계·설정·동기화) — `lib/widgets/app_chrome.dart`.
  - 되돌리기: `AppStore.undoable(action)`이 그 동작으로 바뀐 레코드(일정·할 일·게임·캐릭터·숙제 기록)만 되돌리는 함수를 돌려준다. 화면은 `lib/widgets/undo.dart` `runWithUndo`(스낵바)·`checkWithUndo`(끝낼 때만). 삭제·완료·숙제 체크·목표 순서/삭제에 씀.
  - 부품(`lib/ui/kit.dart`): `SegTabs`, `Tag`, `GroupHeader`, `SectionLink`, `QuestCard`·`QuestGauge`(게임 영역 quest 판), `MiniStat`, `CheckCircle`(26, `gold`), `AppSection`(제목은 카드 바깥 위).
  - 메이플 장비는 **메이플 공식 장비창 배치 그대로**(`EquipGrid`), 보스 줄엔 **보스 사진**(`BossIcon`, `assets/bosses/`)을 꼭 보여 준다.
  - 설정은 7묶음(`SettingsScreen(group:)`: view·noti·ai·voice·game·pc·backup), 비서는 세그먼트(`AiScreen(initialTab:)`), PC 1180px 이상은 오늘 탭 오른쪽에 이번 주 + 비서 대화.

- 메이플 통계: 셈은 `lib/data/maple_stats.dart`(캐릭터별 합계는 `Game.weekIncome`과 같아야 함), 화면 `lib/screens/maple_stats_screen.dart`, 주간 막대 `lib/widgets/crystal_trend.dart`(캐릭터 색 다섯은 색약 구분 검사를 통과한 순서라 바꾸지 말 것).
- **메이플 숙제 표** (2026-12-30 시안과 똑같이): 규칙 `lib/maple/chore_rows.dart`(묶음·등급·새로 들어온 것·14일 기록), 화면 `lib/screens/chore_table.dart`(크기·글자는 `mapleText`, 캐릭터 표시 `CharMark`는 시안의 글자 대신 내 캐릭터 그림(사용자 요청 2026-12-30, 못 받으면 글자), 선 아이콘 `lib/ui/line_icon.dart`), 자료 `MapleService.prepareChores`(처음 한 번만 캐릭터마다 14일치를 천천히 부름, 받은 자료·시각·기록은 이 기기에만 `nx_scheduler_last`·`nx_scheduler_history`). 남은 숙제를 세는 곳은 `g.chores`가 아니라 **`choreCells`**(표와 같은 칸, '꼭'만)를 쓴다.
- **메이플 보스·스펙·일정 칸, 오늘·캘린더** (2026-12-30 시안과 똑같이): 화면 `maple_screen.dart`(네 칸과 PC 두 단) · `maple_boss.dart` · `maple_spec.dart` · `maple_book.dart`(강화 장부) · `maple_day.dart` · `widgets/quest_board.dart`(오늘의 메이플 판), 부품 `lib/ui/maple_kit.dart`. 규칙은 화면과 떼어 `lib/maple/`에 둔다: `boss_cuts.dart` `spec_up.dart` `upgrade_log.dart` `event_groups.dart` `season.dart` `meso_text.dart`.
  - **강화 손익·아이템 메이커** (2026-12-31 시안과 똑같이): 규칙 `lib/maple/upgrade_luck.dart`(확률·복구 메소 표, 기대값, 1만 번 비교) · `lib/maple/item_maker.dart`(별 능력치·세트·옵션 표, 전투력 비율), 화면 `maple_book.dart` · `maple_maker.dart`. 패치로 확률이나 세트가 바뀌면 두 파일의 표를 고친다. `UpgradeLog`에 넣는 것이 늘면 `MapleExtra.logVersion`을 올려 다시 받게 한다. 제논·데몬어벤져는 식이 달라 아직 못 센다.
  - **손으로 바꾸는 표**: 보스 컷(`boss_cuts.dart`, 유저 글 이름과 날짜도 같이), 챌린저스 시즌 날짜(`season.dart`), 스타포스·재설정 비용(`upgrade_log.dart`). 유저 글이나 어림값은 화면에 꼭 그렇게 적는다.
  - `MapleExtra`(`maple_extra.dart`)가 더 받는 것: 내 강화 기록(30일, 받은 날은 다시 안 받음), 연무장 리플레이 딜, 같은 직업 표본(하루 60명, 앱을 켠 날에만). **이 기기에만** 저장하고 동기화하지 않는다. 표본에는 닉네임·ocid를 저장하지 않고 30일이 지나면 지운다. 하루 600번을 넘으면 멈춘다(개발 단계 키 한도 1,000번, 나머지는 숙제 갱신 몫).
  - 아이템 시세는 사이트를 열어 주고 돌아올 때 클립보드만 본다. 앱이 사이트를 읽지 않는다.
  - 화면 테스트는 `test/maple_screens_test.dart`(단추 하나씩, 지어낸 자료 `test/maple_fixture.dart`), 규칙과 옛 자료는 `test/maple_rules_test.dart`.
- 게임 스케줄러(`lib/maple/scheduler.dart`, `/scheduler/character-state`): API 키 계정의 캐릭터만 되고, 오늘은 `date`를 넣으면 400. 자동 체크는 이름(보스는 난이도까지)이 같을 때만, 체크를 풀지는 않는다. 실제 응답은 아직 못 봐서 필드는 공개 SDK 기준.
- **이모지를 화면·알림 글에 넣지 않는다** (2026-12-24 사용자 요청, 필요하면 `Icons`). 예외: 동기화로 비교하는 일정 제목 `☀️ 썬데이 메이플`(바꾸면 옛 버전 기기와 서로 고쳐 씀).
- 비서가 답하는 중 표시는 하나만: 대화는 말풍선 아래(`AiService.asking`·대기 노트), 나머지 작업은 비서 화면 위(`running`).
- 찾기: 규칙 `lib/data/search.dart`(`searchAll`, 초성, 반복 일정은 다가오는 회차, `memory`·`auto` 노트는 뺌), 화면 `lib/screens/search_screen.dart`, Ctrl+K는 `HomeShell._onKey`. 새 종류의 기록을 만들면 `searchAll`에도 더한다.
- 밀린 할 일: 규칙 `lib/data/overdue.dart`, 화면 `lib/screens/overdue_screen.dart`(`OverdueBanner`는 오늘·할 일 화면). **반복 할 일의 `due`를 아무 날로 옮기면 반복 요일이 바뀐다** → 옮기기 대신 `skipMissed`.
- ⏱ 집중: 규칙 `lib/data/focus.dart`, 상태 `AppStore.focus`(이 기기에만, `focus_v1`), 화면·아래 줄 `lib/screens/focus_screen.dart`. 끝난 것을 적는 곳은 `FocusBar`(홈 틀에 늘 붙어 있음) → `settleFocus` 한 곳. 끝 알림은 `planReminders`의 `focus`. 할 일 밀기는 `TaskTile`: 줄을 없애지 않고 값만 바꾼다(`confirmDismiss` false). 꾹 눌러 끌어 날짜 옮기기는 `TaskListScreen._draggable`·`_DropTray`. 되돌리기 스낵바는 꼭 `persist: false`(버튼이 있으면 X를 누를 때까지 남는 게 Flutter 기본).
- 꾸준함 달력: `stats_screen.dart` `_Steady`, 셈은 `focus.dart`(`streak`·`dayLevel`). `doneLog`가 할 일마다 60개까지이고 지운 할 일의 기록은 빠지므로 오래된 날은 옅을 수 있다.

- 다크 모드: 토큰 `Ui.*`(`lib/ui/kit.dart`)은 테마에 따라 바뀌는 값이라 **`const`로 쓸 수 없다** (`TextStyle(color: Ui.subtext)`처럼). 진한 바탕(`Ui.text`) 위 글자는 `Ui.onText`, 은은한 강조 바탕은 `Ui.soft`. 흰색·밝은 색을 하드코딩하지 말 것. 테마는 `lib/ui/theme_controller.dart`, 바뀌면 `MaterialApp`을 다시 만든다.

## 작업 규칙

여러 세션(Claude)이 이 레포를 같이 쓴다. 서로 덮어쓰지 않게:

- **작업 시작 전 기본 브랜치를 최신으로 받는다.** `git fetch` 후 뒤처져 있으면 `git pull`, 이미 최신이면 받지 말고 그대로 작업.
- **기능을 추가하거나 구조를 바꾸면 이 파일(CLAUDE.md)도 갱신한다.** 새 `kind`·공유 자원·폴더·규칙이 생기면 해당 섹션에 적는다.
- **통로(`items` 테이블) 규칙·`kind`·`source`가 바뀌면 `CHANNEL.md`도 갱신한다.** 새 앱을 붙이는 일은 `CHANNEL.md`의 순서를 따른다.
- **집 PC에서만 할 수 있는 일·실기기 테스트는 `HOME_PC_TODO.md`에 쌓는다.** 밖(회사·클라우드)에서 기능을 만들면 확인할 항목을 거기 추가. 사용자가 **"집 pc가 허브메모리백업"** 이라고 하면 그 파일을 열어 순서대로 같이 진행한다.

- **공개 레포**: 비밀값(API 키, 토큰, 비밀번호) 커밋 금지. `lib/config.dart`의 Supabase publishable key는 공개용이라 괜찮음.
- **녹음·음성 파일 커밋 금지**: 실제 사람 목소리(`voice_server/refs/`, `voice.json`, `*.wav`, `*.mp3`)는 레포에 올리지 않는다 (`voice_server/.gitignore`로 막혀 있음).
- **웹 빌드**: `dart:io`를 직접 import하지 말 것. PC 전용 코드는 `claude_cli.dart`·`desktop/desktop_shell.dart`처럼 `_io.dart`/`_stub.dart` 조건부 export로 나눈다.
- 변경 후 `flutter analyze` 깨끗하게, `flutter test` 통과 유지. 동기화 로직을 바꾸면 `test/sync_test.dart`에 테스트 추가.
- CI(`.github/workflows/build.yml`): 푸시마다 검사·테스트 + Android/Windows/웹 빌드. **기본 브랜치**면 "latest" 릴리스(APK·Windows zip) 갱신 + GitHub Pages 웹 배포. `*.md`, `supabase/**`, `docs/**`만 바뀌면 빌드 안 함. 디자인 개편 자료(브리프·현재 화면 스크린샷)는 `docs/design/`.
- PC 앱 자동 업데이트 (`DesktopShell.checkUpdate`·`installUpdate`, `lib/desktop/update_info.dart`): 켤 때·6시간마다 GitHub `latest` 릴리스 본문의 `(#빌드번호)`를 `BUILD_ID`와 비교 → `MyPlanner-windows.zip`을 받아 PowerShell 스크립트가 앱이 꺼진 뒤 **지금 exe가 있는 폴더**에 덮어쓰고 다시 켠다 (로그 `%TEMP%\myplanner_update.log`). 그래서 릴리스 본문 `(#${{ github.run_number }})` 형식과 zip 이름을 바꾸지 말 것. 자동 실행 경로는 켤 때마다 지금 exe로 다시 등록. 스크립트는 꼭 `updateLauncher`(cmd `start`)로 띄운다: PowerShell을 `detached`로 바로 띄우면 콘솔이 없어 시작도 못 하고 앱만 꺼진다(#88까지 그랬음). 앱은 로그에 START가 적힌 걸 보고서야 꺼진다.
- Android APK는 고정 키로 서명해야 폰에서 업데이트 설치가 됨 (CI가 서명 SHA-256 확인).
- Flutter 버전은 CI의 `FLUTTER_VERSION`과 맞춘다.
- 기능을 추가하면 `README.md`의 "기능" 섹션도 업데이트.
