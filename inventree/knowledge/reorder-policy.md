# Reorder policy

## Reorder rule for parts a build is short of

When a build order is short of parts, purchasing orders what the build is missing. Work out each line from the shortfall, which is the required quantity minus the stock not allocated to other orders.

For passive components (resistors and capacitors): order the shortfall plus 10 % for placement attrition, then round up to the next multiple of 100 pieces. The smallest order line is 100 pieces. Example: a shortfall of 260 pieces gives 286, so order 300.

For all other parts: order the shortfall, rounded up to the supplier's pack size.

Do not top up to minimum stock on a shortage order. The weekly replenishment review does that, so that urgent orders stay small and are approved quickly.

## Reorder rule for stock below minimum (weekly replenishment)

Every Monday, purchasing reviews the parts below their minimum stock. Each is ordered up to twice its minimum stock, counting what is already on order. A part with a pending or placed order that covers the gap is not ordered again.

## Approval limit for purchase orders

A purchaser may place an order of up to USD 2,000. Above that, the purchasing manager approves the order before it is sent to the supplier. New orders stay pending in InvenTree until they are placed.
