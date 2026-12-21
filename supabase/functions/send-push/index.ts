// GTH 폰 알림 보내기 (Supabase Edge Function: send-push)
// 앱에서 미션·상점 행동을 하면 이 함수가 불려서, 아직 안 보낸 알림을 상대 폰으로 보내.
// 표준 Web Push(RFC 8291 aes128gcm + RFC 8292 VAPID)를 Web Crypto로 직접 구현 — 외부 라이브러리 없음.
//
// 필요한 Secrets (Supabase → Edge Functions → Secrets):
//   VAPID_PUBLIC_KEY   : 공개 키 (index.html의 VAPID_PUBLIC_KEY와 같은 값)
//   VAPID_PRIVATE_JWK  : 비공개 키 (JSON 한 줄 그대로)
//   VAPID_SUBJECT      : (선택) mailto:내이메일
// SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY 는 Supabase가 자동으로 넣어줘.

const enc = new TextEncoder();
const b64u = (buf: ArrayBuffer | Uint8Array) => {
  const b = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
  let s = ""; for (const x of b) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
const unb64u = (s: string) => {
  s = s.replace(/-/g, "+").replace(/_/g, "/"); while (s.length % 4) s += "=";
  return Uint8Array.from(atob(s), c => c.charCodeAt(0));
};
const concat = (...a: Uint8Array[]) => { const o = new Uint8Array(a.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of a) { o.set(x, i); i += x.length; } return o; };
const hmac = async (key: Uint8Array, data: Uint8Array) =>
  new Uint8Array(await crypto.subtle.sign("HMAC", await crypto.subtle.importKey("raw", key as BufferSource, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]), data as BufferSource));

// RFC 8291: 메시지 암호화 (aes128gcm)
export async function encryptPayload(p256dh: string, authSecret: string, payload: Uint8Array) {
  const uaPublic = unb64u(p256dh), auth = unb64u(authSecret);
  const asKeys = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]) as CryptoKeyPair;
  const asPublic = new Uint8Array(await crypto.subtle.exportKey("raw", asKeys.publicKey));
  const uaKey = await crypto.subtle.importKey("raw", uaPublic, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const ecdh = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: uaKey }, asKeys.privateKey, 256));
  const prkKey = await hmac(auth, ecdh);
  const ikm = await hmac(prkKey, concat(enc.encode("WebPush: info\0"), uaPublic, asPublic, new Uint8Array([1])));
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const prk = await hmac(salt, ikm);
  const cek = (await hmac(prk, concat(enc.encode("Content-Encoding: aes128gcm\0"), new Uint8Array([1])))).slice(0, 16);
  const nonce = (await hmac(prk, concat(enc.encode("Content-Encoding: nonce\0"), new Uint8Array([1])))).slice(0, 12);
  const key = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const cipher = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, key, concat(payload, new Uint8Array([2]))));
  const rs = new Uint8Array([0, 0, 16, 0]); // 4096
  return concat(salt, rs, new Uint8Array([asPublic.length]), asPublic, cipher);
}

