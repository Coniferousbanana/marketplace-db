# Отчёт по лабораторной работе №5

## Транзакции, целостность данных и серверная логика


## 1. Задание 1. Демонстрация транзакции

### 1.1 Успешная транзакция с COMMIT

```sql
BEGIN;

INSERT INTO orders (user_id, status, created_at)
VALUES (1, 'new', NOW())
RETURNING id;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT 1201, p.id, 2, p.price
FROM products p
WHERE p.id = 10;

UPDATE stock
SET quantity = quantity - 2
WHERE product_id = 10;

COMMIT;
```

### 1.2 Транзакция с ROLLBACK

```sql
BEGIN;

UPDATE stock
SET quantity = quantity - 100
WHERE product_id = 10;

ROLLBACK;
```

### 1.3 Частичный откат через SAVEPOINT

```sql
BEGIN;

INSERT INTO orders (user_id, status) VALUES (1, 'new') RETURNING id;

SAVEPOINT sp_before_items;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (1202, 10, 1, 5000);

SAVEPOINT sp_before_second_item;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (1202, 99999, 1, 1000);

ROLLBACK TO SAVEPOINT sp_before_items;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (1202, 20, 1, 3000);

COMMIT;
```

---

## 2. Задание 2. Функция атомарного оформления заказа

### Код функции

```sql
CREATE OR REPLACE FUNCTION place_order(
    p_user_id INT,
    p_product_id INT,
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
```

### Проверка существования функции

```sql
SELECT routine_name 
FROM information_schema.routines 
WHERE routine_name = 'place_order';
```

**Результат:**

| routine_name |
|--------------|
| place_order |

### Успешный вызов

```sql
SELECT place_order(1, 10, 2);
```

**Результат:**

| place_order |
|-------------|
| 1212 |

### Ошибочный вызов

```sql
SELECT place_order(1, 10, 99999);
```

**Результат:** ошибка `Недостаточно товара на складе (id=10). Доступно: ..., требуется: 99999`

### Проверка атомарности

```sql
SELECT COUNT(*) 
FROM orders 
WHERE user_id = 1 AND created_at > NOW() - INTERVAL '1 minute';
```

**Результат:**

| count |
|-------|
| 1 |

Заказ с id=1212 создан, ошибочный вызов не оставил частичных изменений — атомарность подтверждена.

---

## 3. Задание 3. Функция расчёта выручки продавца

### Код функции

```sql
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
    SELECT COALESCE(SUM(oi.quantity * oi.unit_price), 0)
    INTO v_total_revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    JOIN products p ON p.id = oi.product_id
    WHERE p.seller_id = p_seller_id
      AND o.status IN ('paid', 'shipped', 'delivered')
      AND o.created_at::date BETWEEN p_from AND p_to;

    SELECT COUNT(DISTINCT o.id)
    INTO v_orders_count
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    JOIN products p ON p.id = oi.product_id
    WHERE p.seller_id = p_seller_id
      AND o.status IN ('paid', 'shipped', 'delivered')
      AND o.created_at::date BETWEEN p_from AND p_to;

    IF v_orders_count > 0 THEN
        v_avg_check := v_total_revenue / v_orders_count;
    ELSE
        v_avg_check := 0;
    END IF;

    RAISE NOTICE 'Продавец id=%: выручка=%, заказов=%, средний чек=%',
        p_seller_id, v_total_revenue, v_orders_count, v_avg_check;

    RETURN v_total_revenue;
END;
$$ LANGUAGE plpgsql;
```

### Вызов функции

```sql
SELECT get_seller_revenue(1, '2026-01-01', '2026-12-31');
```

**Результат:**

| get_seller_revenue |
|--------------------|
| 114539005.56 |

### Ручной подсчёт для сравнения

```sql
SELECT SUM(oi.quantity * oi.unit_price)
FROM orders o
JOIN order_items oi ON oi.order_id = o.id
JOIN products p ON p.id = oi.product_id
WHERE p.seller_id = 1 AND o.status IN ('paid', 'shipped', 'delivered');
```

**Результат:**

| sum |
|-----|
| 114539005.56 |

Значения совпадают — функция работает корректно.

---

## 4. Задание 4. Триггер аудита изменения цен

### Код функции и триггера

```sql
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

DROP TRIGGER IF EXISTS trg_log_price_change ON products;

CREATE TRIGGER trg_log_price_change
    BEFORE UPDATE ON products
    FOR EACH ROW
    EXECUTE FUNCTION log_price_change();
```

### Проверка работы триггера

```sql
SELECT id, price FROM products WHERE id = 10;
```

**Результат:**

