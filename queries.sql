1. Assumption --> Customer whose first order is before 2024 will not be included in the calculation
WITH first_orders AS (
  SELECT
    customer_id,
    MIN(order_date) first_order,
    DATE_TRUNC(MIN(order_date), MONTH) cohort_month
  FROM orders
  GROUP BY customer_id
),

cohort_2024 AS (
  SELECT *
  FROM first_orders
  WHERE EXTRACT(YEAR FROM first_order) = 2024
),

first_month_revenue AS (
  SELECT
    o.customer_id,
    DATE_TRUNC(o.order_date, MONTH) order_month,
    SUM(oi.quantity * oi.unit_price) revenue
  FROM orders o
  JOIN order_items oi ON oi.order_id = o.id
  GROUP BY o.customer_id, order_month
),

retention AS (
  SELECT
    c.customer_id,
    c.cohort_month,
    COUNT(o.id) next_orders
  FROM cohort_2024 c
  LEFT JOIN orders o
    ON c.customer_id = o.customer_id
    AND DATE_TRUNC(o.order_date, MONTH) = DATE_ADD(c.cohort_month, INTERVAL 1 MONTH)
  GROUP BY c.customer_id, c.cohort_month
),

cohort_metrics AS (
  SELECT
    c.cohort_month,
    COUNT(DISTINCT c.customer_id) new_customers,
    SUM(CASE
          WHEN fmr.order_month = c.cohort_month THEN fmr.revenue
          ELSE 0
        END) AS first_month_revenue,
    COUNT(DISTINCT CASE
      WHEN r.next_orders > 0 THEN c.customer_id
    END) AS retained_customers
  FROM cohort_2024 c
  LEFT JOIN first_month_revenue fmr
    ON c.customer_id = fmr.customer_id
  LEFT JOIN retention r
    ON c.customer_id = r.customer_id
  GROUP BY c.cohort_month
)

SELECT
  cohort_month,
  new_customers,
  first_month_revenue,
  SUM(new_customers) OVER (ORDER BY cohort_month) running_total_customers,
  SAFE_DIVIDE(retained_customers, new_customers) retention_rate
FROM cohort_metrics
ORDER BY cohort_month ASC

2.
WITH product_base AS (
  SELECT
    p.category,
    p.name,
    DATE_TRUNC(o.order_date, MONTH) month_of_order,
    SUM(oi.quantity) sold,
    SUM(oi.quantity * oi.unit_price) revenue
  FROM products p
  JOIN order_items oi
    ON p.id = oi.product_id
  JOIN orders o
    ON oi.order_id = o.id
  GROUP BY 1,2,3
),

product_totals AS (
  SELECT
    category,
    name,
    SUM(sold) total_sold,
    SUM(revenue) total_revenue
  FROM product_base
  GROUP BY 1,2
),

category_revenue AS (
  SELECT
    category,
    SUM(total_revenue) category_total_revenue
  FROM product_totals
  GROUP BY 1
),

last_month AS (
  SELECT
    name,
    SUM(revenue) last_revenue
  FROM product_base
  WHERE month_of_order = DATE_TRUNC(DATE_SUB(CURRENT_DATE(), INTERVAL 1 MONTH), MONTH)
  GROUP BY 1
),

previous_month AS (
  SELECT
    name,
    SUM(revenue) prev_revenue
  FROM product_base
  WHERE month_of_order = DATE_TRUNC(DATE_SUB(CURRENT_DATE(), INTERVAL 2 MONTH), MONTH)
  GROUP BY 1
)

SELECT
  pt.name,
  pt.category,
  pt.total_sold,
  pt.total_revenue,
  RANK() OVER (
    PARTITION BY pt.category
    ORDER BY pt.total_revenue DESC
  ) revenue_rank,
  pt.total_revenue / cr.category_total_revenue percentage_of_category,
  (lm.last_revenue - pm.prev_revenue) mom_change,
  CASE
    WHEN PERCENT_RANK() OVER (
      PARTITION BY pt.category
      ORDER BY pt.total_revenue DESC
    ) <= 0.2 THEN TRUE
    ELSE FALSE
  END top_20
FROM product_totals pt
JOIN category_revenue cr
  ON pt.category = cr.category
LEFT JOIN last_month lm
  ON pt.name = lm.name
LEFT JOIN previous_month pm
  ON pt.name = pm.name

ORDER BY pt.category, revenue_rank

