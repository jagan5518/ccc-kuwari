-- CCC Kuwari: Fee reporting database upgrade
-- Additive only: does not drop tables, columns, policies, or existing rows.
-- Run only after confirming the existing starter schema is present.

begin;

alter table public.fee_records
  add column if not exists fee_type text,
  add column if not exists class_level integer,
  add column if not exists stream text,
  add column if not exists payment_method text,
  add column if not exists transaction_reference text,
  add column if not exists paid_at timestamptz,
  add column if not exists receipt_number text;

-- Constraints are nullable for old records; new app records should populate them.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'fee_records_fee_type_check') then
    alter table public.fee_records add constraint fee_records_fee_type_check
      check (fee_type is null or fee_type in ('admission','course','test'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'fee_records_class_level_check') then
    alter table public.fee_records add constraint fee_records_class_level_check
      check (class_level is null or class_level in (10,11,12));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'fee_records_stream_check') then
    alter table public.fee_records add constraint fee_records_stream_check
      check (stream is null or stream in ('science','arts'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'fee_records_payment_method_check') then
    alter table public.fee_records add constraint fee_records_payment_method_check
      check (payment_method is null or payment_method in ('upi','cash','bank_transfer','other'));
  end if;
end $$;

create index if not exists fee_records_class_stream_type_status_idx
  on public.fee_records (class_level, stream, fee_type, status);
create index if not exists fee_records_student_created_idx
  on public.fee_records (student_id, created_at desc);
create index if not exists fee_records_transaction_reference_idx
  on public.fee_records (transaction_reference)
  where transaction_reference is not null;

comment on column public.fee_records.fee_type is 'admission, course installment, or one-time test fee';
comment on column public.fee_records.class_level is 'Class the payment is for: 10, 11, or 12';
comment on column public.fee_records.stream is 'science or arts where applicable; null for class 10';
comment on column public.fee_records.transaction_reference is 'Reference supplied for admin review; not proof of payment';
comment on column public.fee_records.paid_at is 'Set only after an admin verifies the actual payment';

-- Admin-only detail view. security_invoker ensures underlying table RLS still applies.
create or replace view public.admin_fee_payment_details
with (security_invoker = true) as
select
  f.id as fee_record_id,
  f.student_id,
  p.full_name as student_name,
  p.father_name,
  p.phone,
  coalesce(f.class_level, p.class_level) as class_level,
  f.stream,
  f.fee_type,
  f.amount,
  f.fee_month,
  f.status,
  f.receipt_number,
  f.payment_method,
  f.transaction_reference,
  f.created_at,
  f.paid_at,
  f.verified_at,
  f.verified_by
from public.fee_records f
left join public.profiles p on p.id = f.student_id
where public.is_ccc_admin();

grant select on public.admin_fee_payment_details to authenticated;

-- Summary of payment records. This summarizes submitted records only;
-- students who have not submitted any payment record are not counted as due here.
create or replace view public.admin_fee_payment_summary
with (security_invoker = true) as
select
  class_level,
  stream,
  fee_type,
  count(*) filter (where status = 'paid') as paid_records,
  coalesce(sum(amount) filter (where status = 'paid'), 0) as paid_amount,
  count(*) filter (where status = 'pending') as pending_records,
  coalesce(sum(amount) filter (where status = 'pending'), 0) as pending_amount,
  count(*) filter (where status = 'rejected') as rejected_records
from public.fee_records
where public.is_ccc_admin()
group by class_level, stream, fee_type;

grant select on public.admin_fee_payment_summary to authenticated;

commit;

-- SECURITY NOTES:
-- 1) Keep the service_role key out of the website.
-- 2) A UTR or screenshot is not proof of payment; an admin must verify actual bank credit.
-- 3) Existing rows keep NULL in the new reporting columns until correctly classified.
-- 4) This migration creates database reporting views, not the visual Admin dashboard screen.
-- 5) A complete "students due" count needs a separate fee-obligations schedule for every student.
