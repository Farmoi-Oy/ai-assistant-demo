/**
 * Opens InvenTree's own forms for what no server tool does, by clicking what the user would
 * click. Nothing here submits a form: the user checks it and presses InvenTree's button, and
 * InvenTree applies their permissions. The buttons are found by the labels InvenTree 1.7.4 gives
 * them, so check this file when the InvenTree version changes.
 */
import type { ApiGet } from "./inventree";

/** Loads an InvenTree address in the app's frame and returns the new page's document. */
export type LoadPage = (path: string) => Promise<Document>;

/** How long one control may take to appear: InvenTree loads its page, then the data. */
const CONTROL_TIMEOUT_MS = 12_000;
const POLL_MS = 100;
// A table's rows can be replaced once more just after they first appear.
const SETTLE_MS = 500;

const LOW_STOCK_TABLE = "/web/part/category/index/parts?low_stock=true&active=true&virtual=false";

const NOT_OFFERED =
  "InvenTree does not offer this here to this user: either their role does not allow it, or the record's state does not.";

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** What `find` returns, as soon as it returns something. Raises with `failure` if it never does. */
async function waitFor<T>(find: () => T | null | undefined | false, failure: string, timeout = CONTROL_TIMEOUT_MS): Promise<T> {
  const deadline = Date.now() + timeout;
  for (;;) {
    const found = find();
    if (found) return found;
    if (Date.now() > deadline) throw new Error(failure);
    await sleep(POLL_MS);
  }
}

const labelled = (label: string) => `[aria-label="${label}"]`;

/** A step of a form's way in: finds the control to click. */
type Step = (page: Document) => HTMLElement | null | undefined;

const control =
  (label: string): Step =>
  (page) =>
    page.querySelector<HTMLElement>(labelled(label));

/** A button InvenTree gives no label, found by its English text. */
const button =
  (text: string): Step =>
  (page) =>
    [...page.querySelectorAll<HTMLElement>("button")].find((b) => b.textContent?.trim() === text);

/** The box that selects every row, once the table has rows. */
const everyRow: Step = (page) =>
  page.querySelector('table tbody input[type="checkbox"]')
    ? page.querySelector<HTMLElement>('table thead input[type="checkbox"]')
    : null;

async function click(page: Document, step: Step): Promise<void> {
  const target = await waitFor(() => {
    const found = step(page);
    return found && !(found as HTMLButtonElement).disabled ? found : null;
  }, NOT_OFFERED);
  target.click();
}

const dialog = (page: Document) =>
  waitFor(() => page.querySelector<HTMLElement>('[role="dialog"]'), "InvenTree did not open the form.");

interface FormKind {
  /** The id the form is opened for, as the server tools name it. */
  idName: "purchase_order_id" | "part_id";
  path: (id: number) => string;
  /** What to click, in order, to open the form. */
  steps: Step[];
}

const orderLines = (id: number) => `/web/purchasing/purchase-order/${id}/line-items`;
const partPage = (id: number) => `/web/part/${id}/details`;

const stockForm = (operation: string): FormKind => ({
  idName: "part_id",
  path: partPage,
  steps: [control("action-menu-stock-actions"), control(`action-menu-stock-actions-${operation}`)],
});

/** The forms the assistant may open. Cancelling and deleting are left to the user on purpose. */
export const FORMS: Record<string, FormKind> = {
  add_line_item: {
    idName: "purchase_order_id",
    path: orderLines,
    steps: [control("action-menu-add-line-item"), control("action-menu-add-line-item-add-line-item")],
  },
  edit_order: {
    idName: "purchase_order_id",
    path: orderLines,
    steps: [control("action-menu-order-actions"), control("action-menu-order-actions-edit")],
  },
  issue_order: { idName: "purchase_order_id", path: orderLines, steps: [button("Issue Order")] },
  receive_items: {
    idName: "purchase_order_id",
    path: orderLines,
    steps: [everyRow, control("action-button-receive-items")],
  },
  count_stock: stockForm("count-stock"),
  add_stock: stockForm("add-stock"),
  remove_stock: stockForm("remove-stock"),
  transfer_stock: stockForm("transfer-stock"),
};

