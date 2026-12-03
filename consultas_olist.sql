-- ============================================================================
-- PROYECTO: Análisis Comercial y Logístico de E-Commerce (Olist)
-- AUTOR: Rogelio Seisa (Ingeniero Industrial | Analista de Datos)
-- MOTOR: PostgreSQL
-- DESCRIPCIÓN: Modelado relacional (5 tablas), auditoría de catálogo,
--              análisis de retrasos logísticos con CTEs y vista consolidada.
-- ============================================================================

-- 1. CREACIÓN DEL MODELO RELACIONAL (LLAVES PRIMARIAS Y FORÁNEAS)
CREATE TABLE customers (
    customer_id VARCHAR(50) PRIMARY KEY,
    customer_unique_id VARCHAR(50),
    customer_zip_code_prefix VARCHAR(10),
    customer_city VARCHAR(100),
    customer_state VARCHAR(5)
);

CREATE TABLE category_translation (
    product_category_name VARCHAR(100) PRIMARY KEY,
    product_category_name_english VARCHAR(100)
);

CREATE TABLE products (
    product_id VARCHAR(50) PRIMARY KEY,
    product_category_name VARCHAR(100),
    product_name_length INT,
    product_description_length INT,
    product_photos_qty INT,
    product_weight_g NUMERIC(10, 2),
    product_length_cm NUMERIC(10, 2),
    product_height_cm NUMERIC(10, 2),
    product_width_cm NUMERIC(10, 2)
);

CREATE TABLE orders (
    order_id VARCHAR(50) PRIMARY KEY,
    customer_id VARCHAR(50) REFERENCES customers(customer_id),
    order_status VARCHAR(20),
    order_purchase_timestamp TIMESTAMP,
    order_approved_at TIMESTAMP,
    order_delivered_carrier_date TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);

CREATE TABLE order_items (
    order_id VARCHAR(50) REFERENCES orders(order_id),
    order_item_id INT,
    product_id VARCHAR(50) REFERENCES products(product_id),
    seller_id VARCHAR(50),
    shipping_limit_date TIMESTAMP,
    price NUMERIC(10, 2),
    freight_value NUMERIC(10, 2),
    PRIMARY KEY (order_id, order_item_id)
);

-- 2. INGESTA DE DATOS LIMPIOS (ETL)
COPY customers FROM 'C:\olist_limpio\customers_clean.csv' DELIMITER ',' CSV HEADER ENCODING 'UTF8';
COPY category_translation FROM 'C:\olist_limpio\category_translation_clean.csv' DELIMITER ',' CSV HEADER ENCODING 'UTF8';
COPY products FROM 'C:\olist_limpio\products_clean.csv' DELIMITER ',' CSV HEADER ENCODING 'UTF8';
COPY orders FROM 'C:\olist_limpio\orders_clean.csv' DELIMITER ',' CSV HEADER ENCODING 'UTF8';
COPY order_items FROM 'C:\olist_limpio\order_items_clean.csv' DELIMITER ',' CSV HEADER ENCODING 'UTF8';

-- 3. CONSULTAS DE NEGOCIO Y AUDITORÍA

-- 3.1 Top 10 Categorías por Ingresos Netos (Pedidos Entregados)
SELECT 
    COALESCE(ct.product_category_name_english, p.product_category_name) AS categoria,
    COUNT(DISTINCT o.order_id) AS total_ordenes,
    ROUND(SUM(oi.price), 2) AS ingresos_totales,
    ROUND(AVG(oi.price), 2) AS ticket_promedio
FROM orders o
INNER JOIN order_items oi ON o.order_id = oi.order_id
INNER JOIN products p ON oi.product_id = p.product_id
LEFT JOIN category_translation ct ON p.product_category_name = ct.product_category_name
WHERE o.order_status = 'delivered'
GROUP BY categoria
ORDER BY ingresos_totales DESC
LIMIT 10;

-- 3.2 Auditoría de Catálogo: Productos sin rotación (LEFT JOIN)
SELECT 
    p.product_id,
    COALESCE(ct.product_category_name_english, p.product_category_name) AS categoria
FROM products p
LEFT JOIN order_items oi ON p.product_id = oi.product_id
LEFT JOIN category_translation ct ON p.product_category_name = ct.product_category_name
WHERE oi.order_id IS NULL;

-- 3.3 Desempeño Logístico y % de Retraso por Estado usando CTE
WITH tiempos_entrega AS (
    SELECT 
        o.order_id,
        c.customer_state AS estado,
        EXTRACT(DAY FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) AS dias_entrega_real,
        CASE 
            WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1 
            ELSE 0 
        END AS entrega_tardia
    FROM orders o
    INNER JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
)
SELECT 
    estado,
    COUNT(order_id) AS total_pedidos,
    ROUND(AVG(dias_entrega_real), 1) AS promedio_dias_entrega,
    SUM(entrega_tardia) AS pedidos_retrasados,
    ROUND((SUM(entrega_tardia)::NUMERIC / COUNT(order_id)) * 100, 2) AS porcentaje_retraso
FROM tiempos_entrega
GROUP BY estado
HAVING COUNT(order_id) >= 50
ORDER BY porcentaje_retraso DESC;

-- 4. VISTA CONSOLIDADA PARA POWER BI Y EXCEL
CREATE OR REPLACE VIEW vw_ventas_ecommerce AS
SELECT 
    o.order_id,
    o.order_status,
    o.order_purchase_timestamp::DATE AS fecha_compra,
    o.order_delivered_customer_date::DATE AS fecha_entrega_real,
    o.order_estimated_delivery_date::DATE AS fecha_entrega_estimada,
    c.customer_unique_id,
    c.customer_city AS ciudad,
    c.customer_state AS estado,
    oi.order_item_id,
    p.product_id,
    COALESCE(ct.product_category_name_english, p.product_category_name) AS categoria,
    oi.price AS precio_producto,
    oi.freight_value AS costo_envio,
    (oi.price + oi.freight_value) AS total_pagado
FROM orders o
INNER JOIN customers c ON o.customer_id = c.customer_id
INNER JOIN order_items oi ON o.order_id = oi.order_id
INNER JOIN products p ON oi.product_id = p.product_id
LEFT JOIN category_translation ct ON p.product_category_name = ct.product_category_name;
