-- Начало транзакции
BEGIN;

-- Шаг 1: Создаём заказ для пользователя с id = 1
INSERT INTO orders (user_id, status, created_at)
VALUES (1, 'new', NOW())
RETURNING id;
-- Запомним полученный id (например, 1201)

-- Шаг 2: Добавляем позицию заказа — товар id=10, количество 2 штуки
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT 1201, p.id, 2, p.price
FROM products p
WHERE p.id = 10;

-- Шаг 3: Уменьшаем остаток на складе на 2
UPDATE stock
SET quantity = quantity - 2
WHERE product_id = 10;

-- Шаг 4: Проверяем, что остаток не стал отрицательным
-- (если стал — делаем ROLLBACK, иначе COMMIT)
-- Для демонстрации считаем, что всё ок:
COMMIT;

-- Проверяем результат: заказ создан, остаток уменьшен
SELECT id, user_id, status FROM orders WHERE id = 1201;
SELECT product_id, quantity FROM stock WHERE product_id = 10;

BEGIN;

-- Смотрим текущий остаток
SELECT quantity FROM stock WHERE product_id = 10;
-- Допустим, там 5 штук

-- Пытаемся списать 100 штук (заведомо больше, чем есть)
UPDATE stock
SET quantity = quantity - 100
WHERE product_id = 10;

-- Проверяем: остаток стал отрицательным — это недопустимо!
-- Отменяем всю транзакцию
ROLLBACK;

-- Проверяем: остаток вернулся к исходному значению
SELECT product_id, quantity FROM stock WHERE product_id = 10;
-- Значение должно быть таким же, как до BEGIN

BEGIN;

-- Шаг 1: Создаём заказ
INSERT INTO orders (user_id, status) VALUES (1, 'new') RETURNING id;
-- Допустим, id = 1202

-- Создаём точку сохранения
SAVEPOINT sp_before_items;

-- Шаг 2: Добавляем первую позицию (успешно)
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (1202, 10, 1, 5000);

-- Создаём ещё одну точку
SAVEPOINT sp_before_second_item;

-- Шаг 3: Пытаемся добавить вторую позицию с некорректным товаром
-- (например, товара с id=99999 не существует — нарушится FK)
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (1202, 99999, 1, 1000);
-- Эта команда упадёт с ошибкой

-- Откатываемся к точке перед второй позицией
ROLLBACK TO SAVEPOINT sp_before_items;

-- Добавляем корректную вторую позицию
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (1202, 20, 1, 3000);

-- Фиксируем транзакцию
COMMIT;