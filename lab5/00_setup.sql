-- Таблица для хранения истории изменения цен (для задания 4)
CREATE TABLE IF NOT EXISTS price_change_log (
    id BIGSERIAL PRIMARY KEY,
    product_id BIGINT NOT NULL,
    old_price NUMERIC(12,2),
    new_price NUMERIC(12,2),
    changed_at TIMESTAMP DEFAULT NOW(),
    changed_by TEXT DEFAULT current_user
);

-- Добавляем поле рейтинга в products, если его нет
ALTER TABLE products ADD COLUMN IF NOT EXISTS rating NUMERIC(3,2) DEFAULT 0;