/** Opens the form `name` for the record `id`. */
export async function openForm(load: LoadPage, name: string, id: number): Promise<void> {
  const kind = FORMS[name]!;
  const page = await load(kind.path(id));
  for (const step of kind.steps) {
    await click(page, step);
    await sleep(SETTLE_MS);
  }
  await dialog(page);
}

export interface WantedPart {
  part_id: number;
  quantity: number;
}

export interface OrderForm {
  /** The parts now in the form, with the quantity filled in. */
  filled: { part: string; quantity: number }[];
  /** The parts the form could not take, which have to be ordered one at a time. */
  left_out: { part_id: number; part: string }[];
}

/** Types `value` into an input of the framed page, in a way InvenTree's form notices. */
function type(input: HTMLInputElement, value: string): void {
  const view = input.ownerDocument.defaultView!;
  Object.getOwnPropertyDescriptor(view.HTMLInputElement.prototype, "value")!.set!.call(input, value);
  input.dispatchEvent(new view.Event("input", { bubbles: true }));
  input.dispatchEvent(new view.FocusEvent("focusout", { bubbles: true }));
}

const rows = (form: HTMLElement) =>
  [...form.querySelectorAll<HTMLTableRowElement>("tbody tr")].filter((row) =>
    row.querySelector(labelled("number-field-quantity")),
  );

/** Whether the row is the part's: one of its cells holds just the part's name. */
const isRowOf = (row: HTMLTableRowElement, names: string[]) =>
  [...row.cells].some((cell) => names.includes(cell.textContent?.trim() ?? ""));

/**
 * Opens InvenTree's "Order Parts" form with a quantity filled in for each wanted part. InvenTree
 * opens it for one part from the part's page, and for several only from rows selected in a table:
 * several are therefore taken from the parts below minimum stock.
 */
export async function openOrderForm(get: ApiGet, load: LoadPage, wanted: WantedPart[]): Promise<OrderForm> {
  const parts = await Promise.all(
    wanted.map(async ({ part_id, quantity }) => {
      const record = await get(`/api/part/${part_id}/`);
      return { part_id, quantity, names: [record.name, record.full_name] as string[] };
    }),
  );
  let page: Document;
  if (parts.length === 1) {
    page = await load(partPage(parts[0]!.part_id));
    await click(page, control("action-menu-stock-actions"));
    await click(page, control("action-menu-stock-actions-order"));
  } else {
    page = await load(LOW_STOCK_TABLE);
    await click(page, everyRow);
    await sleep(SETTLE_MS);
    await click(page, control("action-menu-part-actions"));
    await click(page, control("action-menu-part-actions-order-parts"));
  }
  const form = await dialog(page);
  await waitFor(() => rows(form).length > 0, "InvenTree opened the order form without any part.");
  await sleep(SETTLE_MS);

  const filled: OrderForm["filled"] = [];
  const found = new Set<number>();
  const matched = rows(form).map((row) => {
    const part = parts.find((p) => !found.has(p.part_id) && isRowOf(row, p.names));
    if (part) found.add(part.part_id);
    return { row, part };
  });
  if (!found.size) {
    throw new Error(
      parts.length === 1
        ? "InvenTree's order form did not list the part."
        : "None of these parts is in the list below minimum stock. Open the order form for one part at a time.",
    );
  }
  // From the last row up, so that removing one does not move those still to be visited.
  for (const { row, part } of matched.reverse()) {
    if (!part) {
      row.querySelector<HTMLElement>(labelled("action-button-remove-this-row"))?.click();
    } else {
      type(row.querySelector<HTMLInputElement>(labelled("number-field-quantity"))!, String(part.quantity));
      filled.unshift({ part: part.names[0]!, quantity: part.quantity });
    }
    await sleep(POLL_MS);
  }
  return {
    filled,
    left_out: parts.filter((p) => !found.has(p.part_id)).map((p) => ({ part_id: p.part_id, part: p.names[0]! })),
  };
}
