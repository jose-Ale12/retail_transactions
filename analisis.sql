CREATE TABLE retail_transactions (
    invoice_no VARCHAR(10),
    stock_code VARCHAR(10),
    description TEXT,
    quantity INTEGER,
    invoice_date TEXT,
    unit_price NUMERIC(10,2),
    customer_id INTEGER,
    country VARCHAR(100)
);

-- IMPORTAR EL CSV A LA TABLA Y LUEGO EJECUTAR ESTE CODIGO PARA TRANSFORMAR invoice_date A FORMATO TIMESTAMP
ALTER TABLE retail_transactions
ALTER COLUMN invoice_date TYPE TIMESTAMP
USING to_timestamp(invoice_date, 'MM/DD/YYYY HH24:MI:SS');

-- NUMERO DE VENTAS CON DEVOLUCIONES RESPUESTA (10624)
select count(*) from retail_transactions where quantity <= 0;

-- NUMERO DE VENTAS SIN DEVOLUCIONES RESPUESTA (531285)
select count(*) from retail_transactions where quantity > 0;

-- NUMERO TOTAL DE VENTAS RESPUESTA (541909)
select count(*) from retail_transactions;

-- CREANDO TABLA TEMPORAL DONDE NO HAY DEVOLUCIONES
create TEMP table data_clean as
select *
from retail_transactions
where quantity > 0;

-- NUMERO DE CLIENTES UNICOS RESPUESTA (4339)
select count(distinct customer_id) from data_clean;

-- NUMERO DE PRODUCTOS RESPUESTA (3937)
select count(distinct stock_code) from data_clean;

-- DINERO DE VENTAS TOTALES RESPUESTA (10644560.42)
select sum(unit_price * quantity) as TOTAL_MONEY from data_clean;

-- VENTAS POR MES
SELECT
    date_trunc('month', invoice_date) as MES,
    round(sum(unit_price * quantity), 2) as VENTAS_TOTALES
from data_clean
group by MES
order by 1;

-- MEJORES VENTAS POR MES
SELECT
    date_trunc('month', invoice_date) as MES,
    round(sum(unit_price * quantity), 2) as VENTAS_TOTALES
from data_clean
group by MES
order by 2 DESC ;


-- NUMERO TOTAL DE PRODUCTOS RESPUESTA (3937)
select count(distinct stock_code) from data_clean;

-- MEJORES PRODUCTOS QUE SE VENDEN
SELECT
    stock_code,
    round(sum(unit_price * quantity), 2) as VENTAS_TOTALES
from data_clean
group by stock_code
order by 2 DESC ;


-- LOS MEJORES PAISES COMPRADORES
SELECT
    country,
    round(sum(unit_price * quantity), 2) as VENTAS_TOTALES
from data_clean
group by country
order by 2 DESC ;


-- NUMERO DE VENTAS Y PROMEDIO POR CLIENTES
-- LOS MEJORES VENTAS NO FUE POR CLIENTES CONCURRIDOS
SELECT
    customer_id,
    count(*) as count,
    round(avg(unit_price * quantity), 2) as VENTAS_TOTALES
from data_clean
where customer_id is not null
group by customer_id
order by 3 DESC ;


-- 20% (PERSONAS QUE MAS COMPRARON) 2433794.88
-- 80% (PERSONAS QUE MENOS COMPRARON) 52574.88

WITH clientes AS (
    SELECT
        customer_id,
        ROUND(AVG(unit_price * quantity), 2) as ventas_totales,
        ROW_NUMBER() OVER (
            ORDER BY AVG(unit_price * quantity) DESC
        ) as rn,
        COUNT(*) OVER () as total_clientes
    FROM data_clean
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
)

SELECT
    SUM(CASE
            WHEN rn <= total_clientes * 0.2
            THEN ventas_totales
        END) AS people_20,

    SUM(CASE
            WHEN rn > total_clientes * 0.2
            THEN ventas_totales
        END) AS people_80

FROM clientes;

-- CLASIFICANDO PERSONAS COMO ALTO, MEDIO Y BAJO SEGUN SUS COMPRAS
WITH clientes AS (
    SELECT
        customer_id,
        ROUND(SUM(unit_price * quantity), 2) as ventas_totales,
        NTILE(3) OVER (
            ORDER BY SUM(unit_price * quantity) DESC
        ) as segmento
    FROM data_clean
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
)

SELECT *,
    CASE
        WHEN segmento = 1 THEN 'ALTO'
        WHEN segmento = 2 THEN 'MEDIO'
        ELSE 'BAJO'
    END as tipo_cliente
FROM clientes;


-- NUMEROS DE COMPRAS POR CLIENTES DE MAYOR A MENOR
SELECT
    customer_id,
    COUNT(DISTINCT invoice_no) AS num_compras,
    ROUND(SUM(unit_price * quantity), 2) AS gasto_total,
    ROUND(
        SUM(unit_price * quantity) / COUNT(DISTINCT invoice_no),
        2
    ) AS ticket_promedio
FROM data_clean
WHERE customer_id IS NOT NULL
GROUP BY customer_id
ORDER BY gasto_total DESC;


-- FILTRANDO SI LOS CLIENTES VUELVEN SEGUIDO

WITH primera_compra AS (
    SELECT
        customer_id,
        date_trunc('month', MIN(invoice_date)) AS primer_corte
    FROM data_clean
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
),

corte_fecha AS (
    SELECT
        d.customer_id,
        date_trunc('month', d.invoice_date) AS fecha_compra,
        p.primer_corte
    FROM data_clean d
    JOIN primera_compra p
        ON d.customer_id = p.customer_id
),

corte_index AS (
    SELECT
        customer_id,
        primer_corte,
        fecha_compra,
        (
            (EXTRACT(YEAR FROM fecha_compra) - EXTRACT(YEAR FROM primer_corte)) * 12
            +
            (EXTRACT(MONTH FROM fecha_compra) - EXTRACT(MONTH FROM primer_corte))
        ) AS diferencia_de_compra
    FROM corte_fecha
),

recuento_clientes AS (
    SELECT
        primer_corte,
        diferencia_de_compra,
        COUNT(DISTINCT customer_id) AS customers
    FROM corte_index
    GROUP BY primer_corte, diferencia_de_compra
),

tamano_cohorte AS (
    -- tamaño inicial (mes 0)
    SELECT
        primer_corte,
        customers AS cohort_size
    FROM recuento_clientes
    WHERE diferencia_de_compra = 0
)

SELECT
    r.primer_corte,
    r.diferencia_de_compra AS month_index,
    r.customers,
    ROUND(
        (r.customers::numeric / t.cohort_size) * 100,
        2
    ) AS retention_rate
FROM recuento_clientes r
JOIN tamano_cohorte t
    ON r.primer_corte = t.primer_corte
ORDER BY r.primer_corte, r.diferencia_de_compra;
