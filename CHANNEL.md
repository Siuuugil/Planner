# CHANNEL.md — 앱을 붙이는 통로

내가 만드는 앱·프로그램을 서로 잇는 **하나의 통로**. 새 앱을 만들면 이 문서대로 붙인다.
**이 파일이 통로 규칙의 정본**이다. 대화(세션)에만 남겨 두지 말고 바뀌면 여기에 적는다.

## 한눈에

```
마이플래너 (Flutter)  ──┐
PC 마을 llm-wiki (Next.js) ──┤──  Supabase 프로젝트 game-planner (서울)
할 일 앱 (예정)        ──┤       └ 테이블 public.items  ← 모든 앱이 여기로 주고받음
그 밖의 앱·도구 (예정)  ──┘
```

- 통로 = Supabase `public.items` 테이블 하나. 앱끼리 직접 부르지 않고, 서로 **행을 쓰고 읽는다.**
- 모든 앱은 **같은 계정으로 로그인**한다 (RLS로 본인 행만 보임). 접속 정보 중 공개용(URL, publishable key)은 `lib/config.dart`에 있다.
- 오프라인이어도 괜찮다: 각 앱이 로컬에 쌓아 두었다가 연결되면 올린다.

### 현재 붙어 있는 것

| 앱 | 하는 일 | 레포 |
|---|---|---|
| 마이플래너 | 일정·할 일·게임 관리. 수집(`inbox`)·알림(`event`)을 씀 | `Siuuugil/Planner` (공개) |
| PC 마을 | 일정·할 일을 읽고, `inbox`·`event`·`ask` 행을 처리 (디스코드 DM·폰 푸시) | `Siuuugil/llm-wiki` (비공개) |
| Claude Code | PC 마을 주민에게 묻기(`ask`)를 씀 | — |
| 할 일 앱 | 아직 없음 | — |

## 행 형식

`{ user_id, id, kind, data(jsonb), deleted, updated_at }`, 기본키 `(user_id, id)`.

- `data`는 **일반 JSON**만.
- **최신이 이긴다**: `updated_at`이 더 새로운 쪽이 남는다. DB 트리거 `items_keep_newer`가 오래된 업데이트를 버린다.
- **삭제는 지우지 않고 표시**한다: `deleted: true` + 새 `updated_at` (다른 기기·앱이 알 수 있게).
- **모르는 `kind`는 건드리지 않는다.** 무시하되 지우거나 덮어쓰지 않는다.
- **모르는 필드는 지우지 않는다.** 행을 고쳐 저장할 땐 모르는 필드도 그대로 돌려 놓는다 (마이플래너는 모델의 `extra`로 보관).
- `id`는 모든 앱을 통틀어 겹치면 안 된다. 새 앱의 앱 전용 행은 `<앱 이름>-…`처럼 앞에 앱 이름을 붙인다.

## 두 종류의 통로

### 1) 공용 통로 — 어느 앱이든 쓸 수 있다

새 `kind` 없이 **`source`에 앱 이름만 적어서** 쓴다 (DB 규칙을 바꿀 필요 없음).

| kind | 방향 | 용도 | `data` 필드 | 처리 흐름 |
|---|---|---|---|---|
| `inbox` | 앱 → PC 마을 | 📥 수집: 떠오른 생각·링크를 던져 둠 | `text`, `source`, `at` (+ PC 마을이 붙이는 `announced`) | PC 마을이 가져가 디스코드 DM(할 일로 / 마을 서재로 / 버리기)으로 알림 → `announced: true`. 버튼을 누르면 `deleted: true`. 마이플래너 수집함 화면도 같은 방식으로 정리한다(할 일로·버리기 → `deleted: true`). 그 밖의 앱은 **수정·삭제하지 않는다** |
| `event` | 앱 → PC 마을 | 폰 푸시 + 디스코드 DM 알림 | `title`, `body`, `url`, `source`, `at` | PC 마을이 보내고 `deleted: true` |
| `ask` | 앱·도구 → PC 마을 | PC 마을 주민에게 묻기 | `text`, `to`(주민 id, 비우면 교황), `source`, `at` (+ 앱이 보여 줄 `toName`) → PC 마을이 `status`(`working`→`answered`/`failed`), `answer`, `answeredAt`, `error` | 그 주민이 사는 PC가 답을 같은 행에 채우고 알림. 보낸 앱은 **수정·삭제하지 않는다**. 마이플래너는 비서 "마을" 칸에서 쓰고 답을 보여 준다. 특별한 행 `ask:directory:<마을 id>` `{status:'directory', residents:[{id,name,role,village,leader?}]}` = PC 마을이 올리는 고를 주민 목록 (묻기 아님) |

