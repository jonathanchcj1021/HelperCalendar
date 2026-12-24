create table join_attempts (
  household_id uuid not null references households(id) on delete cascade,
  created_at timestamptz not null default now()
);

create index join_attempts_household_created_idx
  on join_attempts (household_id, created_at);

alter table join_attempts enable row level security;
