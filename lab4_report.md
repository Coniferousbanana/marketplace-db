# Отчёт по лабораторной работе №4

## Оконные функции в PostgreSQL


## 1. Рейтинг товаров по цене внутри категории

**Запрос:**

```sql
SELECT 
    c.name AS category_name,
    p.title,
    p.price,
    ROW_NUMBER() OVER w AS row_num,
    RANK() OVER w AS rank_num,
    DENSE_RANK() OVER w AS dense_rank_num
FROM products p
JOIN categories c ON c.id = p.category_id
WINDOW w AS (PARTITION BY p.category_id ORDER BY p.price DESC)
ORDER BY category_name, price DESC
LIMIT 30;
```

**Результат:**

| category_name | title | price | row_num | rank_num | dense_rank_num |
|---------------|-------|-------|---------|----------|----------------|
| Женская одежда | Товар №54 | 9081.68 | 1 | 1 | 1 |
| Женская одежда | Товар №234 | 9049.47 | 2 | 2 | 2 |
| Женская одежда | Товар №900 | 9005.49 | 3 | 3 | 3 |
| Женская одежда | Товар №210 | 8987.64 | 4 | 4 | 4 |
| Женская одежда | Товар №516 | 8942.24 | 5 | 5 | 5 |
| Женская одежда | Товар №978 | 8857.21 | 6 | 6 | 6 |
| Женская одежда | Товар №396 | 8676.58 | 7 | 7 | 7 |
| Женская одежда | Товар №918 | 8582.73 | 8 | 8 | 8 |
| Женская одежда | Товар №618 | 8570.83 | 9 | 9 | 9 |
| Женская одежда | Товар №630 | 8516.29 | 10 | 10 | 10 |
| Женская одежда | Товар №174 | 8439.61 | 11 | 11 | 11 |
| Женская одежда | Товар №156 | 8372.12 | 12 | 12 | 12 |
| Женская одежда | Товар №342 | 8206.75 | 13 | 13 | 13 |
| Женская одежда | Товар №36 | 8082.59 | 14 | 14 | 14 |

---

## 2. Три самых дорогих товара в каждой категории

**Запрос:**

```sql
WITH RankedProducts AS (
    SELECT 
        c.name AS category_name,
        p.title,
        p.price,
        s.store_name AS seller_name,
        ROW_NUMBER() OVER (
            PARTITION BY p.category_id 
            ORDER BY p.price DESC
        ) AS rn
    FROM products p
    JOIN categories c ON c.id = p.category_id
    JOIN sellers s ON s.id = p.seller_id
)
SELECT category_name, title, price, seller_name
FROM RankedProducts
WHERE rn <= 3
ORDER BY category_name, rn;
```

**Результат:**

| category_name | title | price | seller_name |
|---------------|-------|-------|-------------|
| Женская одежда | Товар №54 | 9081.68 | Универсам Маркет |
| Женская одежда | Товар №234 | 9049.47 | Универсам Маркет |
| Женская одежда | Товар №900 | 9005.49 | АшанГипермаркет |
| Мужская одежда | Товар №641 | 8893.35 | АшанГипермаркет |
| Мужская одежда | Товар №803 | 9007.42 | АшанГипермаркет |
| Мужская одежда | Товар №707 | 8939.57 | АшанГипермаркет |
| Ноутбуки | Товар №99 | 89010.37 | АшанГипермаркет |
| Ноутбуки | Товар №836 | 8970.88 | АшанГипермаркет |
| Ноутбуки | Товар №734 | 8781.67 | АшанГипермаркет |
| Смартфоны | Товар №343 | 9018.91 | Универсам Маркет |
| Смартфоны | Товар №475 | 8974.07 | Универсам Маркет |
| Смартфоны | Товар №49 | 893.54 | Универсам Маркет |
| Техническая литература | Товар №970 | 8902.22 | АшанГипермаркет |
| Техническая литература | Товар №610 | 8878.27 | АшанГипермаркет |
| Техническая литература | Товар №862 | 8793.58 | АшанГипермаркет |

---

## 3. Нарастающий итог выручки по дням

**Запрос:**

