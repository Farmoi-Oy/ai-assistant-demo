/**
 * The side-by-side page: InvenTree in a frame on the left and the assistant docked on the right,
 * so it stays while the user moves around InvenTree. InvenTree is not changed: the page is served
 * from InvenTree's own address, so it can read where the left frame is and send it elsewhere.
 *
 * This file is the page itself (frames, address bar, sign-in, dock); inventree.ts is what it
 * knows about InvenTree.
 */
import type { FrameConnection, connectAssistantFrame as Connect } from "./embed";
import { type PageContext, describePage, hostFunctions, tokenSource } from "./inventree";

/** Our address is this prefix and then InvenTree's, so reloads and bookmarks keep the page. */
const PREFIX = "/assistant";
const HOME = "/web/home";
// InvenTree changes pages without loading, which a frame's parent is not told about: it looks.
const ADDRESS_POLL_MS = 300;
// Signing in or out changes the address, which is checked at once; this catches an expired session.
const SESSION_POLL_MS = 5000;
const LOAD_TIMEOUT_MS = 20_000;
const LOAD_POLL_MS = 100;
const MIN_WIDTH = 320;
const MAX_WIDTH = 760;
const MIN_APP_WIDTH = 360;
const DEFAULT_WIDTH = 420;
const KEY_STEP = 24;

const element = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const app = element<HTMLIFrameElement>("app");
const dock = element("dock");
const divider = element("divider");
const slot = element("assistant");
const notice = element("notice");

async function get(path: string): Promise<any> {
  const response = await fetch(path, { headers: { accept: "application/json" } });
  if (!response.ok) throw Object.assign(new Error(`${response.status} from ${path}`), { status: response.status });
  return response.json();
}

