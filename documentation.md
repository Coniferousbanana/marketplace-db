# Математические основы баз данных
**Автор работы: Холоднов Иван, группа БВТ2502**
# Документация проекта «Маркетплейс»

## Введение

Проект представляет собой реляционную базу данных маркетплейса, разработанную в PostgreSQL 18. База поддерживает полный цикл электронной коммерции: каталог товаров с иерархическими категориями, корзину пользователя, оформление заказов, оплату, доставку и отзывы. Проект демонстрирует применение нормализации, серверной логики (функции и триггеры на PL/pgSQL), современных возможностей PostgreSQL (JSONB, GIN-индексы) и методов оптимизации запросов.

---

## Описание предметной области

Маркетплейс — это площадка, где продавцы размещают товары, а покупатели их выбирают, оплачивают и получают с доставкой. Ключевые сущности:

- **Пользователи** — покупатели и продавцы (разделение через роль).
- **Продавцы** — юридические лица, владеющие магазинами.
- **Категории** — иерархическая структура (электроника → смартфоны).
- **Товары** — карточки с ценой, описанием, характеристиками (JSONB) и рейтингом.
- **Склад** — остатки товаров.
- **Корзина** — временный набор товаров перед заказом.
- **Заказ** — оформленная покупка со статусом жизненного цикла.
- **Платёж** — факт оплаты заказа.
- **Доставка** — факт отправки по адресу.
- **Отзывы** — оценки товаров покупателями.

---

## Схема базы данных

## Схема базы данных

### ER-диаграмма

![ER-диаграмма базы данных маркетплейса](er-diagram_of_DB.drawio.png)

Схема включает 14 таблиц и спроектирована в третьей нормальной форме.
Центральная сущность — `users`, от которой расходятся связи к покупателям
(`orders`, `carts`, `addresses`, `reviews`) и продавцам (`sellers`).
Товары (`products`) связаны с продавцом, категорией, складом, позициями
корзины и заказа, отзывами и журналом изменения цен.

### Ключевые связи

| От | К | Тип | ON DELETE | Смысл |
|----|---|-----|-----------|-------|
| users | sellers | 1:1 | CASCADE | Продавец — это пользователь с ролью seller |
| users | carts | 1:1 | CASCADE | У покупателя одна корзина |
| users | orders | 1:N | CASCADE | Покупатель делает много заказов |
| users | addresses | 1:N | CASCADE | У покупателя много адресов |
| users | reviews | 1:N | CASCADE | Покупатель пишет отзывы |
| sellers | products | 1:N | RESTRICT | Товары нельзя удалять, пока есть продавец |
| categories | products | 1:N | RESTRICT | Товар принадлежит категории |
| categories | categories | 1:N | RESTRICT | Иерархия через parent_id |
| products | stock | 1:1 | CASCADE | Остаток привязан к товару |
| products | cart_items | 1:N | CASCADE | Позиции корзины |
| products | order_items | 1:N | RESTRICT | Позиции заказа (история) |
| products | reviews | 1:N | CASCADE | Отзывы о товаре |
| products | price_change_log | 1:N | — | Аудит цен (логическая ссылка, без FK) |
| orders | order_items | 1:N | CASCADE | Позиции заказа |
| orders | payments | 1:N | CASCADE | Платежи по заказу |
| orders | deliveries | 1:1 | CASCADE | Одна доставка на заказ |
| deliveries | addresses | N:1 | RESTRICT | Доставка по адресу |

### Примечание к price_change_log

В таблице аудита `product_id` сознательно не объявлен жёстким внешним
ключом. Это позволяет журналу переживать удаление товара: история цен
остаётся как доказательство операций даже после того, как карточка
товара удалена. На диаграмме связь показана как логическая (many-to-one
без каскадного удаления).

### Нормализация и третья нормальная форма

Схема спроектирована в **третьей нормальной форме (3НФ)**:

1. **1НФ:** все атрибуты атомарны. Характеристики товаров, которые различаются по категориям (диагональ у смартфонов, автор у книг), вынесены в JSONB-столбец `attributes`, чтобы не создавать десятки NULL-столбцов.
2. **2НФ:** все неключевые атрибуты полностью зависят от первичного ключа. Нет частичных зависимостей — составные первичные ключи (`order_items`, `cart_items`) используются только там, где это действительно необходимо.
3. **3НФ:** нет транзитивных зависимостей. Например, цена товара хранится в `products`, а в `order_items` сохраняется снимок `unit_price` на момент покупки — это не нарушение 3НФ, а осознанная денормализация для исторической точности.

### Осознанные отступления от 3НФ

| Поле | Почему денормализовано | Как поддерживается |
|------|------------------------|---------------------|
| `products.rating` | Средний рейтинг вычисляется по всем отзывам — тяжёлый агрегат при каждом просмотре каталога | Триггер `refresh_product_rating` пересчитывает при INSERT/UPDATE/DELETE в `reviews` |
| `order_items.unit_price` | Цена товара может меняться; заказ должен фиксировать цену на момент покупки | Заполняется при создании заказа из `products.price` |
| `orders.total_amount` | Сумма заказа = SUM по позициям; пересчитывать каждый раз дорого | Обновляется триггером/функцией после изменения `order_items` |
| `price_change_log` | Аудит истории цен — отдельная таблица, не нарушает 3НФ, но переживает удаление товара | Триггер `log_price_change` на `products` |

