"""The assistant's server tools: what the model may read and change in InvenTree.

Each tool is a thin layer over InvenTree's REST API, called as the user. It exists to answer in a
few hundred tokens what the API answers in thousands, and to make one confirmed action of what
takes several calls. ``TOOLS`` is the single list the skill manifest and the URL routes are built
from.
"""

from __future__ import annotations

import math
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from typing import Any, Literal

from inventree_ai_assistant.client import InvenTreeApi, InvenTreeError

Arguments = Mapping[str, Any]
Result = dict[str, Any]

SEARCH_LIMIT = 15
LIST_LIMIT = 25


class BadArgument(ValueError):
    """An argument is missing or has the wrong type."""


@dataclass(frozen=True)
class ToolSpec:
    """One tool: how the skill manifest declares it and the function that runs it."""

    name: str
    description: str
    method: Literal["GET", "POST"]
    path: str  # relative to the tools root; ``{name}`` is an argument in the path
    mode: Literal["read", "write"]
    properties: Mapping[str, Any]
    required: tuple[str, ...]
    run: Callable[[InvenTreeApi, Arguments], Result]


# ---------- Arguments ----------


def _int(args: Arguments, name: str, default: int | None = None) -> int:
    """The whole number ``name``. Query strings carry it as text."""
    value = args.get(name, default)
    try:
        return int(str(value))
    except (TypeError, ValueError):
        raise BadArgument(f"{name} must be a whole number") from None


def _positive(value: Any, name: str) -> float:
    """``value`` as a quantity above zero."""
    try:
        number = float(value)
    except (TypeError, ValueError):
        raise BadArgument(f"{name} must be a number") from None
    if not math.isfinite(number) or number <= 0:
        raise BadArgument(f"{name} must be above zero")
    return number


def _flag(args: Arguments, name: str, default: bool = False) -> bool:
    """The yes/no argument ``name``."""
    value = args.get(name, default)
    return value if isinstance(value, bool) else str(value).lower() == "true"


def _number(value: Any) -> float | int:
    """A quantity without a pointless ``.0``."""
    number = round(float(value or 0), 4)
    return int(number) if number.is_integer() else number


# ---------- Shared lookups ----------


def required_quantity(bom_line: Mapping[str, Any], build_quantity: float) -> float:
    """What building ``build_quantity`` assemblies takes of one BOM line.

    The rule of InvenTree's ``BomItem.get_required_quantity``: quantity per piece, plus attrition
    (percent), plus the setup quantity, rounded up to the rounding multiple.
    """
    needed = float(bom_line["quantity"]) * float(bom_line.get("piece_count") or 1) * build_quantity
    needed *= 1 + float(bom_line.get("attrition") or 0) / 100
    needed += float(bom_line.get("setup_quantity") or 0)
    if multiple := float(bom_line.get("rounding_multiple") or 0):
        needed = math.ceil(needed / multiple) * multiple
    return needed


def _over_allocated(api: InvenTreeApi, part_id: int) -> float:
    """How much more of a part is allocated to orders than there is in stock.

    InvenTree reports such a part as 0 available, not as less than nothing, so this much more
    has to arrive before any of it is free again.
    """
    part = api.get(f"part/{part_id}/")
    allocated = sum(
        float(part.get(field) or 0)
        for field in ("allocated_to_build_orders", "allocated_to_sales_orders")
    )
    return max(0.0, allocated - float(part.get("total_in_stock") or 0))


def _preferred_supplier_part(api: InvenTreeApi, part_id: int) -> Result | None:
    """The part's primary supplier part, which is what InvenTree marks as the preferred one."""
    offers = api.list("company/part/", part=part_id, active=True, supplier_detail=True)
    primary = sorted((o for o in offers if o.get("primary")), key=lambda o: o["pk"])
    return _supplier_part(primary[0]) if primary else None


def _supplier_part(offer: Mapping[str, Any]) -> Result:
    """One supplier's offer of a part, by the ids a purchase order needs."""
    return {
        "supplier_part_id": offer["pk"],
        "supplier_id": offer["supplier"],
        "supplier": (offer.get("supplier_detail") or {}).get("name"),
        "sku": offer.get("SKU"),
        "primary": bool(offer.get("primary")),
    }


