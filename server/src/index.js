import "dotenv/config";
import express from "express";
import cors from "cors";
import http from "node:http";
import { Server } from "socket.io";
import { createClient } from "@supabase/supabase-js";

const required = ["SUPABASE_URL", "SUPABASE_ANON_KEY"];
const missing = required.filter(key => !process.env[key]);
if (missing.length) console.warn(`Missing server environment variables: ${missing.join(", ")}`);

const supabase = process.env.SUPABASE_URL && process.env.SUPABASE_ANON_KEY
  ? createClient(process.env.SUPABASE_URL, process.env.SUPABASE_ANON_KEY, { auth: { persistSession: false } })
  : null;

const app = express();
app.use(cors({ origin: process.env.CLIENT_ORIGIN || "http://localhost:5173", credentials: true }));
app.use(express.json({ limit: "1mb" }));
app.get("/api/health", (_req, res) => res.json({ ok: true, service: "talkership-api" }));

async function authenticate(token) {
  if (!supabase || !token) return null;
  const { data, error } = await supabase.auth.getUser(token);
  return error ? null : data.user;
}
app.get("/api/me", async (req, res) => {
  const token = (req.headers.authorization || "").replace(/^Bearer\s+/i, "");
  const user = await authenticate(token);
  if (!user) return res.status(401).json({ error: "Unauthorized" });
  res.json({ id: user.id, email: user.email, displayName: user.user_metadata?.display_name || user.email });
});

const server = http.createServer(app);
const io = new Server(server, { cors: { origin: process.env.CLIENT_ORIGIN || "http://localhost:5173", methods: ["GET", "POST"] } });

io.use(async (socket, next) => {
  const user = await authenticate(socket.handshake.auth?.token);
  if (!user) return next(new Error("Please sign in again"));
  socket.user = user;
  next();
});

const roomMembers = new Map();
io.on("connection", socket => {
  socket.on("room:join", ({ roomId } = {}) => {
    if (typeof roomId !== "string" || roomId.length > 80) return;
    socket.join(`chat:${roomId}`);
    const count = io.sockets.adapter.rooms.get(`chat:${roomId}`)?.size || 0;
    io.to(`chat:${roomId}`).emit("presence:count", count);
  });
  socket.on("room:leave", ({ roomId } = {}) => {
    if (typeof roomId !== "string") return;
    socket.leave(`chat:${roomId}`);
    const count = io.sockets.adapter.rooms.get(`chat:${roomId}`)?.size || 0;
    io.to(`chat:${roomId}`).emit("presence:count", count);
  });
  socket.on("chat:send", ({ roomId, content } = {}, ack = () => {}) => {
    if (typeof roomId !== "string" || typeof content !== "string" || !content.trim() || content.length > 4000) {
      return ack({ error: "Message is empty or too long." });
    }
    const room = `chat:${roomId}`;
    if (!socket.rooms.has(room)) return ack({ error: "Join the room before sending a message." });
    const message = {
      id: crypto.randomUUID(),
      roomId,
      userId: socket.user.id,
      displayName: socket.user.user_metadata?.display_name || socket.user.email?.split("@")[0] || "Member",
      content: content.trim(),
      createdAt: new Date().toISOString()
    };
    io.to(room).emit("chat:message", message);
    ack({ message });
  });

  // WebRTC signaling relay. Media stays peer-to-peer; this server only forwards setup data.
  for (const event of ["rtc:offer", "rtc:answer", "rtc:ice"]) {
    socket.on(event, ({ target, ...payload } = {}) => {
      if (typeof target !== "string" || target === socket.id) return;
      io.to(target).emit(event, { from: socket.id, ...payload });
    });
  }
  socket.on("disconnecting", () => {
    for (const room of socket.rooms) {
      if (room.startsWith("chat:")) {
        const count = Math.max(0, (io.sockets.adapter.rooms.get(room)?.size || 1) - 1);
        socket.to(room).emit("presence:count", count);
      }
    }
  });
});

const port = Number(process.env.PORT || 4000);
server.listen(port, "0.0.0.0", () => console.log(`TalkerShip API listening on ${port}`));
