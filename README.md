# TalkerShip

A community and messaging platform built with React, Node.js, Supabase, Socket.IO (WebSockets), and WebRTC.

## Stack
- React + Vite: responsive web client
- Node.js + Express: API and realtime signaling
- Supabase: Auth, PostgreSQL, and Storage
- Socket.IO: realtime chat events and WebRTC signaling
- WebRTC: peer-to-peer voice foundation

## Local development
1. Install Node.js 20+ and create a Supabase project.
2. In the Supabase SQL Editor, run `supabase/schema.sql`.
3. Copy `.env.example` values into `client/.env.local` and `server/.env`.
4. Set the same Supabase project URL and anon key in both apps. Keep the service-role key server-side only.
5. Run `npm install`, then `npm run dev`.
6. Open http://localhost:5173. The API health endpoint is http://localhost:4000/api/health.

## Deploy
- Deploy `client` to Vercel with root directory `client`.
- Deploy `server` to Render with root directory `server`, build command `npm install`, start command `npm start`.
- Add environment variables from `.env.example` to each service.
- Set the deployed client URL as `CLIENT_ORIGIN` on the server.
- Add the deployed client URL to Supabase Auth's allowed redirect URLs.

## Current scope
This is the initial foundation: Supabase authentication, community-style UI, protected API health check, Socket.IO authentication/presence and WebRTC signaling events. Persistent chat, invitations, moderation, TURN infrastructure, and a production SFU are subsequent milestones.

## Safety and production
Never expose `SUPABASE_SERVICE_ROLE_KEY` in the browser. Enable RLS on every user-data table, configure backups and rate limits, and use HTTPS in production. The included WebRTC signaling is a small-room peer-to-peer foundation; larger voice rooms should use an SFU such as LiveKit or mediasoup.
