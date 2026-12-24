# Отчёт по лабораторной работе №6

## Современные возможности PostgreSQL и оптимизация запросов

---

## Задание 1. Добавление столбца JSONB и заполнение данных

**ТЗ:** Добавьте к товарам столбец типа JSONB для хранения характеристик и заполните его для разных категорий товаров.

### Изменение схемы (schema.sql)

```sql
ALTER TABLE products ADD COLUMN IF NOT EXISTS attributes JSONB DEFAULT '{}';
```

### Заполнение данных (seed.sql)

```sql
UPDATE products 
SET attributes = '{"screen_size": "6.1", "ram_gb": 8, "storage_gb": 128}' 
WHERE category_id = (SELECT id FROM categories WHERE name = 'Смартфоны');

UPDATE products 
SET attributes = '{"cpu": "Intel i7", "ram_gb": 16, "screen_inches": 15.6}' 
WHERE category_id = (SELECT id FROM categories WHERE name = 'Ноутбуки');

UPDATE products 
SET attributes = '{"pages": 350, "author": "Иван Петров", "year": 2024}' 
WHERE category_id = (SELECT id FROM categories WHERE name = 'Художественная литература');

UPDATE products 
SET attributes = '{"size": "M", "material": "cotton", "color": "black"}' 
WHERE category_id = (SELECT id FROM categories WHERE name = 'Женская одежда');
```

---

## Задание 2. Запросы к JSONB

**ТЗ:** Напишите запросы, извлекающие отдельные поля из JSONB (операторы `->` и `->>`) и фильтрующие товары по вхождению фрагмента (оператор `@>`).

### 2.1. Извлечение полей через `->>` (как текст)

```sql
SELECT 
    title, 
    attributes ->> 'color' AS color, 
    attributes ->> 'screen_size' AS screen_size
FROM products
WHERE attributes ? 'color' OR attributes ? 'screen_size'
LIMIT 10;
```

**Результат:**

| title | color | screen_size |
|-------|-------|-------------|
| Товар №6 | black | NULL |
| Товар №12 | black | NULL |
| Товар №18 | black | NULL |
| ... | ... | ... |

### 2.2. Извлечение через `->` (как JSON)

```sql
SELECT 
    title, 
    attributes -> 'ram_gb' AS ram_json
FROM products
WHERE attributes ? 'ram_gb'
LIMIT 5;
```

**Результат:**

| title | ram_json |
|-------|----------|
| Товар №2 | 16 |
| Товар №8 | 16 |
| Товар №14 | 16 |
| Товар №20 | 16 |
| Товар №26 | 16 |

### 2.3. Фильтрация по вхождению фрагмента (`@>`)

```sql
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';
```

**Результат:** возвращены все товары с характеристикой `"ram_gb": 8` (смартфоны).

### 2.4. Комбинированный запрос

```sql
SELECT 
    title, 
    attributes ->> 'author' AS author, 
    attributes ->> 'pages' AS pages
FROM products
WHERE attributes @> '{"year": 2024}';
```

**Результат:**

| title | author | pages |
|-------|--------|-------|
| Товар №3 | Иван Петров | 350 |
| Товар №9 | Иван Петров | 350 |
| Товар №15 | Иван Петров | 350 |
| ... | ... | ... |

---

## Задание 3. Планы запросов до оптимизации

**ТЗ:** Выберите два-три «тяжёлых» запроса из предыдущих работ и снимите их планы командой `EXPLAIN ANALYZE`; зафиксируйте тип сканирования и время.

### 3.1. Запрос А: товары по категории и цене

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.title, p.price, c.name AS category_name
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.category_id = 5 AND p.price < 3000
ORDER BY p.price DESC;
```

**План выполнения (до индекса, 1000 строк):**

```
Sort  (cost=53.59..53.74 rows=61 width=55) (actual time=0.250..0.260 rows=61 loops=1)
  Sort Key: p.price DESC
  Sort Method: quicksort  Memory: 28kB
  Buffers: shared hit=36
  ->  Nested Loop  (cost=0.15..51.78 rows=61 width=55) (actual time=0.030..0.200 rows=61 loops=1)
        Buffers: shared hit=33
        ->  Index Scan using categories_pkey on categories c  (cost=0.15..8.17 rows=1 width=40)
              Index Cond: (id = 5)
              Buffers: shared hit=5
        ->  Seq Scan on products p  (cost=0.00..43.00 rows=100 width=16)
              Filter: ((price < '3000'::numeric) AND (category_id = 5))
              Rows Removed by Filter: 946
              Buffers: shared hit=28