3. Assumption: As not stated in task, all order status are included in calculation
WITH data AS (
  SELECT
    c.id,
    c.name,
    c.email,

    DATE_DIFF(CURRENT_DATE(), DATE(MAX(o.order_date)), DAY) day_last_order,

    COUNT(DISTINCT o.id) total_orders,

    SUM(o.total_amount) total_revenue

  FROM customers c
  LEFT JOIN orders o
    ON c.id = o.customer_id

  GROUP BY c.id, c.name, c.email
),

ranked AS (
  SELECT
    *,
    PERCENT_RANK() OVER (ORDER BY total_revenue) revenue_rank
  FROM data
),

rfm AS (
  SELECT
    id,
    CASE
      WHEN day_last_order <= 30 THEN 5
      WHEN day_last_order <= 100 THEN 4
      WHEN day_last_order <= 200 THEN 3
      WHEN day_last_order <= 365 THEN 2
      ELSE 1
    END recency,
    CASE
      WHEN total_orders >= 20 THEN 5
      WHEN total_orders >= 15 THEN 4
      WHEN total_orders >= 9 THEN 3
      WHEN total_orders >= 3 THEN 2
      WHEN total_orders >= 1 THEN 1
      ELSE 1
    END frequency,
    CASE
      WHEN revenue_rank > 0.8 THEN 5
      WHEN revenue_rank > 0.6 THEN 4
      WHEN revenue_rank > 0.4 THEN 3
      WHEN revenue_rank > 0.2 THEN 2
      ELSE 1
    END monetary

  FROM ranked
),

final AS (
  SELECT
    d.name,
    d.email,
    d.day_last_order recency_days,
    d.total_orders frequency_value,
    d.total_revenue monetary_value,

    (r.recency + r.frequency + r.monetary) rfm_score
  FROM data d
  JOIN rfm r USING (id)
)

SELECT
  *,
  CASE
    WHEN rfm_score >= 12 THEN 'Champions'
    WHEN rfm_score BETWEEN 9 AND 11 THEN 'Loyal'
    WHEN rfm_score BETWEEN 6 AND 8 THEN 'At Risk'
    ELSE 'Lost'
  END segment

FROM final
ORDER BY rfm_score DESC

4.
WITH generator AS (
  SELECT day
  FROM UNNEST(
    GENERATE_DATE_ARRAY(
      DATE_SUB(CURRENT_DATE(), INTERVAL 90 DAY),
      CURRENT_DATE(),
      INTERVAL 1 DAY
    )
  ) day
),

total AS (
  SELECT
    g.day,
    COUNT(o.id) AS total_orders,
    COALESCE(SUM(o.total_amount), 0) total_revenue
  FROM generator g
  LEFT JOIN orders o
    ON g.day = DATE(o.order_date)
    AND LOWER(o.status) = 'completed'
  GROUP BY g.day
),

moving_average AS (
  SELECT
    day,
    total_orders,
    total_revenue,

    AVG(total_orders) OVER (
      ORDER BY day
      ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ) AS order_moving_average,

    AVG(total_revenue) OVER (
      ORDER BY day
      ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ) AS revenue_moving_average

  FROM total
),

diff_calc AS (
  SELECT
    day,
    total_revenue,
    revenue_moving_average,

    SAFE_DIVIDE(
      ABS(total_revenue - revenue_moving_average),
      ((total_revenue + revenue_moving_average) / 2)
    ) * 100 AS percent_diff
  FROM moving_average
)

SELECT
  ma.day,
  ma.total_orders,
  ma.total_revenue,
  ma.order_moving_average,
  ma.revenue_moving_average,
  dc.percent_diff,

  EXTRACT(DAYOFWEEK FROM ma.day) day_of_week,

  CASE
    WHEN dc.percent_diff > 30 THEN TRUE
    ELSE FALSE
  END flag

FROM moving_average ma
JOIN diff_calc dc USING(day)

ORDER BY ma.day

5.
WITH product_base AS (
  SELECT
    id,
    name,
    stock_quantity
  FROM products
),

product_sales AS (
  SELECT
    oi.product_id,
    MAX(o.order_date) last_order_date,
    SUM(oi.quantity) total_sold
  FROM order_items oi
  JOIN orders o
    ON o.id = oi.order_id
  WHERE DATE(o.order_date) >= DATE_SUB(CURRENT_DATE(), INTERVAL 90 DAY)
  GROUP BY oi.product_id
),

