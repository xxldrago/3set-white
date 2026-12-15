// Local stand-in for api.telegram.org for mobile UAT tests.
// Logs method names only. Never logs tokens or request bodies.
// Usage: node telegram_stub.mjs [port]   (default port 3199)
import http from "node:http";

const port = Number(process.argv[2] || process.env.STUB_PORT || 3199);
let messageId = 1;

const server = http.createServer((req, res) => {
  const url = req.url || "/";
  const method = url.split("?")[0].split("/").pop();
  req.resume();
  req.on("end", () => {
    console.log(`stub: ${req.method} ${method}`);
    res.setHeader("content-type", "application/json");
    if (method === "getMe") {
      res.end(
        JSON.stringify({
          ok: true,
          result: { id: 1, is_bot: true, first_name: "Stub", username: "stub_bot" },
        }),
      );
      return;
    }
    if (method === "sendMessage" || method === "editMessageText") {
      res.end(
        JSON.stringify({
          ok: true,
          result: {
            message_id: messageId++,
            date: Math.floor(Date.now() / 1000),
            chat: { id: 900000001, type: "private" },
            text: "stub",
          },
        }),
      );
      return;
    }
    res.end(JSON.stringify({ ok: true, result: true }));
  });
});

server.listen(port, "127.0.0.1", () => {
  console.log(`telegram stub on 127.0.0.1:${port}`);
});
