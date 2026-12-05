const MAX_BODY_BYTES = 64 * 1024;
const MAX_MESSAGES = 30;
const MAX_TOKENS = 360;
const DEFAULT_MODEL = "@cf/aisingapore/gemma-sea-lion-v4-27b-it";
const requestTimes = new Map();

function json(data, status = 200) {
  return Response.json(data, { status, headers: { "cache-control": "no-store" } });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/health") {
      return json({ ok: true, configured: Boolean(env.AI) });
    }
    if (request.method !== "POST" || url.pathname !== "/v1/assistant") {
      return json({ error: "Not found" }, 404);
    }

    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    const now = Date.now();
    const recent = (requestTimes.get(ip) || []).filter((time) => now - time < 60_000);
    if (recent.length >= 20) return json({ error: "Rate limit exceeded. Try again shortly." }, 429);
    recent.push(now);
    requestTimes.set(ip, recent);
    if (requestTimes.size > 10_000) requestTimes.clear();

    const length = Number(request.headers.get("content-length") || 0);
    if (length > MAX_BODY_BYTES) return json({ error: "Request is too large" }, 413);
    let bodyText;
    try {
      bodyText = await request.text();
      if (new TextEncoder().encode(bodyText).length > MAX_BODY_BYTES) return json({ error: "Request is too large" }, 413);
    } catch {
      return json({ error: "Could not read request" }, 400);
    }

    let input;
    try { input = JSON.parse(bodyText); }
    catch { return json({ error: "Invalid JSON" }, 400); }

    if (!Array.isArray(input.messages) || input.messages.length === 0 || input.messages.length > MAX_MESSAGES ||
        input.messages.some((message) => !message || !["system", "user", "assistant"].includes(message.role) || typeof message.content !== "string")) {
      return json({ error: "Invalid messages" }, 400);
    }

    // Chat clients may include an assistant greeting before the first user
    // turn, or restore an interrupted transcript ending in a user turn.
    // Workers AI's chat template requires user/assistant turns to alternate.
    const systemMessages = input.messages.filter((message) => message.role === "system");
    const turns = [];
    for (const message of input.messages) {
      if (message.role === "system") continue;
      const previous = turns[turns.length - 1];
      if (message.role === "assistant" && (!previous || previous.role !== "user")) {
        continue;
      }
      if (message.role === "user" && previous?.role === "user") {
        previous.content = `${previous.content}\n\n${message.content}`;
        continue;
      }
      turns.push({ role: message.role, content: message.content });
    }
    if (!turns.some((message) => message.role === "user")) {
      return json({ error: "A user message is required." }, 400);
    }
    input.messages = [...systemMessages, ...turns];

    const requestedTokens = Number(input.max_output_tokens) || 220;
    const maxTokens = Math.min(Math.max(Math.floor(requestedTokens), 1), MAX_TOKENS);
    const temperature = Math.min(Math.max(Number(input.temperature) || 0.3, 0), 1);
    try {
      const stream = await env.AI.run(env.AI_MODEL || DEFAULT_MODEL, {
        messages: input.messages,
        max_tokens: maxTokens,
        temperature,
        stream: true,
      });
      return new Response(stream, {
        headers: {
          "content-type": "text/event-stream; charset=utf-8",
          "cache-control": "no-cache, no-transform",
          "x-content-type-options": "nosniff",
        },
      });
    } catch (error) {
      console.error("Workers AI inference failed", error);
      const detail = String(error?.message || error).slice(0, 400);
      const lowerDetail = detail.toLowerCase();
      let status = 503;
      let message = "Workers AI inference failed. Check the detail and Worker logs.";
      if (/\b3036\b/.test(detail)) {
        status = 429;
        message = "The Workers AI daily neuron allowance has been reached.";
      } else if (/\b3040\b|capacity temporarily exceeded/.test(lowerDetail)) {
        status = 429;
        message = "Workers AI is temporarily out of capacity. Try again shortly.";
      } else if (/\b5035\b/.test(detail)) {
        status = 403;
        message = "This Workers AI model requires a paid plan.";
      } else if (/\b5007\b|no such model|conversation roles must alternate/.test(lowerDetail)) {
        status = 400;
        message = "Workers AI rejected the model or request format.";
      } else if (/\b3007\b|\b3008\b/.test(detail)) {
        status = 408;
        message = "Workers AI timed out or the request was aborted.";
      }
      return json({ error: message, detail }, status);
    }
  },
};