/** The InvenTree address to show for ours. Anything that is not one of InvenTree's pages is home. */
function addressToShow(): string {
  const wanted = location.pathname.slice(PREFIX.length) + location.search + location.hash;
  return /^\/web([/?#]|$)/.test(wanted) ? wanted : HOME;
}

/** Where the left frame is, or nothing while it loads or if it has left InvenTree's address. */
function appAddress(): string | undefined {
  try {
    const { pathname, search, hash, protocol } = app.contentWindow!.location;
    return protocol.startsWith("http") ? pathname + search + hash : undefined;
  } catch {
    return undefined;
  }
}

const navigate = (path: string) => app.contentWindow?.location.assign(path);

/** Loads `path` in the left frame and waits until the new page has taken the old one's place. */
async function load(path: string): Promise<Document> {
  const before = app.contentDocument;
  navigate(path);
  const deadline = Date.now() + LOAD_TIMEOUT_MS;
  for (;;) {
    const now = app.contentDocument;
    if (now && now !== before && now.readyState === "complete" && appAddress()) return now;
    if (Date.now() > deadline) throw new Error("InvenTree did not load the page.");
    await new Promise((resolve) => setTimeout(resolve, LOAD_POLL_MS));
  }
}

// ---------- The assistant ----------

let assistantUrl = "";
// The bridge comes from the assistant itself (<assistant>/embed.js), loaded in start().
let connectAssistantFrame: typeof Connect;
let assistant: { user: string; connection: FrameConnection } | undefined;
let address = "";
let described = 0;

const current = () => describePage(get, appAddress() ?? address);
const functionsFor = (page: PageContext) => hostFunctions(page, current, { get, navigate, load });

/** Tells the assistant what is on the left now. A slower, older answer is dropped. */
async function describeAddress(): Promise<void> {
  if (!assistant) return;
  const turn = ++described;
  const page = await describePage(get, address);
  if (turn === described) assistant?.connection.setHostFunctions(functionsFor(page));
}

function showAssistant(user: string): void {
  const origin = new URL(assistantUrl).origin;
  const frame = document.createElement("iframe");
  frame.title = "Assistant";
  frame.allow = "clipboard-write";
  slot.replaceChildren(frame);
  // Listening starts before the page loads, so its first message is not missed.
  const connection = connectAssistantFrame(frame, {
    assistantOrigin: origin,
    getToken: tokenSource(get, async (token) => {
      const check = await fetch("/plugin/ai-assistant/identity/", {
        headers: { Authorization: `Bearer ${token}` },
        credentials: "omit",
      });
      return check.ok;
    }),
    hostFunctions: functionsFor({ summary: "a page that is still loading", data: {} }),
  });
  assistant = { user, connection };
  frame.src = `${origin}/embed`;
  notice.hidden = true;
  void describeAddress();
}

function hideAssistant(message: string): void {
  assistant?.connection.disconnect();
  assistant = undefined;
  slot.replaceChildren();
  notice.textContent = message;
  notice.hidden = false;
}

// ---------- Who is signed in ----------

let checking = false;
let checkAgain = false;

/** Shows the signed-in user their own assistant, and nobody an assistant when signed out. */
async function checkSession(): Promise<void> {
  if (checking) {
    checkAgain = true;
    return;
  }
  checking = true;
  try {
    const user = String((await get("/api/user/me/")).username);
    if (assistant?.user !== user) {
      // A new frame, so nothing of the previous user's chat is on screen.
      hideAssistant("");
      showAssistant(user);
    }
  } catch (error) {
    const status = (error as { status?: number }).status;
    // Any other failure (InvenTree restarting, no network) says nothing about who is signed in.
    if (status === 401 || status === 403) hideAssistant("Sign in to InvenTree to use the assistant.");
  } finally {
    checking = false;
    if (checkAgain) {
      checkAgain = false;
      void checkSession();
    }
  }
}

// ---------- Following the left frame ----------

function follow(): void {
  const now = appAddress();
  const title = app.contentDocument?.title;
  if (title && document.title !== title) document.title = title;
  if (!now?.startsWith("/web") || now === address) return;
  address = now;
  history.replaceState(null, "", PREFIX + now);
  void checkSession();
  void describeAddress();
}

// ---------- The dock ----------

function stored(key: string): string | null {
  try {
    return localStorage.getItem(`aia.dock.${key}`);
  } catch {
    return null;
  }
}

function store(key: string, value: string): void {
  try {
    localStorage.setItem(`aia.dock.${key}`, value);
  } catch {
    // Storage is blocked: the dock starts as it would the first time.
  }
}

let width = Number(stored("width")) || DEFAULT_WIDTH;

function setWidth(wanted: number): void {
  const most = Math.max(MIN_WIDTH, Math.min(MAX_WIDTH, innerWidth - MIN_APP_WIDTH));
  width = Math.round(Math.min(most, Math.max(MIN_WIDTH, wanted)));
  document.body.style.setProperty("--dock-width", `${width}px`);
  divider.setAttribute("aria-valuenow", String(width));
  divider.setAttribute("aria-valuemin", String(MIN_WIDTH));
  divider.setAttribute("aria-valuemax", String(most));
}

/** Hiding keeps the assistant's frame, so its chat is there when the dock is opened again. */
function setOpen(open: boolean): void {
  document.body.dataset.dock = open ? "open" : "closed";
  store("open", String(open));
}

function setUpDock(): void {
  setWidth(width);
  setOpen(stored("open") !== "false");
  element("hide").addEventListener("click", () => {
    setOpen(false);
    element("show").focus();
  });
  element("show").addEventListener("click", () => {
    setOpen(true);
    element("hide").focus();
  });
  divider.addEventListener("pointerdown", (event) => {
    divider.setPointerCapture(event.pointerId);
    // The frames would take the pointer's moves for themselves.
    document.body.classList.add("resizing");
  });
  divider.addEventListener("pointermove", (event) => {
    if (divider.hasPointerCapture(event.pointerId)) setWidth(dock.getBoundingClientRect().right - event.clientX);
  });
  divider.addEventListener("lostpointercapture", () => {
    document.body.classList.remove("resizing");
    store("width", String(width));
  });
  divider.addEventListener("keydown", (event) => {
    if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
    event.preventDefault();
    setWidth(width + (event.key === "ArrowLeft" ? KEY_STEP : -KEY_STEP));
    store("width", String(width));
  });
  addEventListener("resize", () => setWidth(width));
}

async function start(): Promise<void> {
  setUpDock();
  app.src = addressToShow();
  assistantUrl = (await get(`${PREFIX}/config.json`)).assistantUrl;
  ({ connectAssistantFrame } = await import(`${new URL(assistantUrl).origin}/embed.js`));
  setInterval(follow, ADDRESS_POLL_MS);
  setInterval(() => void checkSession(), SESSION_POLL_MS);
  void checkSession();
}

void start();
