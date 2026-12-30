-- Transaction demo; the final error is intentional.
-- Choose an unpaid bill and add a GH₵1200 procedure.
DROP TABLE IF EXISTS pg_temp.demo_state;
CREATE TEMP TABLE demo_state AS
SELECT bill_id,
       gen_random_uuid() AS key1,
       gen_random_uuid() AS key2
FROM bills
WHERE amount_paid = 0
ORDER BY bill_id DESC
LIMIT 1;

INSERT INTO bill_items (bill_id, description, quantity, unit_price)
SELECT bill_id, 'Demo: minor procedure', 1, 1200 FROM demo_state;

-- 1. Commit a GH₵500 payment
SELECT total_amount, amount_paid, balance
FROM bills b JOIN demo_state s USING (bill_id);
BEGIN;
SELECT record_payment(s.bill_id, 500, 'momo', s.key1, 1)
FROM demo_state s;
COMMIT;
SELECT total_amount, amount_paid, balance
FROM bills b JOIN demo_state s USING (bill_id);

-- 2. Repeat the payment key; no additional charge
SELECT record_payment(s.bill_id, 500, 'momo', s.key1, 1)
FROM demo_state s;
SELECT amount_paid, balance
FROM bills b JOIN demo_state s USING (bill_id);

-- 3. Roll back a GH₵100 payment
BEGIN;
SELECT record_payment(s.bill_id, 100, 'cash', s.key2, 1)
FROM demo_state s;
SELECT amount_paid, balance
FROM bills b JOIN demo_state s USING (bill_id);
ROLLBACK;
SELECT amount_paid, balance
FROM bills b JOIN demo_state s USING (bill_id);

-- 4. Atomicity: the failed update rolls back the insert too
BEGIN;
INSERT INTO payments (bill_id, received_by, amount, method, idempotency_key)
SELECT bill_id, 1, 99999, 'cash', gen_random_uuid() FROM demo_state;
-- The overpayment causes this update to fail.
UPDATE bills b SET amount_paid = amount_paid + 99999
FROM demo_state s
WHERE b.bill_id = s.bill_id;
ROLLBACK;
SELECT count(*) AS payments_on_bill, sum(p.amount) AS total_paid
FROM payments p JOIN demo_state s USING (bill_id);
