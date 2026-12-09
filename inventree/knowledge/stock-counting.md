# Stock counting

## Cycle counts

We count in cycles instead of closing for a yearly count.

| Class | What it holds | How often |
| --- | --- | --- |
| A | Parts that make up most of the stock value | Monthly |
| B | Other parts used in current builds | Quarterly |
| C | Everything else | Once a year |

A part is also counted whenever a picker finds fewer pieces than InvenTree shows.

Owner: stores.

## How to count

Count without looking at the recorded quantity first. Open reels are measured with the reel counter, and loose passives by weight. Enter the result as a stock count on the stock item in InvenTree, so that the history shows who counted and when.

## Differences

A difference of up to 2 % for passives, or none for all other parts, is booked directly. A larger difference is counted again by a second person. If it remains, the stores lead looks for open allocations and unbooked transfers before the new quantity is booked.
