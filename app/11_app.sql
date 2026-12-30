-- Create bills and bill items automatically.
CREATE OR REPLACE FUNCTION bill_consultation() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_bill int;
BEGIN
    INSERT INTO bills (consultation_id, issued_at)
    VALUES (NEW.consultation_id, NEW.consulted_at) RETURNING bill_id INTO v_bill;
    INSERT INTO bill_items (bill_id, description, quantity, unit_price)
    SELECT v_bill, 'Consultation fee', 1, dp.consultation_fee
    FROM appointments a JOIN doctors d USING (doctor_id)
    JOIN departments dp USING (department_id)
    WHERE a.appointment_id = NEW.appointment_id;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION bill_medication() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    INSERT INTO bill_items (bill_id, description, quantity, unit_price)
    SELECT b.bill_id, m.name || ' ' || m.strength, NEW.quantity, m.unit_price
    FROM prescriptions p JOIN bills b USING (consultation_id)
    JOIN medications m ON m.medication_id = NEW.medication_id
    WHERE p.prescription_id = NEW.prescription_id;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_bill_consultation ON consultations;
CREATE TRIGGER trg_bill_consultation AFTER INSERT ON consultations
    FOR EACH ROW EXECUTE FUNCTION bill_consultation();
DROP TRIGGER IF EXISTS trg_bill_medication ON prescription_items;
CREATE TRIGGER trg_bill_medication AFTER INSERT ON prescription_items
    FOR EACH ROW EXECUTE FUNCTION bill_medication();
