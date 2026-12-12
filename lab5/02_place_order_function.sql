CREATE OR REPLACE FUNCTION place_order(
    p_user_id INT,          -- было BIGINT
    p_product_id INT,       -- было BIGINT
    p_quantity INT
)
RETURNS BIGINT AS $$
DECLARE
    v_order_id BIGINT;
    v_price NUMERIC(12,2);
    v_stock INT;
BEGIN
    SELECT price INTO v_price
    FROM products
    WHERE id = p_product_id;

    IF v_price IS NULL THEN
        RAISE EXCEPTION 'Товар с id=% не найден', p_product_id;
    END IF;

    SELECT quantity INTO v_stock
    FROM stock
    WHERE product_id = p_product_id;

    IF v_stock IS NULL OR v_stock < p_quantity THEN
        RAISE EXCEPTION 'Недостаточно товара на складе (id=%). Доступно: %, требуется: %',
            p_product_id, COALESCE(v_stock, 0), p_quantity;
    END IF;

    INSERT INTO orders (user_id, status, created_at)
    VALUES (p_user_id, 'new', NOW())
    RETURNING id INTO v_order_id;

    INSERT INTO order_items (order_id, product_id, quantity, unit_price)
    VALUES (v_order_id, p_product_id, p_quantity, v_price);

    UPDATE stock
    SET quantity = quantity - p_quantity
    WHERE product_id = p_product_id;

    RETURN v_order_id;
END;
$$ LANGUAGE plpgsql;

--SELECT routine_name
FROM information_schema.routines 
WHERE routine_name = 'place_order';

SELECT place_order(1, 10, 2);

