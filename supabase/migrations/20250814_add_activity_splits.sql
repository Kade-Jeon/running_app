-- activity_splits 테이블과 RLS 정책 생성
create table if not exists public.activity_splits (
  activity_id bigint not null references public.activities(id) on delete cascade,
  split int not null,
  distance_m numeric,
  moving_time_s numeric,
  elapsed_time_s numeric,
  average_speed_mps numeric,
  pace_seconds_per_km numeric,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (activity_id, split)
);

alter table public.activity_splits enable row level security;

do $$ begin
  if not exists (
    select 1 from pg_policies where schemaname = 'public' and tablename = 'activity_splits' and policyname = 'activity_splits_select') then
    create policy activity_splits_select on public.activity_splits
      for select
      using (
        exists (
          select 1 from public.activities a
          where a.id = activity_id and a.user_id = auth.uid()
        )
      );
  end if;
end $$;

do $$ begin
  if not exists (
    select 1 from pg_policies where schemaname = 'public' and tablename = 'activity_splits' and policyname = 'activity_splits_insert') then
    create policy activity_splits_insert on public.activity_splits
      for insert
      with check (
        exists (
          select 1 from public.activities a
          where a.id = activity_id and a.user_id = auth.uid()
        )
      );
  end if;
end $$;

do $$ begin
  if not exists (
    select 1 from pg_policies where schemaname = 'public' and tablename = 'activity_splits' and policyname = 'activity_splits_update') then
    create policy activity_splits_update on public.activity_splits
      for update
      using (
        exists (
          select 1 from public.activities a
          where a.id = activity_id and a.user_id = auth.uid()
        )
      )
      with check (
        exists (
          select 1 from public.activities a
          where a.id = activity_id and a.user_id = auth.uid()
        )
      );
  end if;
end $$;


