# archipelago_screening_test
3.1
1. create a query designed as a view from existing tables to fulfill the required tasks of reports, this helps teams to focus on looking at data quality and accuracy rather than report formatting or query design.
2. design the view's query based on available data, if missing then must acquired data first --> run on scheduler to make sure it runs at specified time --> design reports or visualizations from the view as source
3. Use schedulers and connect it to visualization or reporting tools with filters, score cards, charts, and tables to help user visibility
4. Based on timely needs, low stock --> weekly report --> revenue --> churn of customers. this order make sure that what the company needs most will be covered first and prioritized to ensure smooth business flow

3.2
1. The most probable root cause is the date range filters. there is no specific range taken from the query which just sums up all the data from jan 1st 2024. millions of data for a day can be loaded quite fast, but if being multiplied to tens or hundreds of days, that will be a different story especially it has aggregation functions and joins so it will not only show the table in raw.
2. set date filter, try for shorter term, like specific date
3. create index for order data and then apply subquery or cte to filter transaction on specified date
4.
WITH order_chosen AS(
SELECT
  o.id,
  o.customer_id,
  o.total_amount
FROM
  orders
WHERE
  o.order_date >='2024-01-01'
)

SELECT
    c.name,
    c.email,
    COUNT(o.id) as order_count,
    SUM(o.total_amount) as total_revenue
FROM customers c
LEFT JOIN order_chosen o ON c.id = o.customer_id
GROUP BY c.id, c.name, c.email
HAVING COUNT(o.id) > 5
ORDER BY total_revenue DESC;