```sql
SELECT 
    o.created_at::date AS day,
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

**Результат:**

| day | day_revenue | running_total |
|-----|-------------|---------------|
| 2026-08-22 | 129482.74 | 129482.74 |
| 2026-08-23 | 402824.28 | 532307.02 |
| 2026-08-24 | 214082.91 | 746389.93 |
| 2026-08-25 | 342732.53 | 1089122.46 |
| 2026-08-26 | 367121.42 | 1456243.88 |
| 2026-08-27 | 309519.27 | 1765763.15 |
| 2026-08-28 | 334133.87 | 2099897.02 |
| 2026-08-29 | 373211.43 | 2473108.45 |
| 2026-08-30 | 389492.54 | 2862600.99 |
| 2026-08-31 | 299421.78 | 3162022.77 |
| 2026-09-01 | 449877.97 | 3611900.74 |
| 2026-09-02 | 374154.20 | 3986054.94 |
| 2026-09-03 | 234056.07 | 4220111.01 |
| 2026-09-04 | 324774.07 | 4544885.08 |

---

## 4. Доля выручки продавца в категории

**Запрос:**

```sql
WITH SellerCategoryRevenue AS (
    SELECT 
        s.store_name AS seller_name,
        c.name AS category_name,
        SUM(oi.quantity * oi.unit_price) AS seller_revenue
    FROM sellers s
    JOIN products p ON p.seller_id = s.id
    JOIN order_items oi ON oi.product_id = p.id
    JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
    JOIN categories c ON c.id = p.category_id
    GROUP BY s.store_name, c.name
)
SELECT 
    seller_name,
    category_name,
    seller_revenue,
    SUM(seller_revenue) OVER (PARTITION BY category_name) AS category_total,
    ROUND(
        seller_revenue / SUM(seller_revenue) OVER (PARTITION BY category_name) * 100, 
        2
    ) AS revenue_share_percent
FROM SellerCategoryRevenue
ORDER BY category_name, revenue_share_percent DESC;
```

**Результат:**

| seller_name | category_name | seller_revenue | category_total | revenue_share_percent |
|-------------|---------------|----------------|----------------|----------------------|
| Универсам Маркет | Женская одежда | 2354790.38 | 4468976.53 | 52.69 |
| АшанГипермаркет | Женская одежда | 2114186.15 | 4468976.53 | 47.31 |
| АшанГипермаркет | Мужская одежда | 2434173.46 | 4809528.08 | 50.61 |
| Универсам Маркет | Мужская одежда | 2375354.62 | 4809528.08 | 49.39 |
| АшанГипермаркет | Ноутбуки | 2357657.89 | 4689818.63 | 50.27 |
| Универсам Маркет | Ноутбуки | 2332160.74 | 4689818.63 | 49.73 |
| АшанГипермаркет | Смартфоны | 2532979.35 | 4961593.47 | 51.05 |
| Универсам Маркет | Смартфоны | 2428614.12 | 4961593.47 | 48.95 |
| Универсам Маркет | Техническая литература | 2562892.72 | 4969205.00 | 51.58 |
| АшанГипермаркет | Техническая литература | 2406312.28 | 4969205.00 | 48.42 |
| АшанГипермаркет | Художественная литература | 2684527.50 | 5169720.48 | 51.93 |
| Универсам Маркет | Художественная литература | 2485192.98 | 5169720.48 | 48.07 |

---

## 5. Сравнение выручки текущего дня с предыдущим

**Запрос:**

```sql
WITH DailyRevenue AS (
    SELECT 
        o.created_at::date AS day,
        SUM(oi.quantity * oi.unit_price) AS day_revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.id
    WHERE o.status IN ('paid', 'shipped', 'delivered')
    GROUP BY o.created_at::date
)
SELECT 
    day,
    day_revenue,
    LAG(day_revenue) OVER (ORDER BY day) AS prev_day_revenue,
    day_revenue - LAG(day_revenue) OVER (ORDER BY day) AS absolute_growth,
    ROUND(
        (day_revenue - LAG(day_revenue) OVER (ORDER BY day)) 
        / NULLIF(LAG(day_revenue) OVER (ORDER BY day), 0) * 100, 
        2
    ) AS growth_percent,
    LEAD(day_revenue) OVER (ORDER BY day) AS next_day_revenue