### 2) 앱 전용 데이터 — 만든 앱이 주인

| kind | 주인 | 내용 |
|---|---|---|
| `schedule` `task` `game` `maple` `mark` `ai` | 마이플래너 | 일정·할 일·게임·캐릭터·완료 기록·AI 노트. 필드 설명과 다른 앱이 읽을 때 주의점은 `CLAUDE.md` |

다른 앱이 이 행을 **읽는 건 자유**지만, **고쳐 쓸 땐** 주인 앱의 규칙(`CLAUDE.md`)을 따른다.
앱 전용 데이터가 필요한 새 앱만 새 `kind`를 만든다.

## source 이름표

`source`는 "누가 넣었나"다. 앱마다 짧고 안 겹치는 이름을 정한다.
지금 쓰는 값: `planner`(마이플래너), `Claude Code`, `test`(시험용). 새 앱은 여기에 추가해 적는다.

## 새 앱을 붙이는 순서

1. **무엇이 필요한가?** 수집·알림·묻기만 하면 공용 통로로 충분하다 → 3번으로. 앱만의 데이터가 있으면 새 `kind`가 필요하다.
2. **새 `kind`가 필요하면** (4번을 먼저 정한다):
   - 실제 DB의 `items_kind_check`에 값을 추가해야 한다. **실제 DB 변경은 사용자 확인을 받고** 한다.
   - `supabase/schema.sql`(기록용)도 같이 고친다.
3. **로그인**: 같은 Supabase 프로젝트·같은 계정. 공개용 publishable key만 쓴다. **서비스 키·비밀번호는 코드나 레포에 넣지 않는다** (레포가 공개일 수 있다).
4. **받기(읽기)**: 필요한 종류만 받는다 — `select(...).in('kind', [...])`. 전체를 받지 않는다 (앱이 늘수록 느려진다). 모르는 `kind`·필드는 건드리지 않는다.
5. **쓰기**: `upsert`(`onConflict: user_id,id`), `updated_at`은 지금 시각(UTC), 삭제는 `deleted: true`. 올리지 못한 변경은 로컬에 쌓았다가 다시 올린다.
6. **실시간(선택)**: `items` 테이블의 Realtime을 `user_id`로 걸러 구독하면 바로 반영된다.
7. **이 문서 갱신**: "현재 붙어 있는 것" 표, `source` 이름, 새 `kind`가 있으면 표에 한 줄.
8. **확인 목록**: 집 PC나 실기기에서 확인해야 할 건 `HOME_PC_TODO.md`에 추가. 그 앱 레포의 `CLAUDE.md`에는 "통로 규칙은 `Siuuugil/Planner`의 `CHANNEL.md`를 따른다" 한 줄을 넣는다.

## 알려진 한계 · 나중에 할 것

- 마이플래너는 동기화할 때 **테이블 전체를 받는다** (`lib/data/sync_service.dart`). 앱이 서넛 되기 전에 필요한 `kind`만 받도록 바꾼다.
- 실제 DB 규칙(`items_kind_check`)과 `supabase/schema.sql`은 사람이 맞춰 둬야 한다. 다를 때는 실제 DB가 맞다 (2026-12-07 기준: schedule, game, task, maple, mark, ai, event, inbox, ask).
- 지금은 **계정 하나, 본인 행만** 보는 구조다. 다른 사람과 나누는 앱은 별도 설계가 필요하다.
- 비밀값이 필요한 앱(외부 API 키 등)은 레포에 넣지 말고 각 실행 환경의 비밀 저장소를 쓴다.

## 통로 담당 세션

통로 규칙을 바꾸거나 새 앱을 붙일 때는 Claude 세션 "마이플래너에 수집함 공유 버튼·통로 스키마 반영"(Planner 레포)에서 한다.
세션은 닫힐 수 있으니, 정해진 건 항상 이 파일에 남긴다. 어떤 세션이든 이 파일을 읽으면 통로를 이해할 수 있어야 한다.