// RFC 8292: VAPID 서명 (ES256 JWT)
export async function vapidAuth(endpoint: string, publicKey: string, privateJwk: JsonWebKey, subject: string) {
  const aud = new URL(endpoint).origin;
  const header = b64u(enc.encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const claims = b64u(enc.encode(JSON.stringify({ aud, exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: subject })));
  const { kty, crv, x, y, d } = privateJwk as Record<string, string>;
  const key = await crypto.subtle.importKey("jwk", { kty, crv, x, y, d, ext: true }, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(`${header}.${claims}`));
  return `vapid t=${header}.${claims}.${b64u(sig)}, k=${publicKey}`;
}

export async function sendWebPush(sub: { endpoint: string; p256dh: string; auth: string }, message: unknown, vapid: { publicKey: string; privateJwk: JsonWebKey; subject: string }) {
  const body = await encryptPayload(sub.p256dh, sub.auth, enc.encode(JSON.stringify(message)));
  return fetch(sub.endpoint, {
    method: "POST",
    headers: {
      "Authorization": await vapidAuth(sub.endpoint, vapid.publicKey, vapid.privateJwk, vapid.subject),
      "Content-Encoding": "aes128gcm",
      "Content-Type": "application/octet-stream",
      "TTL": "86400",
      "Urgency": "high",
    },
    body,
  });
}

// 받는 사람 기준 진행 중 미션 현황 (폰 알림창 표시용)
export async function statusFor(uid: string, get: (path: string) => Promise<any[]>) {
  const ms = await get(`/rest/v1/missions?select=title,status,deadline,hearts,giver_id,doer_id&or=(giver_id.eq.${uid},doer_id.eq.${uid})&status=neq.done&order=created_at.desc`);
  const now = Date.now();
  const live = ms.filter((m) => !(m.deadline && new Date(m.deadline).getTime() < now && m.status !== "reported"));
  if (!live.length) return null;
  const isGf = live[0].giver_id === uid, bf = isGf ? live[0].doer_id : uid;
  const done = await get(`/rest/v1/missions?select=hearts&doer_id=eq.${bf}&status=eq.done`);
  const spent = await get(`/rest/v1/purchases?select=price&buyer_id=eq.${bf}`);
  const bal = done.reduce((a, x) => a + (x.hearts || 0), 0) - spent.reduce((a, x) => a + (x.price || 0), 0);
  const lab: Record<string, string> = isGf ? { new: "수락 대기", accepted: "진행 중", reported: "성공 요청 왔어!" } : { new: "새 퀘스트", accepted: "진행 중", reported: "확인 대기" };
  const left = (d: string | null) => {
    if (!d) return "";
    const s = (new Date(d).getTime() - now) / 1000; if (s <= 0) return " · 시간 초과";
    const h = Math.floor(s / 3600), mi = Math.floor((s % 3600) / 60);
    return h ? ` · ${h}시간 ${mi}분 남음` : ` · ${Math.max(mi, 1)}분 남음`;
  };
  return {
    title: `GTH · ${isGf ? "보낸" : "진행 중"} 미션 ${live.length}개 · ${bal}♥`,
    body: live.slice(0, 4).map((m) => `${m.title} · ${lab[m.status] ?? m.status}${left(m.deadline)}`).join("\n") + (live.length > 4 ? `\n외 ${live.length - 4}개` : ""),
  };
}

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...cors, "Content-Type": "application/json" } });

if (typeof Deno !== "undefined" && Deno.serve) Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const url = Deno.env.get("SUPABASE_URL")!, service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const vapid = {
      publicKey: Deno.env.get("VAPID_PUBLIC_KEY") ?? "",
      privateJwk: JSON.parse(Deno.env.get("VAPID_PRIVATE_JWK") ?? "{}"),
      subject: Deno.env.get("VAPID_SUBJECT") || "mailto:gth-app@example.com",
    };
    if (!vapid.publicKey || !vapid.privateJwk.d) return json({ error: "VAPID 키 Secrets가 없어" }, 500);
    const admin = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };

    // 누가 불렀는지 확인 (로그인한 사용자만)
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    const who = await fetch(`${url}/auth/v1/user`, { headers: { apikey: service, Authorization: `Bearer ${token}` } });
    if (!who.ok) return json({ error: "로그인이 필요해" }, 401);
    const user = await who.json();

    // 이 사용자가 만든, 아직 안 보낸 최근 알림
    const since = new Date(Date.now() - 10 * 60 * 1000).toISOString();
    const notes = await (await fetch(`${url}/rest/v1/notifications?select=*&from_id=eq.${user.id}&pushed=eq.false&created_at=gte.${encodeURIComponent(since)}&order=created_at.asc`, { headers: admin })).json();
    let sent = 0, failed = 0;
    const get = async (path: string) => { const r = await (await fetch(`${url}${path}`, { headers: admin })).json(); return Array.isArray(r) ? r : []; };
    for (const n of Array.isArray(notes) ? notes : []) {
      const subs = await get(`/rest/v1/push_subscriptions?select=*&user_id=eq.${n.to_id}`);
      const status = subs.length ? await statusFor(n.to_id, get).catch(() => null) : null;
      for (const s of subs) {
        try {
          const r = await sendWebPush(s, { title: n.title, body: n.body ?? "", tag: n.id, kind: n.kind, url: "./", status }, vapid);
          if (r.ok) sent++; else { failed++; if (r.status === 404 || r.status === 410) await fetch(`${url}/rest/v1/push_subscriptions?id=eq.${s.id}`, { method: "DELETE", headers: admin }); }
        } catch { failed++; }
      }
      await fetch(`${url}/rest/v1/notifications?id=eq.${n.id}`, { method: "PATCH", headers: admin, body: JSON.stringify({ pushed: true }) });
    }
    return json({ sent, failed });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
