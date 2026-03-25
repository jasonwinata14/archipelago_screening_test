Part 1
1. 1M+ customers, 10M+ orders, and 50M+ order items
Possible issues are loading time of query might be long especially if many aggregation functions are performed and no filters done in CTE or subquery to minimize data
2. Indexes
-email in customers that can fill up name, created_at, and country
-product name in products that can fill up category, price, stock
-product_id in order_items can fill up unit_price
-total_amount in orders can be indexed from quantity*price calculation in order_items
-
3. Improvements
-Remove unit_price from order_items OR price from products
-Remove total_amount from orders
Why? It can be calculated from other fields across tables, therefore may help to minimize storage cost
