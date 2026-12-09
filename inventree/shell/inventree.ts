/**
 * What the side-by-side page knows about InvenTree: which page the user is on, the tools only the
 * page can run (opening a part, a filtered table or one of InvenTree's forms) and the user's own
 * API token. It uses InvenTree's public addresses and REST API, with the browser's InvenTree
 * session; forms.ts holds the clicking.
 */
import type { HostFunction } from "./embed";
import { FORMS, type LoadPage, type WantedPart, openForm, openOrderForm } from "./forms";

/** An authenticated GET of InvenTree's API, which raises when the answer is not a success. */
export type ApiGet = (path: string) => Promise<any>;

interface PageKind {
  /** The page's address in InvenTree's web interface, with the record's id as the first group. */
  address: RegExp;
  label: string;
  idName: string;
  /** Where the API serves the record. */
  record: (id: number) => string;
  describe: (id: number, record: Record<string, any>) => PageContext;
}

/** The page the user is on: in words for the model, and with the ids the server tools take. */
export interface PageContext {
  summary: string;
  data: Record<string, unknown>;
}

const partName = (record: Record<string, any>) => record.part_detail?.full_name ?? record.part_name;

const PAGES: PageKind[] = [
  {
    address: /^\/web\/part\/(\d+)(?=[/?#]|$)/,
    label: "part",
    idName: "part_id",
    record: (id) => `/api/part/${id}/`,
    describe: (id, record) => {
      const name = record.full_name ?? record.name;
      return { summary: `the part "${name}" (part_id ${id})`, data: { page: "part", part_id: id, name } };
    },
  },
  {
    address: /^\/web\/stock\/item\/(\d+)(?=[/?#]|$)/,
    label: "stock item",
    idName: "stock_item_id",
    record: (id) => `/api/stock/${id}/?part_detail=true`,
    describe: (id, record) => ({
      summary: `a stock item of "${partName(record)}" (stock_item_id ${id}, part_id ${record.part}, quantity ${record.quantity})`,
      data: { page: "stock item", stock_item_id: id, part_id: record.part, name: partName(record), quantity: record.quantity },
    }),
  },
  {
    address: /^\/web\/manufacturing\/build-order\/(\d+)(?=[/?#]|$)/,
    label: "build order",
    idName: "build_order_id",
    record: (id) => `/api/build/${id}/?part_detail=true`,
    describe: (id, record) => ({
      summary: `build order ${record.reference} (build_order_id ${id}), which builds "${partName(record)}" (part_id ${record.part}), quantity ${record.quantity}`,
      data: {
        page: "build order",
        build_order_id: id,
        reference: record.reference,
        title: record.title,
        part_id: record.part,
        name: partName(record),
        quantity: record.quantity,
      },
    }),
  },
  {
    address: /^\/web\/purchasing\/purchase-order\/(\d+)(?=[/?#]|$)/,
    label: "purchase order",
    idName: "purchase_order_id",
    record: (id) => `/api/order/po/${id}/?supplier_detail=true`,
    describe: (id, record) => ({
      summary: `purchase order ${record.reference} (purchase_order_id ${id}) to ${record.supplier_detail?.name ?? "a supplier"}`,
      data: { page: "purchase order", purchase_order_id: id, reference: record.reference, supplier_id: record.supplier },
    }),
  },
];

const TABLES: Record<string, { path: string; label: string }> = {
  low_stock: {
    path: "/web/part/category/index/parts?low_stock=true&active=true&virtual=false",
    label: "parts below minimum stock",
  },
  open_purchase_orders: {
    path: "/web/purchasing/index/purchaseorders?outstanding=true",
    label: "open purchase orders",
  },
  open_build_orders: {
    path: "/web/manufacturing/index/buildorder?outstanding=true",
    label: "open build orders",
  },
};

/** What `path`, an address in InvenTree's web interface, shows. */
export async function describePage(get: ApiGet, path: string): Promise<PageContext> {
  for (const kind of PAGES) {
    const id = Number(kind.address.exec(path)?.[1]);
    if (!id) continue;
    try {
      return kind.describe(id, await get(kind.record(id)));
    } catch {
      // The record is gone or not the user's to see: the id is still what "this" means.
      return { summary: `a ${kind.label} (${kind.idName} ${id})`, data: { page: kind.label, [kind.idName]: id } };
    }
  }
  if (/^\/web(\/home)?\/?([?#]|$)/.test(path)) return { summary: "the dashboard", data: { page: "dashboard" } };
  return { summary: `the InvenTree page ${path}`, data: { page: "other", path } };
}

/** InvenTree in the frame beside the assistant, as the page's tools use it. */
export interface InvenTreeApp {
  get: ApiGet;
  /** Shows another InvenTree address. */
  navigate: (path: string) => void;
  /** The same, for a tool that goes on to use the new page. */
  load: LoadPage;
}

// A form is a page to load and a few clicks, each of which waits for InvenTree.
const FORM_TIMEOUT_MS = 60_000;
const NOT_SAVED = "Nothing is saved yet: the user checks the form and presses InvenTree's own button.";

/**
 * The tools the assistant may run on the page. `page` is what the user was looking at when they
 * were declared and `current` reads it again.
 */
export function hostFunctions(page: PageContext, current: () => Promise<PageContext>, app: InvenTreeApp): HostFunction[] {
  return [
    {
      name: "get_current_page",
      // The summary is in the description too, but a model tends to trust what its chat already
      // says over a description that changed, so it is told to read the page again.
      description: `Reads the page the user is on in InvenTree. Call it for every new message that says "this" or "here" or asks about the page, even if you called it before: the user moves between pages during a chat, so earlier results and answers go stale. Right now: ${page.summary}.`,
      mode: "read",
      run: async () => (await current()).data,
    },
    {
      name: "open_part_page",
      description: "Show a part's page in InvenTree. Only when the user asks to see or open a part.",
      mode: "read",
      inputSchema: { type: "object", properties: { part_id: { type: "integer" } }, required: ["part_id"] },
      run: ({ part_id }) => {
        app.navigate(`/web/part/${Number(part_id)}/details`);
        return { opened: "part page" };
      },
    },
    {
      name: "open_filtered_table",
      description:
        "Show a filtered InvenTree table to the user: parts below minimum stock (low_stock), open purchase orders or open build orders. Use it when the user asks to be shown such a list.",
      mode: "read",
      inputSchema: {
        type: "object",
        properties: { table: { type: "string", enum: Object.keys(TABLES) } },
        required: ["table"],
      },
      run: ({ table }) => {
        const wanted = TABLES[String(table)]!;
        app.navigate(wanted.path);
        return { opened: wanted.label, note: "The table is now on screen. Say so in one short sentence." };
      },
    },
    // Both are "read": they change nothing, and InvenTree's form is where the user confirms.
    {
      name: "open_order_form",
      description:
        "Open InvenTree's Order Parts form with quantities filled in, for the user to finish and submit. Only when no tool of yours can create the order, or the user wants to do it in InvenTree. Several parts must all be below their minimum stock; any other part can only be opened alone. Apply the company's reorder policy to the quantities first.",
      mode: "read",
      inputSchema: {
        type: "object",
        properties: {
          parts: {
            type: "array",
            minItems: 1,
            maxItems: 25,
            items: {
              type: "object",
              properties: { part_id: { type: "integer" }, quantity: { type: "number", exclusiveMinimum: 0 } },
              required: ["part_id", "quantity"],
            },
          },
        },
        required: ["parts"],
      },
      timeoutMs: FORM_TIMEOUT_MS,
      run: async ({ parts }) => ({
        ...(await openOrderForm(app.get, app.load, parts as WantedPart[])),
        note: `${NOT_SAVED} In this form they choose or create a purchase order for each row and add the row to it.`,
      }),
    },
    {
      name: "open_inventree_form",
      description:
        "Open one of InvenTree's own forms for the user to finish and submit, for what no other tool of yours does. On a purchase order (id is its purchase_order_id): add_line_item, edit_order, issue_order (marks it as sent to the supplier), receive_items. On a part's stock (id is its part_id): count_stock, add_stock, remove_stock, transfer_stock.",
      mode: "read",
      inputSchema: {
        type: "object",
        properties: { form: { type: "string", enum: Object.keys(FORMS) }, id: { type: "integer" } },
        required: ["form", "id"],
      },
      timeoutMs: FORM_TIMEOUT_MS,
      run: async ({ form, id }) => {
        await openForm(app.load, String(form), Number(id));
        return { opened: "the form is on screen", note: `${NOT_SAVED} One press of it saves the whole form.` };
      },
    },
  ];
}

/**
 * The signed-in user's API token, named for the assistant. InvenTree shows a token only when it
 * is created, and creating one revokes the last of that name, so it is reused while it works.
 */
export function tokenSource(get: ApiGet, stillWorks: (token: string) => Promise<boolean>): () => Promise<string> {
  let known: string | undefined;
  return async () => {
    if (known && (await stillWorks(known))) return known;
    known = (await get("/api/user/me/token/?name=ai-assistant")).token as string;
    return known;
  };
}