FROM DailyRevenue
ORDER BY day;
```

**Результат:**

| day | day_revenue | prev_day_revenue | absolute_growth | growth_percent | next_day_revenue |
|-----|-------------|------------------|-----------------|----------------|------------------|
| 2026-08-22 | 129482.74 | NULL | NULL | NULL | 402824.28 |
| 2026-08-23 | 402824.28 | 129482.74 | 273341.54 | 211.10 | 214082.91 |
| 2026-08-24 | 214082.91 | 402824.28 | -188741.37 | -46.85 | 342732.53 |
| 2026-08-25 | 342732.53 | 214082.91 | 128649.62 | 60.09 | 367121.42 |
| 2026-08-26 | 367121.42 | 342732.53 | 24388.89 | 7.12 | 309519.27 |
| 2026-08-27 | 309519.27 | 367121.42 | -57602.15 | -15.69 | 334133.87 |
| 2026-08-28 | 334133.87 | 309519.27 | 24614.60 | 7.95 | 373211.43 |
| 2026-08-29 | 373211.43 | 334133.87 | 39077.56 | 11.70 | 389492.54 |
| 2026-08-30 | 389492.54 | 373211.43 | 16281.11 | 4.36 | 299421.78 |
| 2026-08-31 | 299421.78 | 389492.54 | -90070.76 | -23.13 | 449877.97 |
| 2026-09-01 | 449877.97 | 299421.78 | 150456.19 | 50.25 | 374154.20 |
| 2026-09-02 | 374154.20 | 449877.97 | -75723.77 | -16.83 | 234056.07 |
| 2026-09-03 | 234056.07 | 374154.20 | -140098.13 | -37.44 | 324774.07 |
| 2026-09-04 | 324774.07 | 234056.07 | 90718.00 | 38.76 | 210170.06 |

---

## 6. Сравнение оконной функции и GROUP BY

**Задача:** посчитать для каждого товара его выручку и долю в общей выручке магазина.

### Способ А: Оконная функция

```sql
SELECT 
    p.title,
    c.name AS category_name,
    SUM(oi.quantity * oi.unit_price) AS product_revenue,
    ROUND(
        SUM(oi.quantity * oi.unit_price) / 
        SUM(SUM(oi.quantity * oi.unit_price)) OVER () * 100, 
        2
    ) AS share_percent
FROM products p
JOIN categories c ON c.id = p.category_id
JOIN order_items oi ON oi.product_id = p.id
JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
GROUP BY p.id, p.title, c.name
ORDER BY product_revenue DESC
LIMIT 20;
```

### Способ Б: GROUP BY + CTE

```sql
WITH ProductRevenue AS (
    SELECT 
        p.title,
        c.name AS category_name,
        SUM(oi.quantity * oi.unit_price) AS product_revenue
    FROM products p
    JOIN categories c ON c.id = p.category_id
    JOIN order_items oi ON oi.product_id = p.id
    JOIN orders o ON o.id = oi.order_id AND o.status IN ('paid', 'shipped', 'delivered')
    GROUP BY p.id, p.title, c.name
),
TotalRevenue AS (
    SELECT SUM(product_revenue) AS total FROM ProductRevenue
)
SELECT 
    pr.title,
    pr.category_name,
    pr.product_revenue,
    ROUND(pr.product_revenue / tr.total * 100, 2) AS share_percent
FROM ProductRevenue pr
CROSS JOIN TotalRevenue tr
ORDER BY pr.product_revenue DESC
LIMIT 20;
```

**Результат (одинаковый для обоих способов):**

| title | category_name | product_revenue | share_percent |
|-------|---------------|-----------------|---------------|
| Товар №16 | Техническая литература | 175397.08 | 0.60 |
| Товар №969 | Художественная литература | 174272.07 | 0.60 |
| Товар №325 | Смартфоны | 151020.74 | 0.52 |
| Товар №457 | Смартфоны | 135351.00 | 0.47 |
| Товар №836 | Ноутбуки | 134563.20 | 0.46 |
| Товар №805 | Смартфоны | 134005.32 | 0.46 |
| Товар №630 | Женская одежда | 127744.35 | 0.44 |
| Товар №174 | Женская одежда | 126594.15 | 0.44 |
| Товар №131 | Мужская одежда | 126417.15 | 0.43 |
| Товар №803 | Мужская одежда | 126103.88 | 0.43 |
| Товар №394 | Техническая литература | 125595.00 | 0.43 |
| Товар №591 | Художественная литература | 124329.12 | 0.43 |
| Товар №746 | Ноутбуки | 122524.35 | 0.42 |
| Товар №682 | Техническая литература | 120939.20 | 0.42 |
