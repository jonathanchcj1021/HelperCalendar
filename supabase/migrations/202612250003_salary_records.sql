-- Monthly helper salary records and private receipt images.
-- Employers manage these through Edge Functions with the service role.

create table public.salary_payments (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  pay_month text not null check (pay_month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
  amount_hkd numeric(10,2) not null check (amount_hkd > 0),
  paid_on date not null,
  note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, pay_month)
);

create table public.salary_receipts (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.salary_payments(id) on delete cascade,
  household_id uuid not null references public.households(id) on delete cascade,
  storage_path text not null unique,
  content_type text not null,
  byte_size integer not null check (byte_size > 0),
  created_at timestamptz not null default now()
);

create index salary_payments_household_month_idx
  on public.salary_payments (household_id, pay_month);

create index salary_receipts_payment_idx
  on public.salary_receipts (payment_id);

alter table public.salary_payments enable row level security;
alter table public.salary_receipts enable row level security;

grant select, insert, update, delete on table
  public.salary_payments,
  public.salary_receipts
to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'salary-receipts',
  'salary-receipts',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/heic', 'image/heif']
)
on conflict (id) do update
set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