---

## Словарь данных

### users

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Уникальный идентификатор |
| full_name | TEXT | NOT NULL | ФИО или название организации |
| email | TEXT | NOT NULL, UNIQUE | Логин и контакт |
| phone | TEXT | — | Телефон (опционально) |
| role | TEXT | NOT NULL, DEFAULT 'buyer' | Роль: buyer / seller |
| created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата регистрации |

### sellers

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Идентификатор продавца |
| user_id | BIGINT | NOT NULL, UNIQUE, FK→users ON DELETE CASCADE | Связь с пользователем |
| store_name | TEXT | NOT NULL, UNIQUE | Название магазина |
| description | TEXT | — | Описание магазина |
| created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата создания |

### categories

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Идентификатор категории |
| parent_id | BIGINT | FK→categories ON DELETE RESTRICT | Родительская категория (NULL для корневых) |
| name | TEXT | NOT NULL, UNIQUE | Название |

Иерархия: Электроника → Смартфоны, Ноутбуки; Книги → Художественная, Техническая; Одежда → Мужская, Женская.

### products

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Идентификатор товара |
| seller_id | BIGINT | NOT NULL, FK→sellers ON DELETE RESTRICT | Продавец |
| category_id | BIGINT | NOT NULL, FK→categories | Категория |
| title | TEXT | NOT NULL | Название |
| description | TEXT | — | Описание |
| price | NUMERIC(12,2) | NOT NULL, CHECK > 0 | Цена |
| is_active | BOOLEAN | NOT NULL, DEFAULT TRUE | Активен ли товар |
| attributes | JSONB | NOT NULL, DEFAULT '{}' | Характеристики (лаба 6) |
| rating | NUMERIC(3,2) | NOT NULL, DEFAULT 0 | Средний рейтинг (лаба 5) |
| created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата создания |

### stock

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| product_id | BIGINT | PK, FK→products ON DELETE CASCADE | Товар |
| quantity | INTEGER | NOT NULL, DEFAULT 0, CHECK ≥ 0 | Остаток |
| updated_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата обновления |

### carts и cart_items

| Таблица | Поле | Тип | Ограничения | Описание |
|---------|------|-----|-------------|----------|
| carts | id | BIGINT | PK, IDENTITY | Идентификатор корзины |
| carts | user_id | BIGINT | NOT NULL, UNIQUE, FK→users ON DELETE CASCADE | Владелец |
| carts | created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата создания |
| cart_items | cart_id | BIGINT | PK, FK→carts ON DELETE CASCADE | Корзина |
| cart_items | product_id | BIGINT | PK, FK→products ON DELETE CASCADE | Товар |
| cart_items | quantity | INTEGER | NOT NULL, CHECK > 0 | Количество |

### orders и order_items

| Таблица | Поле | Тип | Ограничения | Описание |
|---------|------|-----|-------------|----------|
| orders | id | BIGINT | PK, IDENTITY | Идентификатор заказа |
| orders | user_id | BIGINT | NOT NULL, FK→users ON DELETE CASCADE | Покупатель |
| orders | status | TEXT | NOT NULL, DEFAULT 'new' | new / paid / shipped / delivered |
| orders | total_amount | NUMERIC(12,2) | NOT NULL, DEFAULT 0 | Сумма заказа |
| orders | created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата создания |
| order_items | order_id | BIGINT | PK, FK→orders ON DELETE CASCADE | Заказ |
| order_items | product_id | BIGINT | PK, FK→products ON DELETE RESTRICT | Товар |
| order_items | quantity | INTEGER | NOT NULL, CHECK > 0 | Количество |
| order_items | unit_price | NUMERIC(12,2) | NOT NULL, CHECK > 0 | Цена на момент покупки |

### payments

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Идентификатор платежа |
| order_id | BIGINT | NOT NULL, FK→orders ON DELETE CASCADE | Заказ |
| amount | NUMERIC(12,2) | NOT NULL, CHECK > 0 | Сумма |
| status | TEXT | NOT NULL, DEFAULT 'pending' | pending / success |
| paid_at | TIMESTAMPTZ | — | Дата оплаты |

### reviews

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Идентификатор отзыва |
| user_id | BIGINT | NOT NULL, FK→users ON DELETE CASCADE | Автор |
| product_id | BIGINT | NOT NULL, FK→products ON DELETE CASCADE | Товар |
| score | INTEGER | NOT NULL, CHECK 1–5 | Оценка |
| comment | TEXT | — | Текст отзыва |
| created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | Дата |
| UNIQUE | (user_id, product_id) | — | Один отзыв на товар от пользователя |

### addresses и deliveries

