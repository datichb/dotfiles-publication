import { authHeaders, queryString, type Status } from "./lib.ts";

export class ApiError extends Error {
  code: number;
  key: string; // code stable du serveur (« conflict », « push_rejected »…)
  details: string[];
  constructor(code: number, key = "", message = "", details: string[] = []) {
    super(message || "HTTP " + code);
    this.code = code;
    this.key = key;
    this.details = details;
  }
}

async function call<T>(method: "GET" | "POST", path: string, token: string): Promise<T> {
  let r: Response;
  try {
    r = await fetch(path, { method, headers: authHeaders(token), credentials: "omit", cache: "no-store" });
  } catch {
    throw new ApiError(0);
  }
  if (r.status === 502 && method === "POST") return (await r.json()) as T; // état renvoyé même hors ligne
  if (!r.ok) throw new ApiError(r.status);
  return (await r.json()) as T;
}

export const getStatus = (token: string) => call<Status>("GET", "/api/v1/status", token);
export const refresh = (token: string) => call<Status>("POST", "/api/v1/refresh", token);
// Lecture du contenu : /api/v1/<ressource>?<paramètres>
export const read = <T>(token: string, resource: string, params: Record<string, string> = {}) =>
  call<T>("GET", "/api/v1/" + resource + queryString(params), token);
// Écriture : le refus du serveur (message et détails) est rendu à l'écran.
export async function write(token: string, resource: string, body: unknown): Promise<{ commit: string; path: string }> {
  let r: Response;
  try {
    r = await fetch("/api/v1/" + resource, {
      method: "POST", headers: { ...authHeaders(token), "Content-Type": "application/json" },
      body: JSON.stringify(body), credentials: "omit", cache: "no-store",
    });
  } catch {
    throw new ApiError(0);
  }
  const data = (await r.json().catch(() => ({}))) as { commit?: string; path?: string; error?: string; message?: string; details?: string[] };
  if (!r.ok) throw new ApiError(r.status, data.error, data.message, data.details);
  return { commit: data.commit ?? "", path: data.path ?? "" };
}