def _part_summary(part: Mapping[str, Any]) -> Result:
    """A part as a search result."""
    return {
        "part_id": part["pk"],
        "name": part.get("full_name") or part["name"],
        "description": part.get("description"),
        "category": part.get("category_name"),
        "in_stock": _number(part.get("total_in_stock")),
        "unallocated": _number(part.get("unallocated_stock")),
        "minimum_stock": _number(part.get("minimum_stock")),
        "on_order": _number(part.get("ordering")),
        "assembly": part.get("assembly"),
    }


# ---------- Read tools ----------


def search_parts(api: InvenTreeApi, args: Arguments) -> Result:
    """Parts matching a text, or those below their minimum stock."""
    low_stock = _flag(args, "low_stock")
    query = str(args.get("query") or "").strip()
    if not query and not low_stock:
        raise BadArgument("give a query, or set low_stock")
    filters: dict[str, Any] = {"active": True}
    if low_stock:
        filters |= {"low_stock": True, "virtual": False}
    parts = api.list("part/", limit=SEARCH_LIMIT, search=query or None, **filters)
    return {"parts": [_part_summary(p) for p in parts]}


def get_part_stock(api: InvenTreeApi, args: Arguments) -> Result:
    """How much of a part there is, and where it lies."""
    part_id = _int(args, "part_id")
    part = api.get(f"part/{part_id}/")
    items = api.list("stock/", part=part_id, in_stock=True, location_detail=True)
    items.sort(key=lambda i: -float(i["quantity"]))
    return {
        **_part_summary(part),
        "stock_items": [
            {
                "stock_item_id": i["pk"],
                "quantity": _number(i["quantity"]),
                "allocated": _number(i.get("allocated")),
                "location_id": i.get("location"),
                "location": (i.get("location_detail") or {}).get("pathstring"),
                "batch": i.get("batch") or None,
                "status": i.get("status_text"),
            }
            for i in items[:LIST_LIMIT]
        ],
        "stock_item_count": len(items),
    }


def get_part_bom(api: InvenTreeApi, args: Arguments) -> Result:
    """What a part is built from, and which assemblies use it."""
    part_id = _int(args, "part_id")
    lines = api.list("bom/", part=part_id, sub_part_detail=True)
    uses = api.list("bom/", limit=LIST_LIMIT, uses=part_id, part_detail=True)
    return {
        "bill_of_materials": [
            [
                line["sub_part"],
                line["sub_part_detail"]["full_name"],
                _number(line["quantity"]),
                _number(line.get("available_stock")),
            ]
            for line in lines
        ],
        "bill_of_materials_columns": ["part_id", "name", "quantity_per_assembly", "available"],
        "used_in": [
            {
                "part_id": line["part"],
                "name": line["part_detail"]["full_name"],
                "quantity_per_assembly": _number(line["quantity"]),
            }
            for line in uses
        ],
    }


def check_build_shortfall(api: InvenTreeApi, args: Arguments) -> Result:
    """Whether stock covers building more of an assembly, and what is missing if not."""
    quantity = _positive(args.get("quantity"), "quantity")
    if args.get("build_order_id") not in (None, ""):
        part_id = api.get(f"build/{_int(args, 'build_order_id')}/")["part"]
    else:
        part_id = _int(args, "part_id")
    part = api.get(f"part/{part_id}/")
    lines = api.list("bom/", part=part_id, sub_part_detail=True)
    if not lines:
        raise BadArgument("this part has no bill of materials, so it cannot be built")

    # A part may sit on several BOM lines, which share its stock.
    needed: dict[int, float] = {}
    by_part: dict[int, Mapping[str, Any]] = {}
    for line in lines:
        if line.get("consumable") or line.get("optional"):
            continue
        sub = line["sub_part"]
        needed[sub] = needed.get(sub, 0) + required_quantity(line, quantity)
        by_part[sub] = line

    missing = []
    for sub, need in needed.items():
        line = by_part[sub]
        available = sum(
            float(line.get(field) or 0)
            for field in (
                "available_stock",
                "available_substitute_stock",
                "available_variant_stock",
            )
        )
        if need > available:
            detail = line["sub_part_detail"]
            # Only a part with none of its own left can have promised more than there is.
            promised = 0 if float(line.get("available_stock") or 0) else _over_allocated(api, sub)
            missing.append(
                {
                    "part_id": sub,
                    "name": detail["full_name"],
                    "required": _number(need),
                    "available": _number(available),
                    "short_by": _number(need - available + promised),
                    "over_allocated": _number(promised),
                    "on_order": _number(line.get("on_order")),
                    "minimum_stock": _number(detail.get("minimum_stock")),
                    "preferred_supplier_part": _preferred_supplier_part(api, sub),
                }
            )
    missing.sort(key=lambda m: -m["short_by"])
    return {
        "assembly": {"part_id": part_id, "name": part["full_name"]},
        "quantity": _number(quantity),
        "can_build": not missing,
        "components_checked": len(needed),
        "components_short": len(missing),
        "shortfall": missing,
        "note": "required includes the BOM's attrition and setup quantities; available is stock "
        "not already allocated to other orders. over_allocated is what other orders have been "
        "promised beyond the stock; short_by includes it, as it has to arrive too",
    }


