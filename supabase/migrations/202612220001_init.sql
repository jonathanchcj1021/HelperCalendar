create extension if not exists pgcrypto;

create table households (
  id uuid primary key default gen_random_uuid(),
  pin_hash text not null,
  helper_code_hash text,
  created_at timestamptz not null default now()
);

create table sessions (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  role text not null check (role in ('employer', 'helper')),
  token_hash text not null unique,
  created_at timestamptz not null default now()
);

create table week_plans (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  week_start date not null,
  unique (household_id, week_start)
);

create table tasks (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  week_plan_id uuid references week_plans(id) on delete cascade,
  original_text text not null,
  text_zh_hant text,
  text_en text,
  translation_failed boolean not null default false,
  task_date date,
  repeats_weekly boolean not null default false,
  repeat_days boolean[] not null default array[false,false,false,false,false,false,false],
  created_at timestamptz not null default now()
);

create table task_completions (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references tasks(id) on delete cascade,
  completion_date date not null,
  completed boolean not null default true,
  unique (task_id, completion_date)
);

create table meals (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  week_plan_id uuid not null references week_plans(id) on delete cascade,
  meal_date date not null,
  meal_slot text not null check (meal_slot in ('breakfast', 'lunch', 'dinner')),
  dish_original text not null,
  dish_zh_hant text,
  dish_en text,
  notes_original text not null default '',
  notes_zh_hant text,
  notes_en text,
  meal_time text,
  cooked boolean not null default false,
  translation_failed boolean not null default false,
  unique (week_plan_id, meal_date, meal_slot)
);

create table notes (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  note_date date not null,
  task_id uuid references tasks(id) on delete set null,
  meal_id uuid references meals(id) on delete set null,
  original_text text not null,
  text_zh_hant text,
  text_en text,
  translation_failed boolean not null default false,
  created_at timestamptz not null default now()
);

alter table households enable row level security;
alter table sessions enable row level security;
alter table week_plans enable row level security;
alter table tasks enable row level security;
alter table task_completions enable row level security;
alter table meals enable row level security;
alter table notes enable row level security;

-- Realtime is published so a later authenticated channel can subscribe.
-- v1 clients use a custom household session, not Supabase Auth. RLS stays
-- enabled and there are no public SELECT policies, so anon/authenticated
-- clients cannot receive these events or write with the anon key. Writes
-- stay behind Edge Functions with the service role. Tasks 5-6 must reload
-- get-week after mutations and poll get-week while the week screen is visible.
alter publication supabase_realtime add table tasks;
alter publication supabase_realtime add table task_completions;
alter publication supabase_realtime add table meals;
alter publication supabase_realtime add table notes;