| Таблица | Поле | Тип | Ограничения | Описание |
|---------|------|-----|-------------|----------|
| addresses | id | BIGINT | PK, IDENTITY | Идентификатор адреса |
| addresses | user_id | BIGINT | NOT NULL, FK→users ON DELETE CASCADE | Владелец |
| addresses | city | TEXT | NOT NULL | Город |
| addresses | street | TEXT | NOT NULL | Улица |
| addresses | house | TEXT | NOT NULL | Дом |
| addresses | apartment | TEXT | — | Квартира |
| deliveries | id | BIGINT | PK, IDENTITY | Идентификатор доставки |
| deliveries | order_id | BIGINT | NOT NULL, UNIQUE, FK→orders ON DELETE CASCADE | Заказ |
| deliveries | address_id | BIGINT | NOT NULL, FK→addresses ON DELETE RESTRICT | Адрес |
| deliveries | delivery_status | TEXT | NOT NULL, DEFAULT 'processing' | pending / processing / in_transit / delivered |
| deliveries | delivery_date | TIMESTAMPTZ | — | Дата доставки |

### price_change_log

| Поле | Тип | Ограничения | Описание |
|------|-----|-------------|----------|
| id | BIGINT | PK, IDENTITY | Идентификатор записи |
| product_id | BIGINT | NOT NULL | Товар (логическая ссылка) |
| old_price | NUMERIC(12,2) | — | Старая цена |
| new_price | NUMERIC(12,2) | — | Новая цена |
| changed_at | TIMESTAMPTZ | DEFAULT now() | Дата изменения |
| changed_by | TEXT | DEFAULT current_user | Кто изменил |

**Почему нет жёсткого FK:** таблица аудита должна переживать удаление товара. Если товар удалён, история его цен остаётся как доказательство операций. Это стандартная практика для audit log.

---

## Наполнение данными

База наполняется скриптом `seed.sql` при первом запуске контейнера. Объёмы:

| Таблица | Строк | Источник |
|---------|-------|----------|
| users | 8 | 2 продавца + 6 покупателей |
| sellers | 2 | «Универсам Маркет», «АшанГипермаркет» |
| categories | 9 | 3 корневые + 6 дочерних |
| products | 1000 | Сгенерированы циклично по категориям и продавцам |
| stock | 1000 | Случайные остатки 10–510 |
| addresses | 7 | По одному на покупателя (у первого — два) |
| carts | 4 | У покупателей 1, 4, 5, 6 |
| cart_items | ~12 | Случайный набор товаров |
| orders | 1200 | Случайные покупатели, статусы, даты за 90 дней |
| order_items | ~3000 | 1–4 позиции на заказ |
| payments | ~900 | Только для заказов не в статусе 'new' |
| deliveries | ~900 | По первому адресу покупателя |
| reviews | ~200 | Только по доставленным заказам, один отзыв на товар |
| price_change_log | 0 | Заполняется триггером при изменении цен |

Данные согласованы: отзывы только по доставленным заказам, платежи только по оплаченным, доставки только по не-новым заказам.

---

## Аналитические запросы

### Многотабличные выборки

**Товары продавца в категории с ценой выше порога:**

```sql
SELECT sellers.id AS seller_id, categories.name, products.id AS product_id,
       products.title, products.price
FROM products
JOIN sellers ON sellers.id = products.seller_id
JOIN categories ON categories.id = products.category_id
WHERE sellers.id = 2 AND products.price > 8000 AND categories.id = 1;
```

**Заказы в обработке с суммой в диапазоне:**

```sql
SELECT o.id AS order_id, o.user_id, o.status AS order_status,
       d.delivery_status, o.total_amount, o.created_at
FROM orders o
INNER JOIN deliveries d ON d.order_id = o.id
WHERE o.total_amount BETWEEN 1200 AND 10000
  AND d.delivery_status IN ('processing', 'in_transit');
```

### Агрегация

**Средняя цена и количество товаров по категориям:**

```sql
SELECT category_id, COUNT(products.id) AS products_count,
       AVG(products.price) AS avg_price
FROM products
GROUP BY products.category_id;
```

**Продавцы с выручкой выше 100 000:**

```sql
SELECT s.id AS seller_id, s.store_name,
       SUM(oi.quantity * oi.unit_price) AS total_revenue
FROM sellers s
JOIN products p ON p.seller_id = s.id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id
WHERE o.status IN ('paid', 'shipped', 'delivered')
GROUP BY s.id, s.store_name
HAVING SUM(oi.quantity * oi.unit_price) > 100000
ORDER BY total_revenue DESC;
```

### Подзапросы

**Скалярный подзапрос — отклонение от средней цены по рынку:**

```sql
SELECT p.title, p.price,
       (SELECT ROUND(AVG(price), 2) FROM products) AS avg_market_price,
       ROUND(p.price - (SELECT AVG(price) FROM products), 2) AS diff_from_avg
FROM products p
LIMIT 10;
```

**Коррелированный подзапрос — отклонение от средней по категории:**

```sql
SELECT p.title, p.price,
       ROUND(p.price - (
           SELECT AVG(price) FROM products p2
           WHERE p2.category_id = p.category_id
       ), 2) AS diff_from_category_avg
FROM products p
LIMIT 10;
```

