-- User A: run this first, then run User B.
BEGIN;
SELECT record_payment(d.bill_id, 500, 'momo', gen_random_uuid(), 1)
FROM demo_bill d;
-- User A has locked the bill. Waiting 15 seconds before COMMIT.
SELECT pg_sleep(15);
COMMIT;
SELECT clock_timestamp() AS a_committed, b.amount_paid, b.balance
FROM bills b JOIN demo_bill d USING (bill_id);
