-- Persist employer-defined sequence for tasks and meals.
-- Existing rows keep a stable order after backfill.

alter table public.tasks
  add column if not exists sort_order integer not null default 0;

alter table public.meals
  add column if not exists sort_order integer not null default 0;

with ranked_tasks as (
  select
    id,
    row_number() over (partition by household_id order by created_at, id) - 1 as rn
  from public.tasks
)
update public.tasks
set sort_order = ranked_tasks.rn
from ranked_tasks
where public.tasks.id = ranked_tasks.id;

with ranked_meals as (
  select
    id,
    row_number() over (
      partition by week_plan_id, meal_date
      order by
        case meal_slot
          when 'breakfast' then 0
          when 'lunch' then 1
          else 2
        end,
        id
    ) - 1 as rn
  from public.meals
)
update public.meals
set sort_order = ranked_meals.rn
from ranked_meals
where public.meals.id = ranked_meals.id;

create index if not exists tasks_household_sort_idx
  on public.tasks (household_id, sort_order, id);

create index if not exists meals_week_date_sort_idx
  on public.meals (week_plan_id, meal_date, sort_order, id);
