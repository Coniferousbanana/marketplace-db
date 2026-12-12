-- Триггерная функция: записывает изменение цены в журнал
CREATE OR REPLACE FUNCTION log_price_change()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.price IS DISTINCT FROM NEW.price THEN
        INSERT INTO price_change_log (product_id, old_price, new_price, changed_at, changed_by)
        VALUES (
            NEW.id,
            OLD.price,
            NEW.price,
            NOW(),
            current_user
        );
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Идемпотентность: удаляем триггер, если он уже существует
DROP TRIGGER IF EXISTS trg_log_price_change ON products;

-- Создаём триггер
CREATE TRIGGER trg_log_price_change
    BEFORE UPDATE ON products
    FOR EACH ROW
    EXECUTE FUNCTION log_price_change();