-- Проверка Задание 1
SELECT column_name FROM information_schema.columns 
WHERE table_name = 'products' AND column_name = 'rating';

SELECT table_name FROM information_schema.tables 
WHERE table_name IN ('price_change_log', 'reviews');

-- Проверка Задание 2
SELECT routine_name FROM information_schema.routines 
WHERE routine_name = 'place_order';

-- Успешный вызов
SELECT place_order(1, 10, 2);

-- Ожидается ошибка: недостаточно товара на складе
SELECT place_order(1, 10, 99999);

-- Должно быть 1 (только успешный заказ), а не 2
SELECT COUNT(*) FROM orders WHERE user_id = 1 
  AND created_at > NOW() - INTERVAL '1 minute';

-- Проверка Задание 3
SELECT get_seller_revenue(1, '2026-01-01', '2026-12-31');

SELECT SUM(oi.quantity * oi.unit_price)
FROM orders o
JOIN order_items oi ON oi.order_id = o.id
JOIN products p ON p.id = oi.product_id
WHERE p.seller_id = 1 AND o.status IN ('paid', 'shipped', 'delivered');

-- Проверка Задание 4
SELECT id, price FROM products WHERE id = 10;

UPDATE products SET price = 9999.99 WHERE id = 10;

SELECT * FROM price_change_log ORDER BY id DESC LIMIT 1;

-- Проверка Задание 5
DROP TRIGGER IF EXISTS trg_rating_insert ON reviews;
CREATE TRIGGER trg_rating_insert
    AFTER INSERT ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();

DROP TRIGGER IF EXISTS trg_rating_update ON reviews;
CREATE TRIGGER trg_rating_update
    AFTER UPDATE ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();

DROP TRIGGER IF EXISTS trg_rating_delete ON reviews;
CREATE TRIGGER trg_rating_delete
    AFTER DELETE ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();

-- Очистка старых тестовых отзывов (делает блок идемпотентным)
DELETE FROM reviews WHERE product_id = 10 AND user_id IN (3, 4);

BEGIN;

-- Смотрим рейтинг до изменений
SELECT id, title, rating FROM products WHERE id = 10;

-- Добавляем отзыв
INSERT INTO reviews (product_id, user_id, score, comment)
VALUES (10, 3, 5, 'Отличный товар!');

-- Рейтинг изменился (триггер сработал)
SELECT id, title, rating FROM products WHERE id = 10;

-- Добавляем второй отзыв
INSERT INTO reviews (product_id, user_id, score, comment)
VALUES (10, 4, 3, 'Нормально');

SELECT id, title, rating FROM products WHERE id = 10;

-- Удаляем первый
DELETE FROM reviews WHERE product_id = 10 AND user_id = 3;

SELECT id, title, rating FROM products WHERE id = 10;

-- Откатываем все изменения — база возвращается к исходному состоянию
ROLLBACK;