combined AS (
  SELECT
    pb.id,
    pb.name,
    pb.stock_quantity,
    ps.last_order_date,
    COALESCE(ps.total_sold, 0) total_sold
  FROM product_base pb
  LEFT JOIN product_sales ps
    ON pb.id = ps.product_id
  WHERE pb.stock_quantity > 0 OR ps.total_sold IS NOT NULL
)

SELECT
  id,
  name,
  stock_quantity,
  total_sold,

  SAFE_DIVIDE(total_sold, 90) daily_rate,

  SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) est_days,

  last_order_date,

  CASE
    WHEN stock_quantity > 0 AND total_sold = 0 THEN 'Dead Stock'
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) < 7 THEN 'Critical'
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) BETWEEN 7 AND 30 THEN 'Low'
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) BETWEEN 30 AND 90 THEN 'Adequate'
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) > 90 THEN 'Overstocked'
  END stock_status,

  -- Reorder to maintain 45 days of stock
  GREATEST(0, (SAFE_DIVIDE(total_sold, 90) * 45) - stock_quantity) reorder_qty

FROM combined

ORDER BY
  CASE
    WHEN stock_quantity > 0 AND total_sold = 0 THEN 1
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) < 7 THEN 2
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) BETWEEN 7 AND 30 THEN 3
    WHEN SAFE_DIVIDE(stock_quantity, SAFE_DIVIDE(total_sold, 90)) BETWEEN 30 AND 90 THEN 4
    ELSE 5
  END,
  est_days

6.
WITH orders_2024 AS (
  SELECT
    c.id AS customer_id,
    c.name,
    c.email,
    o.id AS order_id,
    o.order_date,
    o.total_amount
  FROM customers c
  JOIN orders o
    ON c.id = o.customer_id
  WHERE EXTRACT(YEAR FROM o.order_date) = 2024
),

order_gaps AS (
  SELECT
    *,
    LAG(order_date) OVER (
      PARTITION BY customer_id
      ORDER BY order_date
    ) prev_order_date
  FROM orders_2024
),

diffs AS (
  SELECT
    customer_id,
    DATE_DIFF(order_date, prev_order_date, DAY) day_diff
  FROM order_gaps
  WHERE prev_order_date IS NOT NULL
),

stats AS (
  SELECT
    customer_id,
    COUNT(*) + 1 total_orders,
    AVG(day_diff) avg_days_between,
    STDDEV(day_diff) stddev_days_between
  FROM diffs
  GROUP BY customer_id
),

category_rank AS (
  SELECT
    o.customer_id,
    p.category,
    COUNT(*) cnt,
    ROW_NUMBER() OVER (
      PARTITION BY o.customer_id
      ORDER BY COUNT(*) DESC
    ) rn
  FROM orders_2024 o
  JOIN order_items oi ON o.order_id = oi.order_id
  JOIN products p ON p.id = oi.product_id
  GROUP BY o.customer_id, p.category
),

top_category AS (
  SELECT
    customer_id,
    category
  FROM category_rank
  WHERE rn = 1
),

order_ranked AS (
  SELECT
    *,
    ROW_NUMBER() OVER (
      PARTITION BY customer_id
      ORDER BY order_date
    ) rn_asc,
    ROW_NUMBER() OVER (
      PARTITION BY customer_id
      ORDER BY order_date DESC
    ) rn_desc
  FROM orders_2024
),

order_avg AS (
  SELECT
    customer_id,
    AVG(total_amount) AS avg_order_value,
    AVG(CASE WHEN rn_asc <= 3 THEN total_amount END) first3_avg,
    AVG(CASE WHEN rn_desc <= 3 THEN total_amount END) last3_avg,
    MIN(order_date) first_order,
    MAX(order_date) last_order
  FROM order_ranked
  GROUP BY customer_id
)

SELECT
  o.name,
  o.email,
  s.total_orders,
  s.avg_days_between,
  s.stddev_days_between,
  tc.category,
  oa.avg_order_value,

  CASE
    WHEN oa.last3_avg > oa.first3_avg THEN 'Increasing'
    ELSE 'Decreasing'
  END trend,

  DATE_DIFF(oa.last_order, oa.first_order, DAY) lifetime_days

FROM stats s
JOIN order_avg oa USING (customer_id)
JOIN top_category tc USING (customer_id)
JOIN orders_2024 o USING (customer_id)

WHERE s.total_orders >= 3

ORDER BY s.total_orders DESC
