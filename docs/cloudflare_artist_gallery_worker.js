// Cloudflare Worker for Aaalice NAI Launcher - Cloud Artist Gallery (R2)
// Bindings required:
//   - R2 bucket: BUCKET
//   - Secret: AUTH_TOKEN

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
};

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (!env.AUTH_TOKEN) {
      return jsonResponse({ error: "Server AUTH_TOKEN not configured" }, 500);
    }
    const auth = request.headers.get("Authorization");
    if (auth !== `Bearer ${env.AUTH_TOKEN}`) {
      return jsonResponse({ error: "Unauthorized" }, 401);
    }

    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method === "GET" && path === "/health") {
      return jsonResponse({ ok: true });
    }

    if (request.method === "GET" && path === "/list") {
      const files = [];
      let cursor;
      do {
        const listed = await env.BUCKET.list({ cursor });
        for (const obj of listed.objects) {
          files.push({
            key: obj.key,
            size: obj.size,
            etag: obj.etag,
            uploaded: obj.uploaded.toISOString(),
          });
        }
        cursor = listed.truncated ? listed.cursor : undefined;
      } while (cursor);
      return jsonResponse({ files });
    }

    if (path.startsWith("/file/")) {
      const key = decodeURIComponent(path.slice(6));
      if (!key || key.includes("..") || key.startsWith("/")) {
        return jsonResponse({ error: "Invalid file key" }, 400);
      }

      if (request.method === "GET") {
        const obj = await env.BUCKET.get(key);
        if (!obj) return jsonResponse({ error: "Not found" }, 404);
        return new Response(obj.body, {
          headers: {
            "Content-Type": obj.httpMetadata?.contentType || "image/png",
            "ETag": obj.httpEtag,
            ...CORS_HEADERS,
          },
        });
      }

      if (request.method === "PUT") {
        await env.BUCKET.put(key, request.body, {
          httpMetadata: {
            contentType: request.headers.get("Content-Type") || "image/png",
          },
        });
        return jsonResponse({ ok: true, key });
      }

      if (request.method === "DELETE") {
        await env.BUCKET.delete(key);
        return jsonResponse({ ok: true, key });
      }
    }

    return jsonResponse({ error: "Not found" }, 404);
  },
};