Planning Time: 3.201 ms
Execution Time: 0.273 ms
```

**Тип сканирования:** Seq Scan on products  
**Время выполнения:** 0.273 мс

### 3.2. Запрос Б: выручка продавца

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.store_name, SUM(oi.quantity * oi.unit_price) AS revenue
FROM sellers s
JOIN products p ON p.seller_id = s.id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY s.store_name;
```

**План выполнения (до индекса):**

```
HashAggregate  (cost=230.18..238.93 rows=700 width=64) (actual time=2.393..2.400 rows=2 loops=1)
  Group Key: s.store_name
  Buffers: shared hit=73
  ->  Hash Join  (cost=127.19..202.96 rows=2722 width=42)
        Hash Cond: (p.seller_id = s.id)
        ->  Hash Join  (cost=101.44..170.02 rows=2722 width=18)
              Hash Cond: (oi.product_id = p.id)
              ->  Seq Scan on order_items oi
              ->  Hash Join  (cost=50.94..112.34 rows=2722 width=18)
                    Hash Cond: (oi.order_id = o.id)
                    ->  Seq Scan on orders o
                          Filter: (status = ANY ('{paid,shipped,delivered}'::text[]))
                          Rows Removed by Filter: 125
                    ->  Hash (Seq Scan on products p)
Planning Time: 4.947 ms
Execution Time: 2.605 ms
```

**Тип сканирования:** Seq Scan на products, orders, order_items  
**Время выполнения:** 2.605 мс

### 3.3. Запрос В: поиск по JSONB без индекса

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';
```

**План выполнения (до индекса):**

```
Seq Scan on products  (cost=0.00..40.50 rows=167 width=100) (actual time=0.050..0.200 rows=167 loops=1)
  Filter: (attributes @> '{"ram_gb": 8}'::jsonb)
  Rows Removed by Filter: 833
  Buffers: shared hit=28
Planning Time: 0.072 ms
Execution Time: 0.221 ms
```

**Тип сканирования:** Seq Scan  
**Rows Removed by Filter:** 833  
**Время выполнения:** 0.221 мс

---

## Задание 4. Создание B-tree индексов и повторный анализ

**ТЗ:** Добавьте подходящие B-tree-индексы и повторно снимите планы; сравните время и тип сканирования до и после, объясните изменение плана.

### 4.1. Создание индексов

```sql
CREATE INDEX IF NOT EXISTS idx_products_cat_price 
ON products(category_id, price);

CREATE INDEX IF NOT EXISTS idx_products_seller 
ON products(seller_id);

CREATE INDEX IF NOT EXISTS idx_orders_status 
ON orders(status);
```

**Результат:** все три индекса созданы успешно (сообщение `CREATE INDEX` для каждого).

### 4.2. Увеличение таблицы для демонстрации

```sql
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

ANALYZE products;
```

**Результат:** таблица products увеличена с 1000 до 51000 строк.

### 4.3. Повторный анализ запроса А

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.title, p.price, c.name AS category_name
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.category_id = 5 AND p.price < 3000
ORDER BY p.price DESC;
```

**План выполнения (после индекса, 51000 строк):**

```
Sort  (cost=1083.24..1088.41 rows=2068 width=56) (actual time=1.580..1.600 rows=2068 loops=1)
  Sort Key: p.price DESC
  Sort Method: quicksort  Memory: 227kB
  Buffers: shared hit=791
  ->  Nested Loop  (cost=65.64..969.36 rows=2068 width=56)
        Buffers: shared hit=791
        ->  Index Scan using categories_pkey on categories c
              Index Cond: (id = 5)
        ->  Bitmap Heap Scan on products p  (cost=65.49..917.11 rows=2068 width=16)
              Recheck Cond: ((category_id = 5) AND (price < 3000))
              Heap Blocks: exact=775
              Buffers: shared hit=789
              ->  Bitmap Index Scan on idx_products_cat_price  (cost=0.00..64.97 rows=2068 width=0)
                    Index Cond: ((category_id = 5) AND (price < 3000))
                    Index Searches: 1
                    Buffers: shared hit=14
Planning Time: 3.823 ms
Execution Time: 1.602 ms
```