def list_build_orders(api: InvenTreeApi, args: Arguments) -> Result:
    """Build orders, open ones unless asked otherwise."""
    builds = api.list(
        "build/",
        limit=LIST_LIMIT,
        search=args.get("query") or None,
        outstanding=True if _flag(args, "open_only", True) else None,
    )
    return {
        "build_orders": [
            {
                "build_order_id": b["pk"],
                "reference": b["reference"],
                "title": b.get("title"),
                "part_id": b["part"],
                "part": b.get("part_name"),
                "quantity": _number(b["quantity"]),
                "completed": _number(b.get("completed")),
                "status": b.get("status_text"),
                "target_date": b.get("target_date"),
                "overdue": b.get("overdue"),
            }
            for b in builds
        ]
    }


def _order_summary(order: Mapping[str, Any]) -> Result:
    """A purchase order as a list entry."""
    return {
        "purchase_order_id": order["pk"],
        "reference": order["reference"],
        "supplier_id": order.get("supplier"),
        "supplier": order.get("supplier_name"),
        "description": order.get("description"),
        "status": order.get("status_text"),
        "lines": order.get("line_items"),
        "target_date": order.get("target_date"),
        "total_price": order.get("total_price"),
        "currency": order.get("order_currency"),
    }


def list_purchase_orders(api: InvenTreeApi, args: Arguments) -> Result:
    """Purchase orders, open ones unless asked otherwise."""
    orders = api.list(
        "order/po/",
        limit=LIST_LIMIT,
        search=args.get("query") or None,
        supplier=_int(args, "supplier_id") if args.get("supplier_id") else None,
        outstanding=True if _flag(args, "open_only", True) else None,
    )
    return {"purchase_orders": [_order_summary(o) for o in orders]}


def get_purchase_order(api: InvenTreeApi, args: Arguments) -> Result:
    """One purchase order with its lines."""
    order_id = _int(args, "purchase_order_id")
    order = api.get(f"order/po/{order_id}/")
    lines = api.list("order/po-line/", order=order_id, part_detail=True)
    return {
        **_order_summary(order),
        "items": [
            {
                "part_id": line.get("internal_part"),
                "part": line.get("internal_part_name"),
                "sku": line.get("sku"),
                "quantity": _number(line["quantity"]),
                "received": _number(line.get("received")),
            }
            for line in lines
        ],
    }


def get_supplier_parts(api: InvenTreeApi, args: Arguments) -> Result:
    """Who sells a part, under which numbers and at what price breaks."""
    part_id = _int(args, "part_id")
    offers = api.list("company/part/", part=part_id, active=True, supplier_detail=True)
    offers.sort(key=lambda o: (not o.get("primary"), o["pk"]))
    found = []
    for offer in offers[:8]:
        breaks = api.list("company/price-break/", part=offer["pk"])
        found.append(
            {
                **_supplier_part(offer),
                "price_breaks": [
                    [_number(b["quantity"]), _number(b["price"]), b.get("price_currency")]
                    for b in sorted(breaks, key=lambda b: float(b["quantity"]))[:5]
                ],
            }
        )
    return {
        "part_id": part_id,
        "supplier_parts": found,
        "price_break_columns": ["from_quantity", "unit_price", "currency"],
        "note": "primary marks the preferred supplier part",
    }


def search_stock_locations(api: InvenTreeApi, args: Arguments) -> Result:
    """Stock locations and their ids."""
    locations = api.list("stock/location/", limit=LIST_LIMIT, search=args.get("query") or None)
    return {
        "locations": [{"location_id": loc["pk"], "path": loc["pathstring"]} for loc in locations]
    }


