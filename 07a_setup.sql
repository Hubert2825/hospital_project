-- Prepare an unpaid bill for the two-user test.
DROP TABLE IF EXISTS demo_bill;
CREATE TABLE demo_bill AS
    SELECT bill_id FROM bills WHERE amount_paid = 0 AND total_amount < 800 ORDER BY bill_id LIMIT 1;
INSERT INTO bill_items (bill_id, description, quantity, unit_price)
SELECT b.bill_id, 'Demo: procedure', 1, 800 - b.balance FROM bills b JOIN demo_bill USING (bill_id);