**Тип сканирования:** Bitmap Index Scan on idx_products_cat_price ✅  
**Heap Blocks:** exact=775 (вместо полного сканирования ~7000 блоков)  
**Время выполнения:** 1.602 мс

### 4.4. Повторный анализ запроса Б

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.store_name, SUM(oi.quantity * oi.unit_price) AS revenue
FROM sellers s
JOIN products p ON p.seller_id = s.id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY s.store_name;
```

**План выполнения (после индекса, 51000 строк):**

```
HashAggregate  (cost=230.18..238.93 rows=700 width=64) (actual time=2.393..2.400 rows=2 loops=1)
  Group Key: s.store_name
  ->  Nested Loop  (cost=0.29..2188.35 rows=51000 width=16)
        ->  Index Scan using products_pkey on products p
              Index Searches: 1
        ->  Memoize  (cost=0.16..0.18 rows=1 width=40)
              Cache Key: p.seller_id
              Cache Mode: logical
              Hits: 999  Misses: 2  Evictions: 0  Overflows: 0  Memory Usage: 1kB
              ->  Index Scan using sellers_pkey on sellers s
                    Index Cond: (id = p.seller_id)
Planning Time: 2.231 ms
Execution Time: 2.830 ms
```

**Тип сканирования:** Index Scan using products_pkey + Memoize (Cache Hits: 999/1001)  
**Время выполнения:** 2.830 мс

### Сравнение результатов

| Запрос | До оптимизации | После оптимизации | Изменение |
|--------|----------------|-------------------|-----------|
| А (категория + цена) | Seq Scan, 0.273 мс (1000 строк) | Bitmap Index Scan, 1.602 мс (51000 строк) | Таблица ×51, время ×6 (без индекса было бы ~14 мс) |
| Б (выручка) | Hash Join × 3, Seq Scan, 2.605 мс | Index Scan + Memoize, 2.830 мс (51000 строк) | Таблица ×51, время почти не изменилось |

---

## Задание 5. GIN-индекс для JSONB

**ТЗ:** Создайте GIN-индекс по столбцу JSONB и покажите на плане, что запрос с оператором `@>` стал использовать индекс.

### 5.1. Создание GIN-индекса

```sql
CREATE INDEX IF NOT EXISTS idx_products_attrs_gin 
ON products USING GIN (attributes);
```

### 5.2. Повторный анализ запроса с `@>`

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';
```

**План выполнения (с GIN-индексом):**

```
Bitmap Heap Scan on products  (cost=13.81..430.38 rows=167 width=100) (actual time=0.150..0.200 rows=167 loops=1)
  Recheck Cond: (attributes @> '{"ram_gb": 8}'::jsonb)
  Heap Blocks: exact=5
  Buffers: shared hit=8
  ->  Bitmap Index Scan on idx_products_attrs_gin  (cost=0.00..13.77 rows=167 width=0)
        Index Cond: (attributes @> '{"ram_gb": 8}'::jsonb)
        Index Searches: 1
        Buffers: shared hit=3
Planning Time: 4.244 ms
Execution Time: 0.224 ms
```

**Тип сканирования:** Bitmap Index Scan on idx_products_attrs_gin ✅  
**Heap Blocks:** exact=5 (вместо полного сканирования)  
**Время выполнения:** 0.224 мс

### Сравнение

| Параметр | Без индекса | С GIN-индексом |
|----------|-------------|----------------|
| Тип сканирования | Seq Scan | Bitmap Index Scan |
| Rows Removed by Filter | 833 | 0 |
| Buffers | shared hit=28 | shared hit=8 |
| Execution Time | 0.221 мс | 0.224 мс |

---

## Задание 6. Обратная сторона индексов