# ---------- Write tools ----------


def _order_lines(args: Arguments) -> list[tuple[int, float]]:
    """The ``lines`` of a new purchase order as (supplier part id, quantity)."""
    lines = args.get("lines")
    if not isinstance(lines, list) or not lines:
        raise BadArgument("lines must be a list with at least one line")
    parsed = []
    for line in lines:
        if not isinstance(line, Mapping):
            raise BadArgument("each line needs supplier_part_id and quantity")
        parsed.append((_int(line, "supplier_part_id"), _positive(line.get("quantity"), "quantity")))
    return parsed


def create_purchase_order(api: InvenTreeApi, args: Arguments) -> Result:
    """A new, unsent purchase order with its lines. All lines are added or no order remains."""
    supplier_id = _int(args, "supplier_id")
    lines = _order_lines(args)
    for supplier_part_id, _ in lines:
        # Checked before anything is created, so a wrong id never leaves half an order.
        offer = api.get(f"company/part/{supplier_part_id}/")
        if offer["supplier"] != supplier_id:
            raise BadArgument(
                f"supplier part {supplier_part_id} belongs to supplier {offer['supplier']}, "
                f"not {supplier_id}"
            )
    order = api.post(
        "order/po/",
        {"supplier": supplier_id, "description": str(args.get("summary") or "")[:250]},
    )
    try:
        for supplier_part_id, quantity in lines:
            api.post(
                "order/po-line/",
                {
                    "order": order["pk"],
                    "part": supplier_part_id,
                    "quantity": quantity,
                    "auto_pricing": True,  # from the supplier's price breaks; off by default
                },
            )
    except InvenTreeError:
        api.delete(f"order/po/{order['pk']}/")
        raise
    return {
        "created": True,
        **_order_summary(api.get(f"order/po/{order['pk']}/")),
        "page": f"/web/purchasing/purchase-order/{order['pk']}",
        "note": "The order is pending: it has not been sent to the supplier.",
    }


def transfer_stock(api: InvenTreeApi, args: Arguments) -> Result:
    """Move a quantity of one stock item to another location."""
    item_id = _int(args, "stock_item_id")
    quantity = _positive(args.get("quantity"), "quantity")
    destination = _int(args, "location_id")
    item = api.get(f"stock/{item_id}/")
    if quantity > float(item["quantity"]):
        raise BadArgument(f"the stock item holds only {_number(item['quantity'])}")
    api.post(
        "stock/transfer/",
        {
            "items": [{"pk": item_id, "quantity": quantity}],
            "location": destination,
            "notes": str(args.get("summary") or "")[:250],
        },
    )
    location = api.get(f"stock/location/{destination}/")
    return {"moved": True, "quantity": _number(quantity), "to": location["pathstring"]}


def create_build_order(api: InvenTreeApi, args: Arguments) -> Result:
    """A new pending build order for an assembly."""
    build = api.post(
        "build/",
        {
            "part": _int(args, "part_id"),
            "quantity": _positive(args.get("quantity"), "quantity"),
            "title": str(args.get("title") or "")[:100],
        },
    )
    return {
        "created": True,
        "build_order_id": build["pk"],
        "reference": build["reference"],
        "page": f"/web/manufacturing/build-order/{build['pk']}",
    }


# ---------- The list ----------


def _id(what: str) -> dict[str, str]:
    """The schema of an id argument."""
    return {"type": "integer", "description": f"InvenTree's id of the {what}."}


_QUERY = {"type": "string", "description": "Text to search for."}
_OPEN_ONLY = {"type": "boolean", "description": "Only orders still open. Default: true."}
_QUANTITY = {"type": "number", "exclusiveMinimum": 0}
_SUMMARY = {
    "type": "string",
    "description": "One sentence the user reads before allowing the action: what will happen, "
    "with names (supplier, parts, places) and quantities, not ids.",
}

