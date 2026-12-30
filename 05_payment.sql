-- Record a payment atomically.
CREATE OR REPLACE FUNCTION record_payment(
    p_bill_id int, p_amount numeric, p_method payment_method,
    p_key uuid, p_user_id int
) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE
    v_balance numeric;
    v_old     payments%ROWTYPE;
    v_id      int;
BEGIN
    IF p_amount IS NULL OR p_amount <= 0 OR p_amount <> round(p_amount, 2) THEN
        RAISE EXCEPTION 'Amount must be positive with at most 2 decimal places';
    END IF;

    -- Lock the bill.
    SELECT balance INTO v_balance FROM bills WHERE bill_id = p_bill_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Bill % does not exist', p_bill_id;
    END IF;

    -- Repeated requests return the original payment.
    SELECT * INTO v_old FROM payments WHERE idempotency_key = p_key;
    IF FOUND THEN
        IF v_old.bill_id <> p_bill_id OR v_old.amount <> p_amount THEN
            RAISE EXCEPTION 'Payment key already used for a different payment';
        END IF;
        RAISE NOTICE 'Duplicate request ignored';
        RETURN v_old.payment_id;
    END IF;

    IF p_amount > v_balance THEN
        RAISE EXCEPTION 'Payment of % is more than the balance of %', p_amount, v_balance;
    END IF;

    INSERT INTO payments (bill_id, received_by, amount, method, idempotency_key)
    VALUES (p_bill_id, p_user_id, p_amount, p_method, p_key)
    RETURNING payment_id INTO v_id;

    UPDATE bills SET amount_paid = amount_paid + p_amount WHERE bill_id = p_bill_id;
    RETURN v_id;
END $$;
