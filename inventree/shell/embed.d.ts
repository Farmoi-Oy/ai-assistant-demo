/**
 * Types of the bridge the assistant serves at <assistant>/embed.js. The page loads it at runtime
 * (see shell.ts), so nothing of the assistant is bundled here.
 */
export interface HostFunction {
  name: string;
  description: string;
  inputSchema?: Record<string, unknown>;
  mode?: "read" | "write";
  confirm?: boolean;
  run: (args: Record<string, unknown>) => unknown | Promise<unknown>;
  timeoutMs?: number;
}

export interface FrameConnection {
  pushToken: () => Promise<void>;
  setHostFunctions: (hostFunctions: HostFunction[]) => void;
  disconnect: () => void;
}

export interface FrameConnectionOptions {
  assistantOrigin: string;
  getToken: () => string | Promise<string>;
  hostFunctions?: HostFunction[];
}

export declare function connectAssistantFrame(frame: HTMLIFrameElement, options: FrameConnectionOptions): FrameConnection;