TOOLS: tuple[ToolSpec, ...] = (
    ToolSpec(
        "search_parts",
        "Search parts by name, number or keyword: ids, stock, minimum stock and quantity on "
        "order. With low_stock=true, the parts below their minimum stock.",
        "GET",
        "/parts",
        "read",
        {"query": _QUERY, "low_stock": {"type": "boolean"}},
        (),
        search_parts,
    ),
    ToolSpec(
        "get_part_stock",
        "Stock levels of one part: totals and each stock item with its quantity and location.",
        "GET",
        "/parts/{part_id}/stock",
        "read",
        {"part_id": _id("part")},
        ("part_id",),
        get_part_stock,
    ),
    ToolSpec(
        "get_part_bom",
        "The bill of materials of an assembly with available stock, and where the part is used.",
        "GET",
        "/parts/{part_id}/bom",
        "read",
        {"part_id": _id("part")},
        ("part_id",),
        get_part_bom,
    ),
    ToolSpec(
        "check_build_shortfall",
        "Answers 'can we build N more?': compares the bill of materials for N assemblies with "
        "available stock and lists each missing component with how many are short and its "
        "preferred supplier part. Give build_order_id (to build more of what that order makes) "
        "or the assembly's part_id.",
        "GET",
        "/build-shortfall",
        "read",
        {
            "quantity": {**_QUANTITY, "description": "How many assemblies to build."},
            "build_order_id": _id("build order"),
            "part_id": _id("assembly part"),
        },
        ("quantity",),
        check_build_shortfall,
    ),
    ToolSpec(
        "list_build_orders",
        "List build orders with part, quantity, progress and status.",
        "GET",
        "/build-orders",
        "read",
        {"query": _QUERY, "open_only": _OPEN_ONLY},
        (),
        list_build_orders,
    ),
    ToolSpec(
        "list_purchase_orders",
        "List purchase orders with supplier, status and total.",
        "GET",
        "/purchase-orders",
        "read",
        {"query": _QUERY, "supplier_id": _id("supplier"), "open_only": _OPEN_ONLY},
        (),
        list_purchase_orders,
    ),
    ToolSpec(
        "get_purchase_order",
        "One purchase order with its lines and what has been received.",
        "GET",
        "/purchase-orders/{purchase_order_id}",
        "read",
        {"purchase_order_id": _id("purchase order")},
        ("purchase_order_id",),
        get_purchase_order,
    ),
    ToolSpec(
        "get_supplier_parts",
        "Who sells a part: supplier parts with their numbers and price breaks. The primary one "
        "is the preferred supplier.",
        "GET",
        "/parts/{part_id}/suppliers",
        "read",
        {"part_id": _id("part")},
        ("part_id",),
        get_supplier_parts,
    ),
    ToolSpec(
        "search_stock_locations",
        "Find stock locations and their ids, for moving stock.",
        "GET",
        "/stock-locations",
        "read",
        {"query": _QUERY},
        (),
        search_stock_locations,
    ),
    ToolSpec(
        "create_purchase_order",
        "Create a pending purchase order with its lines. One order is for one supplier: use the "
        "supplier_id and supplier_part_id values from check_build_shortfall or "
        "get_supplier_parts. Before choosing quantities, search the knowledge documents for the "
        "company's reorder rule and apply it: the quantity to order is often more than the "
        "shortfall.",
        "POST",
        "/purchase-orders",
        "write",
        {
            "summary": _SUMMARY,
            "supplier_id": _id("supplier"),
            "lines": {
                "type": "array",
                "minItems": 1,
                "maxItems": 50,
                "items": {
                    "type": "object",
                    "properties": {
                        "supplier_part_id": _id("supplier part"),
                        "quantity": _QUANTITY,
                    },
                    "required": ["supplier_part_id", "quantity"],
                },
            },
        },
        ("summary", "supplier_id", "lines"),
        create_purchase_order,
    ),
    ToolSpec(
        "transfer_stock",
        "Move stock: a quantity of one stock item (from get_part_stock) to another location "
        "(from search_stock_locations).",
        "POST",
        "/stock-transfers",
        "write",
        {
            "summary": _SUMMARY,
            "stock_item_id": _id("stock item"),
            "quantity": _QUANTITY,
            "location_id": _id("destination location"),
        },
        ("summary", "stock_item_id", "quantity", "location_id"),
        transfer_stock,
    ),
    ToolSpec(
        "create_build_order",
        "Create a pending build order to make a quantity of an assembly.",
        "POST",
        "/build-orders",
        "write",
        {
            "title": {
                "type": "string",
                "description": "What the build is for, with the part name.",
            },
            "part_id": _id("assembly part"),
            "quantity": _QUANTITY,
        },
        ("title", "part_id", "quantity"),
        create_build_order,
    ),
)