| id | price |
|----|-------|
| 10 | 9999.99 |

```sql
UPDATE products SET price = 9999.99 WHERE id = 10;

SELECT * FROM price_change_log ORDER BY id DESC LIMIT 1;
```

**Результат:**

| id | product_id | old_price | new_price | changed_at | changed_by |
|----|------------|-----------|-----------|------------|------------|
| 2 | 10 | 8516.29 | 9999.99 | 2026-12-04 15:15:40.647305 | marketplace_admin |

Запись в журнале появляется автоматически при каждом изменении цены.

---

## 5. Задание 5. Триггер пересчёта рейтинга товара

### Код функции и триггеров

```sql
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
```

### Проверка работы триггера (в транзакции с откатом)

```sql
BEGIN;

DELETE FROM reviews WHERE product_id = 10 AND user_id IN (3, 4);

SELECT id, title, rating FROM products WHERE id = 10;

INSERT INTO reviews (product_id, user_id, score, comment)
VALUES (10, 3, 5, 'Отличный товар!');

SELECT id, title, rating FROM products WHERE id = 10;

INSERT INTO reviews (product_id, user_id, score, comment)
VALUES (10, 4, 3, 'Нормально');

SELECT id, title, rating FROM products WHERE id = 10;

DELETE FROM reviews WHERE product_id = 10 AND user_id = 3;

SELECT id, title, rating FROM products WHERE id = 10;

ROLLBACK;
```

**Результаты:**

| id | title | rating |
|----|-------|--------|
| 10 | Товар №10 | 4.00 |

| id | title | rating |
|----|-------|--------|
| 10 | Товар №10 | 4.33 |

| id | title | rating |
|----|-------|--------|
| 10 | Товар №10 | 4.00 |

| id | title | rating |
|----|-------|--------|
| 10 | Товар №10 | 3.67 |

Рейтинг автоматически пересчитывается при добавлении и удалении отзывов. После `ROLLBACK` база возвращается к исходному состоянию.

---

## 6. Задание 6. Обоснование размещения логики

### Логику целесообразно размещать в базе данных, если:

1. **Она критична для целостности данных.** Пример: функция `place_order` из задания 2. Если логика оформления заказа будет в приложении, то при сбое между созданием заказа и уменьшением остатка возникнет "половинчатое" состояние. В базе атомарность гарантирована транзакцией.

2. **Правило должно применяться единообразно независимо от клиента.** Пример: триггер аудита цен (задание 4). Неважно, кто меняет цену — веб-интерфейс, мобильное приложение или администратор через psql — запись в журнал будет создана всегда. Если бы логика была в приложении, прямой UPDATE через SQL-клиент обошёл бы аудит.

3. **Вычисления выполняются близко к данным.** Пример: функция `get_seller_revenue` (задание 3). Считать агрегаты на стороне СУБД эффективнее, чем передавать тысячи строк в приложение и считать там.

4. **Нужно поддерживать денормализованные поля.** Пример: триггер рейтинга (задание 5). Пересчёт AVG при каждом изменении отзыва проще и надёжнее делать триггером, чем заботиться об этом в каждом месте приложения, где меняются отзывы.

### Логику целесообразно размещать в приложении, если:

1. **Она зависит от внешнего контекста.** Например, расчёт скидки с учётом промокода, геолокации пользователя, времени суток. Такие данные часто недоступны в БД или их получение из БД неоптимально.

2. **Она часто меняется.** Бизнес-правила (условия акций, алгоритмы рекомендаций) меняются чаще, чем схема БД. Обновлять код приложения проще и безопаснее, чем миграции функций в БД.

3. **Она требует внешних сервисов.** Отправка email, вызов платёжного шлюза, обращение к API доставки — всё это делается в приложении, а не в PL/pgSQL.

4. **Нужна хорошая тестируемость и переносимость.** Код на Python/Java легче покрывать unit-тестами, рефакторить и переносить между СУБД. PL/pgSQL привязывает решение к PostgreSQL.

### Практическое правило

**В базе держат "инварианты"** — правила, нарушение которых делает данные несогласованными (атомарность операций, ограничения целостности, аудит, автопересчёт зависимых полей). **В приложении держат "политики"** — бизнес-правила, которые могут меняться и зависят от внешнего контекста.

В данной лабораторной работе:
- **В базе:** атомарность заказа (функция `place_order`), аудит цен (триггер), пересчёт рейтинга (триггер) — это инварианты.
- **В приложении (гипотетически):** проверка прав пользователя на оформление заказа, расчёт итоговой суммы с учётом промокода, отправка уведомления о заказе — это политики.