**EXISTS — продавцы с товарами дороже 9000:**

```sql
SELECT s.store_name, s.id
FROM sellers s
WHERE EXISTS (
    SELECT 1 FROM products p
    JOIN order_items oi ON oi.product_id = p.id
    WHERE p.price > 9000 AND p.seller_id = s.id
);
```

**IN — товары, купленные москвичами:**

```sql
SELECT p.id, p.title, p.price, s.store_name
FROM products p
JOIN sellers s ON s.id = p.seller_id
WHERE p.id IN (
    SELECT oi.product_id
    FROM order_items oi
    JOIN orders o ON o.id = oi.order_id
    JOIN addresses a ON a.user_id = o.user_id
    WHERE a.city = 'Москва'
);
```

### CTE

**Продавцы выше среднего по выручке:**

```sql
WITH SellerRevenue AS (
    SELECT s.id AS seller_id, s.store_name,
           COALESCE(SUM(oi.quantity * oi.unit_price), 0) AS total_revenue
    FROM sellers s
    LEFT JOIN products p ON p.seller_id = s.id
    LEFT JOIN order_items oi ON oi.product_id = p.id
    LEFT JOIN orders o ON o.id = oi.order_id
        AND o.status IN ('paid', 'shipped', 'delivered')
    GROUP BY s.id, s.store_name
),
AvgRevenue AS (
    SELECT AVG(total_revenue) AS avg_rev FROM SellerRevenue
)
SELECT sr.seller_id, sr.store_name, sr.total_revenue, ar.avg_rev,
       ROUND(sr.total_revenue - ar.avg_rev, 2) AS above_avg_by
FROM SellerRevenue sr, AvgRevenue ar
WHERE sr.total_revenue > ar.avg_rev
ORDER BY sr.total_revenue DESC;
```

**Рекурсивный CTE — дерево категорий:**

```sql
WITH RECURSIVE CategoryTree AS (
    SELECT id, name, parent_id, name AS full_path, 1 AS level
    FROM categories WHERE parent_id IS NULL
    UNION ALL
    SELECT c.id, c.name, c.parent_id,
           ct.full_path || ' / ' || c.name, ct.level + 1
    FROM categories c
    INNER JOIN CategoryTree ct ON c.parent_id = ct.id
)
SELECT id, name, full_path, level
FROM CategoryTree
ORDER BY level, full_path;
```

Результат:
```
Электроника
Электроника / Ноутбуки
Электроника / Смартфоны
Книги
Книги / Художественная литература
...
```

### Оконные функции

**Ранжирование товаров по цене внутри категории:**

```sql
SELECT c.name AS category_name, p.title, p.price,
       ROW_NUMBER() OVER w AS row_num,
       RANK() OVER w AS rank_num,
       DENSE_RANK() OVER w AS dense_rank_num
FROM products p
JOIN categories c ON c.id = p.category_id
WINDOW w AS (PARTITION BY p.category_id ORDER BY p.price DESC)
ORDER BY category_name, price DESC
LIMIT 30;
```

**Топ-3 товара в каждой категории (CTE + ROW_NUMBER):**

```sql
WITH RankedProducts AS (
    SELECT c.name AS category_name, p.title, p.price,
           s.store_name AS seller_name,
           ROW_NUMBER() OVER (PARTITION BY p.category_id ORDER BY p.price DESC) AS rn
    FROM products p
    JOIN categories c ON c.id = p.category_id
    JOIN sellers s ON s.id = p.seller_id
)
SELECT category_name, title, price, seller_name
FROM RankedProducts WHERE rn <= 3
ORDER BY category_name, rn;
```

**Накопительная выручка по дням:**

```sql
SELECT o.created_at::date AS day,
       SUM(oi.quantity * oi.unit_price) AS day_revenue,
       SUM(SUM(oi.quantity * oi.unit_price)) OVER (
           ORDER BY o.created_at::date
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM orders o
JOIN order_items oi ON oi.order_id = o.id
WHERE o.status IN ('paid', 'shipped', 'delivered')
GROUP BY o.created_at::date
ORDER BY day;
```

**Доля продавца в категории:**

```sql
WITH SellerCategoryRevenue AS (
    SELECT s.store_name AS seller_name, c.name AS category_name,
           SUM(oi.quantity * oi.unit_price) AS seller_revenue
    FROM sellers s
    JOIN products p ON p.seller_id = s.id
    JOIN order_items oi ON oi.product_id = p.id
    JOIN orders o ON o.id = oi.order_id
        AND o.status IN ('paid', 'shipped', 'delivered')
    JOIN categories c ON c.id = p.category_id
    GROUP BY s.store_name, c.name
)
SELECT seller_name, category_name, seller_revenue,
       SUM(seller_revenue) OVER (PARTITION BY category_name) AS category_total,
       ROUND(seller_revenue / SUM(seller_revenue) OVER (PARTITION BY category_name) * 100, 2)
           AS revenue_share_percent
FROM SellerCategoryRevenue
ORDER BY category_name, revenue_share_percent DESC;
```