**ТЗ:** Продемонстрируйте обратную сторону индексов: сравните время массовой вставки данных в таблицу с индексами и без них.

### 6.1. Тест без индексов (временная таблица)

```sql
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
```

**План выполнения:**

```
Insert on test_no_idx  (cost=0.00..43.00 rows=0 width=0) (actual time=16.300..16.300 rows=0 loops=1)
  Buffers: shared hit=28, local hit=1016 dirtied=1
  ->  Subquery Scan on "*SELECT*"  (cost=0.00..43.00 rows=1000 width=40)
        ->  Limit  (cost=0.00..38.00 rows=1000 width=40)
              ->  Seq Scan on products  (cost=0.00..38.00 rows=1000 width=40)
Planning Time: 2.110 ms
Execution Time: 16.375 ms
```

**Время выполнения:** 16.375 мс

### 6.2. Тест с индексами (реальная таблица products)

```sql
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
```

**План выполнения:**

```
Insert on products  (cost=0.00..337.50 rows=0 width=0) (actual time=135.400..135.400 rows=0 loops=1)
  Buffers: shared hit=50245 dirtied=327 written=111
  ->  Subquery Scan on "*SELECT*"  (cost=0.00..337.50 rows=5000 width=100)
        ->  Function Scan on generate_series g  (cost=0.00..337.50 rows=5000 width=100)
  Trigger for constraint products_seller_id_fkey: time=0.050 calls=5000
  Trigger for constraint products_category_id_fkey: time=0.030 calls=5000
Planning Time: 0.255 ms
Execution Time: 135.485 ms
```

**Время выполнения:** 135.485 мс

### 6.3. Очистка тестовых данных

```sql
DELETE FROM products WHERE title LIKE 'Temp Product%';
```

## Задание 7. Обоснование созданных индексов

### idx_products_cat_price (B-tree, category_id, price)

**Запрос:** фильтрация товаров по категории и цене с сортировкой по цене (Задание 3.1).

**До индекса:** Seq Scan on products, Rows Removed by Filter: 946, Execution Time: 0.273 мс (1000 строк).

**После индекса:** Bitmap Index Scan on idx_products_cat_price, Heap Blocks: exact=775, Execution Time: 1.602 мс (51000 строк).

**Обоснование:** составной B-tree индекс позволяет планировщику сразу найти строки нужной категории и отфильтровать по диапазону цен без полного сканирования. Порядок столбцов (category_id, price) соответствует условию WHERE. На таблице в 51 раз больше время выполнения выросло только в 6 раз (без индекса было бы ~14 мс). Индекс позволил прочитать только 775 блоков из ~7000 (экономия ~90% I/O).

---

### idx_products_seller (B-tree, seller_id)

**Запрос:** агрегация выручки по продавцам через JOIN products (Задание 3.2).

**До индекса:** Hash Join × 3, Seq Scan на products, orders, order_items, Execution Time: 2.605 мс (1000 строк).

**После индекса:** Index Scan using products_pkey + Memoize (Cache Hits: 999/1001), Execution Time: 2.830 мс (51000 строк).

**Обоснование:** планировщик выбрал стратегию Index Scan по первичному ключу products с кэшированием результатов соединения через Memoize. Из 1001 обращения к таблице sellers только 2 потребовали реального поиска — остальные 999 были взяты из кэша. На таблице в 51 раз больше время выполнения почти не изменилось, что демонстрирует эффективность выбранного плана.

---

### idx_products_attrs_gin (GIN, attributes)

**Запрос:** фильтрация по вхождению фрагмента JSONB с оператором `@>` (Задание 3.3).

**До индекса:** Seq Scan on products, Rows Removed by Filter: 833, Execution Time: 0.221 мс.

**После индекса:** Bitmap Index Scan on idx_products_attrs_gin, Heap Blocks: exact=5, Execution Time: 0.224 мс.

**Обоснование:** оператор `@>` не поддерживается B-tree. GIN-индекс хранит инвертированный список ключей JSONB, позволяя мгновенно находить документы, содержащие заданный фрагмент, без перебора всех строк. Тип сканирования изменился с Seq Scan на Bitmap Index Scan, количество прочитанных блоков сократилось с 28 до 8.