# Build procedure

## Before a build starts

1. The planner creates the build order in InvenTree with the quantity and a target date.
2. The planner checks the bill of materials against available stock. Stock already allocated to another order does not count.
3. If parts are missing, purchasing is asked to order them under the reorder policy. The build is not issued until every part is in stock or has a confirmed delivery date.

Owner: production.

## Allocation and kitting

Allocate stock in InvenTree before picking it. Use the oldest batch first. Pick a kit for one build order at a time and label it with the order reference.

## Assembly

Follow the current revision of the work instruction. The first board of each build is inspected by a second person before the rest are assembled. Record used quantities, including parts lost to placement, in the build order.

## Closing

Completed assemblies are received to stock as build outputs after they pass test. Unused parts go back to their location the same day. The planner closes the build order when its outputs and consumed stock agree with the shop floor.