**Динамика выручки день-к-дню (LAG/LEAD):**

```sql
WITH DailyRevenue AS (
    SELECT o.created_at::date AS day,
           SUM(oi.quantity * oi.unit_price) AS day_revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    WHERE o.status IN ('paid', 'shipped', 'delivered')
    GROUP BY o.created_at::date
)
SELECT day, day_revenue,
       LAG(day_revenue) OVER (ORDER BY day) AS prev_day_revenue,
       day_revenue - LAG(day_revenue) OVER (ORDER BY day) AS absolute_growth,
       ROUND((day_revenue - LAG(day_revenue) OVER (ORDER BY day))
             / NULLIF(LAG(day_revenue) OVER (ORDER BY day), 0) * 100, 2)
           AS growth_percent,
       LEAD(day_revenue) OVER (ORDER BY day) AS next_day_revenue
FROM DailyRevenue
ORDER BY day;
```

**Доля товара в общей выручке:**

```sql
SELECT p.title, c.name AS category_name,
       SUM(oi.quantity * oi.unit_price) AS product_revenue,
       ROUND(SUM(oi.quantity * oi.unit_price)
             / SUM(SUM(oi.quantity * oi.unit_price)) OVER () * 100, 2)
           AS share_percent
FROM products p
JOIN categories c ON c.id = p.category_id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id
    AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY p.id, p.title, c.name
ORDER BY product_revenue DESC
LIMIT 20;
```

---

## Аналитические представления

### v_seller_dashboard

Сводка по продавцу: количество товаров, заказов, выручка, средний чек.

```sql
CREATE OR REPLACE VIEW v_seller_dashboard AS
SELECT s.id AS seller_id, s.store_name,
       COUNT(DISTINCT p.id) AS total_products,
       COUNT(DISTINCT o.id) AS total_orders,
       COALESCE(SUM(oi.quantity * oi.unit_price), 0) AS total_revenue,
       CASE WHEN COUNT(DISTINCT o.id) > 0
            THEN ROUND(SUM(oi.quantity * oi.unit_price) / COUNT(DISTINCT o.id), 2)
            ELSE 0 END AS avg_order_value
FROM sellers s
LEFT JOIN products p ON p.seller_id = s.id
LEFT JOIN order_items oi ON oi.product_id = p.id
LEFT JOIN orders o ON o.id = oi.order_id
    AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY s.id, s.store_name;
```

Пример использования:
```sql
SELECT store_name, total_products
FROM v_seller_dashboard
WHERE total_products > 100;
```

### v_top_products

Товары с метриками продаж: продано единиц, выручка, количество заказов.

```sql
CREATE OR REPLACE VIEW v_top_products AS
SELECT p.id AS product_id, p.title, p.price,
       s.store_name AS seller_name, c.name AS category_name,
       SUM(oi.quantity) AS units_sold,
       SUM(oi.quantity * oi.unit_price) AS revenue_generated,
       COUNT(DISTINCT oi.order_id) AS times_ordered
FROM products p
JOIN sellers s ON s.id = p.seller_id
JOIN categories c ON c.id = p.category_id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id
    AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY p.id, p.title, p.price, s.store_name, c.name
HAVING SUM(oi.quantity) > 0;
```

Пример использования:
```sql
SELECT product_id, title, units_sold, revenue_generated
FROM v_top_products
ORDER BY units_sold DESC
LIMIT 10;
```

---

## Серверная логика

### Транзакционная функция place_order

Атомарное оформление заказа: проверка товара, проверка остатка, создание заказа, списание со склада. При любой ошибке — полный откат.

```sql
CREATE OR REPLACE FUNCTION place_order(
    p_user_id INT, p_product_id INT, p_quantity INT
) RETURNS BIGINT AS $$
DECLARE
    v_order_id BIGINT;
    v_price NUMERIC(12,2);
    v_stock INT;
BEGIN
    SELECT price INTO v_price FROM products WHERE id = p_product_id;
    IF v_price IS NULL THEN
        RAISE EXCEPTION 'Товар с id=% не найден', p_product_id;
    END IF;

    SELECT quantity INTO v_stock FROM stock WHERE product_id = p_product_id;
    IF v_stock IS NULL OR v_stock < p_quantity THEN
        RAISE EXCEPTION 'Недостаточно товара на складе (id=%). Доступно: %, требуется: %',
            p_product_id, COALESCE(v_stock, 0), p_quantity;
    END IF;

    INSERT INTO orders (user_id, status, created_at)
    VALUES (p_user_id, 'new', NOW())
    RETURNING id INTO v_order_id;

    INSERT INTO order_items (order_id, product_id, quantity, unit_price)
    VALUES (v_order_id, p_product_id, p_quantity, v_price);

    UPDATE stock SET quantity = quantity - p_quantity WHERE product_id = p_product_id;

    RETURN v_order_id;
END;
$$ LANGUAGE plpgsql;
```

**Проверка атомарности:** вызов с заведомо недостаточным количеством (`place_order(1, 10, 99999)`) выбрасывает исключение и не создаёт заказ — подтверждено `COUNT(*) = 1` (только успешный заказ).

