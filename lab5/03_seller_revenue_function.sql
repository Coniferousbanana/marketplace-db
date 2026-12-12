CREATE OR REPLACE FUNCTION get_seller_revenue(
    p_seller_id INT,
    p_from DATE,          
    p_to DATE
)
RETURNS NUMERIC(15,2) AS $$
DECLARE
    v_total_revenue NUMERIC(15,2);
    v_orders_count INT;
    v_avg_check NUMERIC(15,2);
BEGIN
    -- Считаем общую выручку продавца за период
    SELECT COALESCE(SUM(oi.quantity * oi.unit_price), 0)
    INTO v_total_revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    JOIN products p ON p.id = oi.product_id
    WHERE p.seller_id = p_seller_id
      AND o.status IN ('paid', 'shipped', 'delivered')
      AND o.created_at::date BETWEEN p_from AND p_to;

    -- Считаем количество заказов
    SELECT COUNT(DISTINCT o.id)
    INTO v_orders_count
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    JOIN products p ON p.id = oi.product_id
    WHERE p.seller_id = p_seller_id
      AND o.status IN ('paid', 'shipped', 'delivered')
      AND o.created_at::date BETWEEN p_from AND p_to;

    -- Вычисляем средний чек (защита от деления на ноль)
    IF v_orders_count > 0 THEN
        v_avg_check := v_total_revenue / v_orders_count;
    ELSE
        v_avg_check := 0;
    END IF;

    -- Выводим сводку в консоль (для отладки)
    RAISE NOTICE 'Продавец id=%: выручка=%, заказов=%, средний чек=%',
        p_seller_id, v_total_revenue, v_orders_count, v_avg_check;

    -- Возвращаем выручку как основной результат
    RETURN v_total_revenue;
END;
$$ LANGUAGE plpgsql;