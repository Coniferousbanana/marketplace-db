-- Триггерная функция: пересчитывает средний рейтинг товара
CREATE OR REPLACE FUNCTION refresh_product_rating()
RETURNS TRIGGER AS $$
DECLARE
    v_product_id BIGINT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_product_id := OLD.product_id;
    ELSE
        v_product_id := NEW.product_id;
    END IF;

    UPDATE products
    SET rating = COALESCE(
        (SELECT AVG(score)::NUMERIC(3,2) 
         FROM reviews 
         WHERE product_id = v_product_id),
        0
    )
    WHERE id = v_product_id;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    ELSE
        RETURN NEW;
    END IF;
END;
$$ LANGUAGE plpgsql;

-- Идемпотентность: удаляем триггеры, если они уже существуют
DROP TRIGGER IF EXISTS trg_rating_insert ON reviews;
DROP TRIGGER IF EXISTS trg_rating_update ON reviews;
DROP TRIGGER IF EXISTS trg_rating_delete ON reviews;

-- Создаём три триггера
CREATE TRIGGER trg_rating_insert
    AFTER INSERT ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();

CREATE TRIGGER trg_rating_update
    AFTER UPDATE ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();

CREATE TRIGGER trg_rating_delete
    AFTER DELETE ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();