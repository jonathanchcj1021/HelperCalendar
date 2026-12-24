-- Edge Functions write through PostgREST with the service role.
-- These tables were created without the usual table grants, so service_role
-- cannot SELECT or INSERT. RLS stays enabled and anon/authenticated still
-- have no table privileges.

grant usage on schema public to service_role;

grant select, insert, update, delete on table
  public.households,
  public.sessions,
  public.week_plans,
  public.tasks,
  public.task_completions,
  public.meals,
  public.notes,
  public.join_attempts
to service_role;
