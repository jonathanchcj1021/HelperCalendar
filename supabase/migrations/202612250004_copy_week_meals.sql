-- Copy one or more days of meals onto target dates inside the same week plan.
-- The function runs in one transaction so a failed copy cannot leave a half-written day.

create or replace function public.copy_week_meals(
  p_household_id uuid,
  p_week_plan_id uuid,
  p_pairs jsonb,
  p_replace_existing boolean
) returns integer
language plpgsql
as $$
declare
  v_week_start date;
  v_pair jsonb;
  v_source date;
  v_target date;
  v_copied integer := 0;
  v_inserted integer;
begin
  select week_start into v_week_start
  from public.week_plans
  where id = p_week_plan_id and household_id = p_household_id;

  if v_week_start is null then
    raise exception 'WEEK_PLAN_NOT_FOUND';
  end if;

  if p_pairs is null or jsonb_typeof(p_pairs) <> 'array' or jsonb_array_length(p_pairs) = 0 then
    raise exception 'INVALID_PAIRS';
  end if;

  for v_pair in select value from jsonb_array_elements(p_pairs)
  loop
    v_source := (v_pair->>'source')::date;
    v_target := (v_pair->>'target')::date;
    if v_source is null or v_target is null or v_source = v_target then
      raise exception 'INVALID_PAIRS';
    end if;
    if v_source < v_week_start or v_source > (v_week_start + 6)
      or v_target < v_week_start or v_target > (v_week_start + 6) then
      raise exception 'DATE_OUTSIDE_WEEK';
    end if;
    if not exists (
      select 1 from public.meals
      where household_id = p_household_id
        and week_plan_id = p_week_plan_id
        and meal_date = v_source
    ) then
      raise exception 'SOURCE_EMPTY';
    end if;
    if not coalesce(p_replace_existing, false) and exists (
      select 1 from public.meals
      where household_id = p_household_id
        and week_plan_id = p_week_plan_id
        and meal_date = v_target
    ) then
      raise exception 'TARGET_HAS_MEALS';
    end if;
  end loop;

  delete from public.meals
  where household_id = p_household_id
    and week_plan_id = p_week_plan_id
    and meal_date in (
      select (value->>'target')::date from jsonb_array_elements(p_pairs)
    );

  for v_pair in select value from jsonb_array_elements(p_pairs)
  loop
    v_source := (v_pair->>'source')::date;
    v_target := (v_pair->>'target')::date;
    insert into public.meals (
      household_id,
      week_plan_id,
      meal_date,
      meal_slot,
      dish_original,
      dish_zh_hant,
      dish_en,
      notes_original,
      notes_zh_hant,
      notes_en,
      meal_time,
      cooked,
      translation_failed,
      sort_order
    )
    select
      household_id,
      week_plan_id,
      v_target,
      meal_slot,
      dish_original,
      dish_zh_hant,
      dish_en,
      notes_original,
      notes_zh_hant,
      notes_en,
      meal_time,
      false,
      translation_failed,
      sort_order
    from public.meals
    where household_id = p_household_id
      and week_plan_id = p_week_plan_id
      and meal_date = v_source
    order by sort_order, id;
    get diagnostics v_inserted = row_count;
    v_copied := v_copied + v_inserted;
  end loop;

  return v_copied;
end;
$$;

revoke all on function public.copy_week_meals(uuid, uuid, jsonb, boolean) from public, anon, authenticated;
grant execute on function public.copy_week_meals(uuid, uuid, jsonb, boolean) to service_role;