### Функция расчёта выручки продавца

```sql
CREATE OR REPLACE FUNCTION get_seller_revenue(
    p_seller_id INT, p_from DATE, p_to DATE
) RETURNS NUMERIC(15,2) AS $$
DECLARE
    v_total_revenue NUMERIC(15,2);
    v_orders_count INT;
    v_avg_check NUMERIC(15,2);
BEGIN
    SELECT COALESCE(SUM(oi.quantity * oi.unit_price), 0) INTO v_total_revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    JOIN products p ON p.id = oi.product_id
    WHERE p.seller_id = p_seller_id
      AND o.status IN ('paid', 'shipped', 'delivered')
      AND o.created_at::date BETWEEN p_from AND p_to;

    SELECT COUNT(DISTINCT o.id) INTO v_orders_count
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

Результат: `get_seller_revenue(1, '2026-01-01', '2026-12-31')` = 114 539 005.56, что совпадает с ручным подсчётом через SUM.

### Триггер аудита изменения цен

```sql
CREATE OR REPLACE FUNCTION log_price_change() RETURNS TRIGGER AS $$
BEGIN
    IF OLD.price IS DISTINCT FROM NEW.price THEN
        INSERT INTO price_change_log (product_id, old_price, new_price, changed_at, changed_by)
        VALUES (NEW.id, OLD.price, NEW.price, NOW(), current_user);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_log_price_change
    BEFORE UPDATE ON products
    FOR EACH ROW EXECUTE FUNCTION log_price_change();
```

После `UPDATE products SET price = 9999.99 WHERE id = 10` в журнале появляется запись: product_id=10, old_price=8516.29, new_price=9999.99, changed_by=marketplace_admin.

### Триггер пересчёта рейтинга

```sql
CREATE OR REPLACE FUNCTION refresh_product_rating() RETURNS TRIGGER AS $$
DECLARE v_product_id BIGINT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_product_id := OLD.product_id;
    ELSE
        v_product_id := NEW.product_id;
    END IF;

    UPDATE products
    SET rating = COALESCE(
        (SELECT AVG(score)::NUMERIC(3,2) FROM reviews WHERE product_id = v_product_id), 0
    ) WHERE id = v_product_id;

    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_rating_insert AFTER INSERT ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();
CREATE TRIGGER trg_rating_update AFTER UPDATE ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();
CREATE TRIGGER trg_rating_delete AFTER DELETE ON reviews
    FOR EACH ROW EXECUTE FUNCTION refresh_product_rating();
```

Проверка в транзакции с ROLLBACK: рейтинг товара №10 меняется 4.00 → 4.33 → 4.00 → 3.67 при добавлении/удалении отзывов.

---

## JSONB: характеристики товаров

### Добавление столбца

```sql
ALTER TABLE products ADD COLUMN IF NOT EXISTS attributes JSONB DEFAULT '{}';
```

### Заполнение по категориям

```sql
UPDATE products SET attributes = '{"screen_size": "6.1", "ram_gb": 8, "storage_gb": 128}'
WHERE category_id = (SELECT id FROM categories WHERE name = 'Смартфоны');

UPDATE products SET attributes = '{"cpu": "Intel i7", "ram_gb": 16, "screen_inches": 15.6}'
WHERE category_id = (SELECT id FROM categories WHERE name = 'Ноутбуки');

UPDATE products SET attributes = '{"pages": 350, "author": "Иван Петров", "year": 2024}'
WHERE category_id = (SELECT id FROM categories WHERE name = 'Художественная литература');

UPDATE products SET attributes = '{"size": "M", "material": "cotton", "color": "black"}'
WHERE category_id = (SELECT id FROM categories WHERE name = 'Женская одежда');
```

### Операторы JSONB

| Оператор | Смысл | Пример |
|----------|-------|--------|
| `->>` | Значение как текст | `attributes ->> 'color'` → `'black'` |
| `->` | Значение как JSON | `attributes -> 'ram_gb'` → `8` (тип jsonb) |
| `@>` | Вхождение фрагмента | `attributes @> '{"ram_gb": 8}'` |
| `?` | Наличие ключа | `attributes ? 'color'` |

**Извлечение полей:**

```sql
SELECT title,
       attributes ->> 'color' AS color,
       attributes ->> 'screen_size' AS screen_size
FROM products
WHERE attributes ? 'color' OR attributes ? 'screen_size'
LIMIT 10;
```

**Фильтрация по вхождению:**

```sql
SELECT title, attributes
FROM products
WHERE attributes @> '{"ram_gb": 8}';
```

**Комбинированный запрос:**

```sql
SELECT title,
       attributes ->> 'author' AS author,
       attributes ->> 'pages' AS pages
FROM products
WHERE attributes @> '{"year": 2024}';
```

---

## Оптимизация запросов

### Индексы

Созданы четыре индекса под типовые запросы маркетплейса:

```sql
-- Составной B-tree: категория + цена (фильтр + сортировка)
CREATE INDEX idx_products_cat_price ON products(category_id, price);

