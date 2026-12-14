-- 022_dev_docs: 작업용 비공개 문서 보관함 (인수인계 전체판, 기억옮기기, 시험 도구 등)
-- 앱 화면·기사·관리자 계정에서는 읽을 수 없음 (RLS 켜고 정책 없음 + anon/authenticated 권한 회수).
-- Claude의 Supabase 연결(또는 대시보드)로만 읽고 씀.
-- 운영 자료가 아니므로 변경 기록 트리거(zz_log_change)는 연결하지 않음
--   (연결하면 문서 내용이 change_logs에 복사되어 앱의 변경 기록 화면에 보일 수 있음).

create table if not exists public.dev_docs (
  path       text primary key,              -- 예: '인수인계.md', 'tests/t15.py'
  body       text not null,                 -- 파일 내용 그대로(UTF-8 텍스트)
  md5        text generated always as (md5(body)) stored,  -- 내용 확인용
  note       text,
  updated_at timestamptz not null default now()
);

alter table public.dev_docs enable row level security;
revoke all on table public.dev_docs from anon, authenticated;

comment on table public.dev_docs is '작업용 비공개 문서(인수인계 전체판·시험 도구). 앱에서 읽지 않음. RLS 정책 없음 = 앱 사용자 접근 불가.';
