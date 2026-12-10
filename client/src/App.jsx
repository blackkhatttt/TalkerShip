import React, { useEffect, useMemo, useState } from "react";
import { io } from "socket.io-client";
import { Anchor, Hash, Headphones, Plus, Settings, LogOut, Search, Send, Users, Compass, Menu, X, Mic, MicOff } from "lucide-react";
import { supabase, configReady } from "./lib/supabase.js";

const API = import.meta.env.VITE_API_URL || "http://localhost:4000";
const demoRooms = [{ id: "lobby", name: "the-lobby" }, { id: "plans", name: "weekend-plans" }, { id: "memes", name: "memes-and-fun" }];

export default function App() {
  const [session, setSession] = useState(null);
  const [profileName, setProfileName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [register, setRegister] = useState(false);
  const [error, setError] = useState("");
  const [room, setRoom] = useState(demoRooms[0]);
  const [message, setMessage] = useState("");
  const [messages, setMessages] = useState([]);
  const [socket, setSocket] = useState(null);
  const [online, setOnline] = useState(0);
  const [mobileMenu, setMobileMenu] = useState(false);
  const [micOn, setMicOn] = useState(false);
  const [stream, setStream] = useState(null);

  useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data: listener } = supabase.auth.onAuthStateChange((_event, next) => setSession(next));
    return () => listener.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (!session?.access_token) return;
    const s = io(import.meta.env.VITE_SOCKET_URL || API, { auth: { token: session.access_token } });
    s.on("connect", () => setError(""));
    s.on("connect_error", e => setError(e.message || "Realtime connection unavailable"));
    s.on("presence:count", setOnline);
    s.on("chat:message", item => setMessages(prev => [...prev, item]));
    setSocket(s);
    return () => s.disconnect();
  }, [session?.access_token]);

  useEffect(() => {
    if (!socket) return;
    socket.emit("room:join", { roomId: room.id });
    return () => socket.emit("room:leave", { roomId: room.id });
  }, [socket, room.id]);

  async function authenticate(e) {
    e.preventDefault(); setError("");
    if (!supabase) return setError("Add the Supabase URL and anon key to client/.env.local first.");
    const result = register
      ? await supabase.auth.signUp({ email, password, options: { data: { display_name: profileName.trim() } } })
      : await supabase.auth.signInWithPassword({ email, password });
    if (result.error) setError(result.error.message);
    else if (register && !result.data.session) setError("Check your email to confirm your account.");
  }
  async function send(e) {
    e.preventDefault();
    const content = message.trim();
    if (!content || !socket) return;
    socket.emit("chat:send", { roomId: room.id, content }, result => {
      if (result?.error) setError(result.error);
      else if (result?.message) setMessages(prev => [...prev, result.message]);
    });
    setMessage("");
  }
  async function toggleMic() {
    if (stream) { stream.getTracks().forEach(t => t.stop()); setStream(null); setMicOn(false); return; }
    try { const media = await navigator.mediaDevices.getUserMedia({ audio: true }); setStream(media); setMicOn(true); }
    catch { setError("Microphone permission was not granted."); }
  }

  if (!session) return <main className="auth-page">
    <section className="auth-visual"><div className="glow"/><div className="brand"><span className="brand-icon"><Anchor/></span> TalkerShip</div><p className="kicker">YOUR PEOPLE. YOUR SPACE.</p><h1>Good conversations<br/><em>start here.</em></h1><p className="subcopy">A home for your group chats, shared interests and everyday moments.</p><div className="floating-pill"><span className="pulse"/> Your crew is just a message away</div></section>
    <form className="auth-card" onSubmit={authenticate}><div className="brand compact"><span className="brand-icon"><Anchor/></span> TalkerShip</div><p className="kicker">{register ? "COME ABOARD" : "WELCOME BACK"}</p><h2>{register ? "Create your account" : "Sign in to your space"}</h2><p className="muted">{register ? "Set up your profile and meet your people." : "Pick up right where you left off."}</p>
      {!configReady && <div className="hint">Supabase isn't configured yet. Add the project URL and anon key to the client environment file.</div>}
      {register && <label>Display name<input value={profileName} onChange={e=>setProfileName(e.target.value)} minLength="2" maxLength="32" required placeholder="How people know you"/></label>}
      <label>Email<input type="email" value={email} onChange={e=>setEmail(e.target.value)} required placeholder="you@example.com"/></label>
      <label>Password<input type="password" value={password} onChange={e=>setPassword(e.target.value)} minLength="8" required placeholder="At least 8 characters"/></label>
      {error && <div className="error">{error}</div>}
      <button className="primary">{register ? "Create account" : "Sign in"}</button>
      <p className="switch">{register ? "Already have an account?" : "New around here?"} <button type="button" className="text-button" onClick={()=>{setRegister(!register);setError("");}}>{register ? "Sign in" : "Create an account"}</button></p>
    </form>
  </main>;

  const displayName = session.user.user_metadata?.display_name || session.user.email?.split("@")[0] || "Member";
  return <div className="app">
    <aside className="server-rail"><div className="brand-icon rail-brand"><Anchor/></div><div className="rail-line"/><button className="server active">TS</button><button className="server add" title="Create a community"><Plus/></button><div className="rail-bottom"><Compass/></div></aside>
    <aside className={`sidebar ${mobileMenu ? "open" : ""}`}><div className="space-title"><div><small>YOUR SPACE</small><h3>Family & Friends</h3></div><Users size={18}/></div><div className="channel-heading">TEXT CHANNELS <button title="Add channel"><Plus size={16}/></button></div>{demoRooms.map(r=><button key={r.id} onClick={()=>{setRoom(r);setMobileMenu(false);}} className={`room ${room.id===r.id?"selected":""}`}><Hash size={16}/>{r.name}</button>)}<div className="channel-heading voice-title">VOICE ROOM</div><button className="room"><Headphones size={16}/> hangout-room</button><div className="sidebar-tip"><div className="tip-symbol">✦</div><b>Make this space yours</b><p>Invite your people and make memories together.</p></div><div className="user-panel"><div className="avatar">{displayName.slice(0,1).toUpperCase()}</div><div className="user-info"><b>{displayName}</b><span>Online</span></div><button className="icon-btn" onClick={toggleMic} title="Microphone">{micOn?<Mic size={17}/>:<MicOff size={17}/>}</button><button className="icon-btn" onClick={()=>supabase.auth.signOut()} title="Sign out"><LogOut size={17}/></button></div></aside>
    <main className="chat"><header className="topbar"><button className="icon-btn mobile-toggle" onClick={()=>setMobileMenu(!mobileMenu)}>{mobileMenu?<X/>:<Menu/>}</button><div className="room-title"><Hash size={19}/><b>{room.name}</b><span className="divider"/> <small>Good vibes live here.</small></div><div className="top-tools"><span className="online-count"><i/> {online} online</span><button className="icon-btn"><Search/></button><button className="icon-btn"><Users/></button></div></header>
      <section className="messages"><div className="welcome"><div className="welcome-icon"><Hash/></div><h2>Welcome to #{room.name}</h2><p>This is the beginning of this conversation. Say hello!</p></div>{messages.map((m,i)=><article className="message" key={m.id||i}><div className="message-avatar">{(m.displayName||"M").slice(0,1).toUpperCase()}</div><div><div className="message-meta"><b>{m.displayName||"Member"}</b><time>{new Date(m.createdAt||Date.now()).toLocaleTimeString([], {hour:"2-digit",minute:"2-digit"})}</time></div><p>{m.content}</p></div></article>)}</section>
      <form className="composer" onSubmit={send}><button type="button" className="attach"><Plus/></button><input value={message} onChange={e=>setMessage(e.target.value)} placeholder={`Message #${room.name}`} maxLength="4000"/><button className="send" disabled={!message.trim()}><Send size={18}/></button></form>
      {error && <button className="toast" onClick={()=>setError("")}>{error} <X size={14}/></button>}
    </main>
  </div>;
}