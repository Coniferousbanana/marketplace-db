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