-- СЕКЦИЯ 1: Запросы к JSONB (Задание 2)

-- 1.1. Извлечение полей через ->> (как текст)
SELECT 
    title, 
    attributes ->> 'color' AS color, 
    attributes ->> 'screen_size' AS screen_size
FROM products
WHERE attributes ? 'color' OR attributes ? 'screen_size'
LIMIT 10;

-- 1.2. Извлечение через -> (как JSON)
SELECT 
    title, 
    attributes -> 'ram_gb' AS ram_json
FROM products
WHERE attributes ? 'ram_gb'
LIMIT 5;

-- 1.3. Фильтрация по вхождению фрагмента (@>)
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';

-- 1.4. Комбинированный запрос
SELECT 
    title, 
    attributes ->> 'author' AS author, 
    attributes ->> 'pages' AS pages
FROM products
WHERE attributes @> '{"year": 2024}';



-- СЕКЦИЯ 2: Планы запросов ДО оптимизации (Задание 3)
-- Запускать ПО ОДНОМУ запросу, чтобы видеть результат

-- 2.1. Запрос А: товары по категории и цене
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.title, p.price, c.name AS category_name
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.category_id = 5 AND p.price < 3000
ORDER BY p.price DESC;

-- 2.2. Запрос Б: выручка продавца
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.store_name, SUM(oi.quantity * oi.unit_price) AS revenue
FROM sellers s
JOIN products p ON p.seller_id = s.id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY s.store_name;

-- 2.3. Запрос В: поиск по JSONB без индекса
EXPLAIN (ANALYZE, BUFFERS)
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';


-- СЕКЦИЯ 3: Создание B-tree индексов (Задание 4)
-- Запускать целиком

-- Составной индекс для запроса А (категория + цена)
CREATE INDEX IF NOT EXISTS idx_products_cat_price 
ON products(category_id, price);

-- Индекс по внешнему ключу для запроса Б
CREATE INDEX IF NOT EXISTS idx_products_seller 
ON products(seller_id);

-- Индекс по статусу заказа (ускорит фильтр в запросе Б)
CREATE INDEX IF NOT EXISTS idx_orders_status 
ON orders(status);


-- СЕКЦИЯ 3.5: Увеличение таблицы для демонстрации индексов
-- Запускать ОДИН раз перед Секцией 4

-- Добавляем 50000 временных строк
INSERT INTO products (seller_id, category_id, title, description, price, is_active, created_at, attributes)
SELECT 
    (random() * 1 + 1)::int,
    (random() * 8 + 1)::int,
    'Temp Product ' || g,
    'Description for temp product ' || g,
    (random() * 9000 + 100)::numeric(12,2),
    true,
    NOW(),
    '{}'::jsonb
FROM generate_series(1, 50000) g;

-- Обновляем статистику для планировщика
ANALYZE products;

-- СЕКЦИЯ 4: Планы запросов ПОСЛЕ оптимизации (Задание 4)
-- Запускать ПО ОДНОМУ запросу и сравнивать с Секцией 2

-- 4.1. Запрос А (должен использовать idx_products_cat_price)
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.title, p.price, c.name AS category_name
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.category_id = 5 AND p.price < 3000
ORDER BY p.price DESC;

-- 4.2. Запрос Б (должен использовать idx_products_seller)
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.store_name, SUM(oi.quantity * oi.unit_price) AS revenue
FROM sellers s
JOIN products p ON p.seller_id = s.id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY s.store_name;


-- Очистка временных данных
DELETE FROM products WHERE title LIKE 'Temp Product%';
ANALYZE products;

-- СЕКЦИЯ 5: GIN-индекс для JSONB (Задание 5)

-- 5.1. Создание GIN-индекса
CREATE INDEX IF NOT EXISTS idx_products_attrs_gin 
ON products USING GIN (attributes);

-- 5.2. Повторный анализ запроса с @>
-- Должен появиться Bitmap Index Scan на GIN-индексе
EXPLAIN (ANALYZE, BUFFERS)
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';


-- СЕКЦИЯ 6: Обратная сторона индексов (Задание 6)
-- Запускать в ОТДЕЛЬНОМ Query Tool, чтобы видеть \timing

-- 6.1. Тест БЕЗ индексов (временная таблица без индексов)
CREATE TEMP TABLE test_no_idx (
    id BIGINT,
    seller_id INT,
    category_id INT,
    title TEXT,
    price NUMERIC(12,2)
);

EXPLAIN ANALYZE
INSERT INTO test_no_idx
SELECT id, seller_id, category_id, title, price
FROM products
LIMIT 5000;

DROP TABLE test_no_idx;

-- 6.2. Тест С индексами (реальная таблица products)
-- Сначала очистим старые тестовые данные
DELETE FROM products WHERE title LIKE 'Temp Product%';

EXPLAIN ANALYZE
INSERT INTO products (seller_id, category_id, title, description, price, is_active, created_at, attributes)
SELECT 
    (random() * 1 + 1)::int,
    (random() * 8 + 1)::int,
    'Temp Product ' || g,
    'Description ' || g,
    (random() * 9000 + 100)::numeric(12,2),
    true,
    NOW(),
    '{}'::jsonb
FROM generate_series(1, 5000) g;


-- ============================================================
-- СЕКЦИЯ 7: Очистка (опционально)
-- Удалить тестовые данные после проверки
-- ============================================================

-- DELETE FROM products WHERE id > 1000;
-- DROP INDEX IF EXISTS idx_products_cat_price;
-- DROP INDEX IF EXISTS idx_products_seller;
-- DROP INDEX IF EXISTS idx_orders_status;
-- DROP INDEX IF EXISTS idx_products_attrs_gin;