-- B-tree по внешнему ключу (JOIN с sellers)
CREATE INDEX idx_products_seller ON products(seller_id);

-- B-tree по статусу заказа (фильтр в отчётах)
CREATE INDEX idx_orders_status ON orders(status);

-- GIN для JSONB (оператор @>)
CREATE INDEX idx_products_attrs_gin ON products USING GIN (attributes);
```

### Планы выполнения: до и после

**Запрос А: товары по категории и цене**

До индекса (1000 строк):
```
Seq Scan on products p
  Filter: ((price < '3000'::numeric) AND (category_id = 5))
  Rows Removed by Filter: 946
  Buffers: shared hit=28
Execution Time: 0.273 ms
```

После индекса (51 000 строк, для демонстрации):
```
Bitmap Heap Scan on products p
  Recheck Cond: ((category_id = 5) AND (price < 3000))
  Heap Blocks: exact=775
  -> Bitmap Index Scan on idx_products_cat_price
       Index Cond: ((category_id = 5) AND (price < 3000))
Execution Time: 1.602 ms
```

На таблице в 51 раз больше время выросло только в 6 раз (без индекса было бы ~14 мс). Индекс позволил прочитать 775 блоков из ~7000 (экономия ~90% I/O).

**Запрос Б: выручка продавца**

До индекса: Hash Join × 3, Seq Scan на products/orders/order_items, 2.605 мс.

После индекса (51 000 строк): Index Scan по products_pkey + Memoize (Cache Hits: 999/1001), 2.830 мс. На таблице в 51 раз больше время почти не изменилось — эффективность Memoize.

**Запрос В: поиск по JSONB**

До индекса:
```
Seq Scan on products
  Filter: (attributes @> '{"ram_gb": 8}'::jsonb)
  Rows Removed by Filter: 833
  Buffers: shared hit=28
Execution Time: 0.221 ms
```

После GIN-индекса:
```
Bitmap Heap Scan on products
  Recheck Cond: (attributes @> '{"ram_gb": 8}'::jsonb)
  Heap Blocks: exact=5
  -> Bitmap Index Scan on idx_products_attrs_gin
       Index Cond: (attributes @> '{"ram_gb": 8}'::jsonb)
       Buffers: shared hit=3
