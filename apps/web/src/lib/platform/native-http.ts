// ADR-1090: requests sent through the app's native HTTP stack (CapacitorHttp)
// instead of the web view's fetch. Android throttles the web view's requests
// after about 5 minutes in the background, so a live location shared in a
// message would stop reaching the server; the native stack is not throttled.
// Only used inside the store apps; @capacitor/core loads lazily.

export type NativeRequest = {
  method: string;
  headers: Record<string, string>;
  /** A JSON body as an object: the native stacks serialize it themselves. */
  body?: unknown;
  timeoutMs: number;
};

type HttpResponse = { status: number; data: unknown; headers: Record<string, string> };

/** The native answer as a fetch Response, so callers read it the same way. */
export function responseOf(answer: HttpResponse): Response {
  const empty = answer.status === 204 || answer.status === 205 || answer.status === 304;
  const body = empty || answer.data == null || answer.data === "" ? null : typeof answer.data === "string" ? answer.data : JSON.stringify(answer.data);
  return new Response(body, { status: answer.status, headers: answer.headers });
}

export async function nativeFetch(url: string, request: NativeRequest): Promise<Response> {
  const { CapacitorHttp } = await import("@capacitor/core");
  const answer = await CapacitorHttp.request({
    url: new URL(url, window.location.href).toString(),
    method: request.method,
    headers: request.headers,
    data: request.body,
    responseType: "text",
    ...(request.timeoutMs > 0 ? { connectTimeout: request.timeoutMs, readTimeout: request.timeoutMs } : {}),
  });
  return responseOf(answer as HttpResponse);
}
