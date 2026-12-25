-- Short public household codes for join, and allow more than one dish
-- per meal slot. Existing UUID household ids remain valid.

alter table public.households
  add column if not exists household_code text;

create or replace function public.helpercalendar_new_household_code()
returns text
language plpgsql
as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  result text := '';
  i integer;
begin
  for i in 1..8 loop
    result := result || substr(alphabet, 1 + (get_byte(gen_random_bytes(1), 0) % length(alphabet)), 1);
  end loop;
  return result;
end;
$$;

do $$
declare
  rec record;
  candidate text;
begin
  for rec in
    select id from public.households where household_code is null
  loop
    loop
      candidate := public.helpercalendar_new_household_code();
      exit when not exists (
        select 1 from public.households where household_code = candidate
      );
    end loop;
    update public.households
      set household_code = candidate
      where id = rec.id;
  end loop;
end $$;

alter table public.households
  alter column household_code set not null;

create unique index if not exists households_household_code_key
  on public.households (household_code);

alter table public.meals
  drop constraint if exists meals_week_plan_id_meal_date_meal_slot_key;

create index if not exists meals_week_plan_date_slot_idx
  on public.meals (week_plan_id, meal_date, meal_slot);