Execution Time: 0.224 ms
```

Тип сканирования изменился с Seq Scan на Bitmap Index Scan. Прочитано 5 блоков вместо 28. Rows Removed by Filter исчез — база больше не проверяет лишние строки.

### Обратная сторона индексов

Вставка 5000 строк:

| Тест | Таблица | Индексы | Execution Time |
|------|---------|---------|----------------|
| Без индексов | test_no_idx (временная) | Нет | 16.375 мс |
| С индексами | products (реальная) | 3 B-tree + 1 GIN | 135.485 мс |

Вставка в таблицу с индексами в **8.3 раза медленнее**, потому что PostgreSQL обновляет все 4 индекса при каждой вставке.

---

## Обоснование проектных решений

### Почему JSONB, а не отдельная таблица характеристик

У товаров разных категорий разные наборы атрибутов: у смартфона — диагональ и RAM, у книги — автор и страницы. Варианты:

1. **Отдельные столбцы** — пришлось бы создать 50+ столбцов, большинство NULL для каждого товара. Плохо для 3НФ и читаемости.
2. **Отдельная таблица характеристик** (EAV: entity-attribute-value) — гибко, но сложно querying, медленно при JOIN.
3. **JSONB** — гибко, индексируется (GIN), быстро читается.

Выбран JSONB, потому что характеристики — это слабоструктурированные данные, которые редко участвуют в JOIN и часто меняются по составу. Устойчивые поля (price, title) остались столбцами.

### Почему stock — отдельная таблица

Остаток товара — это не атрибут товара, а отдельная сущность со своей историей изменений (updated_at). Вынос в отдельную таблицу позволяет:
- Хранить историю изменений (при необходимости добавить audit).
- Избегать блокировок таблицы products при обновлении остатков.
- Поддерживать CHECK (quantity >= 0) независимо.

### Почему order_items.unit_price — снимок цены

Цена товара меняется. Если бы в order_items хранилась ссылка на products.price, исторические заказы меняли бы сумму задним числом. Снимок цены на момент покупки — стандартная практика в e-commerce.

### Почему reviews с UNIQUE (user_id, product_id)

Один пользователь — один отзыв на товар. Это бизнес-правило, реализованное на уровне схемы. Нарушение вызывает ошибку unique constraint, а не дублирование отзывов.

### Почему status — текст с CHECK, а не справочник

Статусы заказа (new, paid, shipped, delivered) — закрытый набор, который редко меняется. Справочник orders_status создал бы лишний JOIN без пользы. CHECK-ограничение гарантирует целостность. Если набор статусов расширится (например, добавится 'refunded'), миграция CHECK проще, чем миграция справочника.

### Почему BIGINT для id и NUMERIC(12,2) для денег

- **BIGINT** — запас на рост. Маркетплейс с миллионами заказов быстро исчерпает INT (2 млрд).
- **NUMERIC(12,2)** — точные десятичные вычисления. FLOAT даёт ошибки округления (0.1 + 0.2 ≠ 0.3), что недопустимо для денег.

### Почему BIGSERIAL заменён на IDENTITY

В PostgreSQL 10+ `GENERATED ALWAYS AS IDENTITY` — современный стандарт. Он запрещает ручную вставку в PK (защита от ошибок), в отличие от SERIAL. В `price_change_log` изначально был BIGSERIAL — унифицирован до IDENTITY для согласованности.

### Размещение логики: база vs приложение

**В базе** (инварианты):
- Атомарность заказа (place_order) — нельзя создать заказ без списания товара.
- Аудит цен (триггер) — должен работать независимо от клиента.
- Пересчёт рейтинга (триггер) — денормализованное поле должно быть актуальным всегда.

**В приложении** (политики, гипотетически):
- Расчёт скидки по промокоду — часто меняется.
- Проверка блокировки пользователя — зависит от внешнего контекста.
- Отправка email — внешний сервис.

Правило: в базе — то, что нельзя нарушать; в приложении — то, что можно менять.

---

## Воспроизведение проекта

### Требования

- Docker и Docker Compose
- PostgreSQL 18 (образ `postgres:18`)
- pgAdmin 4 (опционально, для визуализации)

### Запуск

```bash
docker-compose up -d
```

Контейнер `postgres-marketplace` автоматически выполнит:
1. `01_schema.sql` — создание схемы, таблиц, индексов, функций, триггеров.
2. `02_seed.sql` — наполнение данными, инициализация рейтинга.

Контейнер `pgadmin-marketplace` доступен на http://localhost:5050 (логин: admin@admin.com, пароль: admin).

### Подключение к базе

- Хост: localhost
- Порт: 5432
- База: marketplace
- Пользователь: marketplace_admin
- Пароль: GreatShool13!

### Структура проекта

```
marketplace-db/
├── docker-compose.yml          ← запуск контейнеров
├── schema.sql                  ← DDL: таблицы, индексы, функции, триггеры
├── seed.sql                    ← DML: наполнение данными
├── er-diagramm.png             ← ER-диаграмма
├── lab2_queries.sql            ← запросы лабы 2 (JOIN, DISTINCT ON)
├── lab3_queries.sql            ← запросы лабы 3 (агрегация, подзапросы, CTE)
├── lab4_queries.sql            ← запросы лабы 4 (оконные функции, представления)
├── lab5/                       ← лаба 5 (транзакции, функции, триггеры)
├── lab6_queries.sql            ← лаба 6 (JSONB, индексы, EXPLAIN)
├── documentation.md            ← этот файл
└── pgdata/                     ← данные PostgreSQL (игнорируется git)
```

### Проверка работоспособности

```sql
-- Счётчики таблиц
SELECT 'users' AS tbl, COUNT(*) FROM users
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'orders', COUNT(*) FROM orders
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'reviews', COUNT(*) FROM reviews;

-- Ожидаемый результат:
-- users: 8, products: 1000, orders: 1200, order_items: ~3000, reviews: ~200

-- Проверка индексов
SELECT indexname, indexdef FROM pg_indexes
WHERE schemaname = 'public' AND indexname LIKE 'idx_%';

-- Проверка функций
SELECT routine_name FROM information_schema.routines
WHERE routine_schema = 'public' AND routine_type = 'FUNCTION';

-- Проверка триггеров
SELECT trigger_name, event_manipulation, event_object_table
FROM information_schema.triggers
WHERE trigger_schema = 'public';
```

---

## Выводы

Проект демонстрирует полный цикл разработки базы данных маркетплейса:

1. **Схема в 3НФ** с осознанными денормализациями (rating, unit_price, total_amount) и их поддержкой через триггеры.
2. **Согласованные данные** в объёме, достаточном для аналитики: 1000 товаров, 1200 заказов, ~3000 позиций, ~200 отзывов.
3. **Разнообразие запросов**: JOIN на 4 таблицы, агрегация с HAVING, скалярные и коррелированные подзапросы, EXISTS, IN, CTE (включая рекурсивный для иерархии категорий), оконные функции (ROW_NUMBER, RANK, DENSE_RANK, SUM OVER, LAG, LEAD, фреймы).
4. **Аналитические представления** для типовых отчётов: дашборд продавца, топ товаров.
5. **Серверная логика**: атомарная функция оформления заказа, функция расчёта выручки, триггеры аудита цен и пересчёта рейтинга.
6. **JSONB** для гибких характеристик товаров с операторами `->`, `->>`, `@>`, `?`.
7. **Оптимизация**: три B-tree индекса под типовые запросы, GIN-индекс для JSONB, планы EXPLAIN до/после, демонстрация обратной стороны индексов (вставка в 8.3 раза медленнее).
8. **Воспроизводимость**: docker-compose + два скрипта (schema.sql, seed.sql) разворачивают базу с нуля.

Проект готов к защите: схема корректна, данные согласованы, запросы эффективны, индексы обоснованы планами, серверная логика устойчива к ошибочным сценариям.