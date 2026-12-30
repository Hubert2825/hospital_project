-- User B: run after User A; its GH₵500 payment should be rejected.
SELECT clock_timestamp() AS b_started;
SELECT record_payment(d.bill_id, 500, 'cash', gen_random_uuid(), 2)
FROM demo_bill d;
SELECT clock_timestamp() AS b_finished, b.amount_paid, b.balance
FROM bills b JOIN demo_bill d USING (bill_id);
