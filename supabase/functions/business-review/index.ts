import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default;
const ADMIN_REVIEW_EMAIL = Deno.env.get("ADMIN_REVIEW_EMAIL") ?? "";
const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY") ?? "";
const RESEND_FROM_EMAIL = Deno.env.get("RESEND_FROM_EMAIL") ?? "";
const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "GET, POST, OPTIONS" };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const esc = (s: unknown) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
const hash = async (value: string) => { const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)); return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join(""); };
const randomToken = () => { const bytes = crypto.getRandomValues(new Uint8Array(32)); return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, ""); };
async function claimNotificationSlot(key: string, cooldownSeconds = 600) {
  const { data, error } = await admin.rpc("claim_notification_slot", {
    p_notification_key: key,
    p_cooldown_seconds: cooldownSeconds
  });
  if (error) {
    console.error("notification rate limit check failed", error.message);
    throw new Error("通知回数の確認に失敗しました。");
  }
  return data === true;
}

async function claimNotificationSlot(key: string, cooldownSeconds = 600) {
  const { data, error } = await admin.rpc("claim_notification_slot", {
    p_notification_key: key,
    p_cooldown_seconds: cooldownSeconds
  });
  if (error) {
    console.error("notification rate limit check failed", error.message);
    throw new Error("通知回数の確認に失敗しました。");
  }
  return data === true;
}

async function sendEmail(to: string, subject: string, html: string) {
  if (!RESEND_API_KEY || !RESEND_FROM_EMAIL) throw new Error("メール送信設定が未完了です。");
  const response = await fetch("https://api.resend.com/emails", { method: "POST", headers: { Authorization: `Bearer ${RESEND_API_KEY}`, "Content-Type": "application/json" }, body: JSON.stringify({ from: RESEND_FROM_EMAIL, to: [to], subject, html }) });
  if (!response.ok) { const detail = await response.text(); console.error("Resend API error", response.status, detail); throw new Error(`メール送信サービスのエラー（${response.status}）：${detail.slice(0, 400)}`); }
  return await response.json();
}
async function getValidToken(token: string) {
  if (!token || token.length < 40 || token.length > 100) return null;
  const { data } = await admin.from("business_application_review_tokens").select("token_hash,application_id,expires_at,used_at").eq("token_hash", await hash(token)).maybeSingle();
  if (!data || data.used_at || new Date(data.expires_at).getTime() <= Date.now()) return null;
  return data;
}
function reviewHtml() {
  return `<!doctype html><html lang="ja"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>企業申請の審査 | 広告ストア</title>
  <style>body{font-family:system-ui,sans-serif;background:#f5f6fb;color:#202333;margin:0;padding:24px}.box{max-width:620px;margin:6vh auto;background:white;padding:28px;border-radius:18px;box-shadow:0 8px 30px #20233312}h1{font-size:23px}.muted{color:#667085}.item{padding:12px 0;border-bottom:1px solid #eee}.label{font-size:12px;color:#667085}.value{white-space:pre-wrap;overflow-wrap:anywhere}.actions{display:flex;gap:12px;margin-top:24px;flex-wrap:wrap}button{border:0;border-radius:10px;padding:13px 22px;font-size:15px;font-weight:700;cursor:pointer}.yes{background:#315cdb;color:white}.no{background:#fff0f0;color:#b42318}button:disabled{opacity:.5}#msg{margin-top:16px;padding:12px;border-radius:9px;background:#f2f4f7}</style>
  <main class="box"><p class="muted">AD STORE / 運営者向け</p><h1>企業・広告主の利用申請</h1><p class="muted">申請内容を確認して、承認または却下を選択してください。</p><div id="details">申請情報を確認しています…</div><div class="actions" id="actions" hidden><button class="yes" id="approve">承認する</button><button class="no" id="reject">却下する</button></div><div id="msg" role="status">読み込み中です。</div></main>
  <script>
  const token=new URLSearchParams(location.search).get("token")||"", endpoint=location.origin.replace(/\/storage\/v1\/object\/public.*/, "")+"/functions/v1/business-review";
  const msg=document.getElementById("msg"),details=document.getElementById("details"),actions=document.getElementById("actions");
  async function call(action,decision){const r=await fetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({action,token,decision})});const j=await r.json();if(!r.ok)throw new Error(j.error||"処理に失敗しました");return j}
  function row(label,value){return '<div class="item"><div class="label">'+label+'</div><div class="value">'+String(value??"—").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]))+'</div></div>'}
  async function load(){try{const d=await call("inspect");details.innerHTML=row("企業名",d.application.company_name)+row("担当者",d.application.representative_name)+row("公式サイト",d.application.website_url)+row("事業内容・申請理由",d.application.details)+row("申請日時",new Date(d.application.created_at).toLocaleString("ja-JP"))+row("現在の状態",d.application.status);if(d.application.status==="pending"){actions.hidden=false;msg.textContent="内容を確認し、審査結果を選択してください。"}else{msg.textContent="この申請はすでに審査済みです。";}}catch(e){details.textContent="申請情報を表示できません。";msg.textContent=e.message;}}
  async function decide(decision){if(!confirm(decision==="approved"?"この企業申請を承認しますか？":"この企業申請を却下しますか？"))return;document.querySelectorAll("button").forEach(b=>b.disabled=true);try{const result=await call("decide",decision);actions.hidden=true;const base=decision==="approved"?"承認しました。申請者のアカウントに企業広告主の権限を付与しました。":"却下しました。";msg.textContent=result.emailSent?base:base+" ただし結果通知メールは送信できませんでした。"+(result.emailError||"時間をおいて運営へお問い合わせください。");}catch(e){msg.textContent=e.message;document.querySelectorAll("button").forEach(b=>b.disabled=false);}}
  document.getElementById("approve").onclick=()=>decide("approved");document.getElementById("reject").onclick=()=>decide("rejected");load();
  </script></html>`;
}


async function ensureReviewPage() {
  const bucket = "review-pages";
  const { data: buckets, error: listError } = await admin.storage.listBuckets();
  if (listError) throw new Error("審査ページ用ストレージを確認できません: " + listError.message);
  if (!buckets?.some((b) => b.name === bucket)) {
    const { error } = await admin.storage.createBucket(bucket, { public: true });
    if (error && !/already exists/i.test(error.message)) throw new Error("審査ページ用ストレージを作成できません: " + error.message);
  } else {
    const { error } = await admin.storage.updateBucket(bucket, { public: true });
    if (error) throw new Error("審査ページ用ストレージの公開設定に失敗しました: " + error.message);
  }
  const { error: uploadError } = await admin.storage.from(bucket).upload("review.html", new Blob([reviewHtml()], { type: "text/html;charset=utf-8" }), { contentType: "text/html; charset=utf-8", upsert: true, cacheControl: "0" });
  if (uploadError) throw new Error("審査ページHTMLの配置に失敗しました: " + uploadError.message);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method === "GET") {
    const incoming = new URL(req.url);
    if (!incoming.searchParams.get("token")) {
      return new Response("<!doctype html><html lang=\"ja\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><body style=\"font-family:system-ui;padding:32px\"><h1>企業申請の審査</h1><p>審査リンクがありません。メールに記載されたリンクから開いてください。</p></body></html>", {
        status: 400,
        headers: { ...cors, "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" }
      });
    }
    return new Response(reviewHtml(), {
      status: 200,
      headers: { ...cors, "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" }
    });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const body = await req.json();
    if (body.action === "notify_ad") {
      const accessToken = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
      if (!accessToken) return json({ error: "ログインが必要です。" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(accessToken);
      if (authError || !authData.user) return json({ error: "ログイン状態を確認できません。" }, 401);
      const publicKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? "";
      if (!publicKey) return json({ error: "Supabaseの公開APIキー設定がありません。" }, 503);
      const userDb = createClient(SUPABASE_URL, publicKey, { global: { headers: { Authorization: `Bearer ${accessToken}` } }, auth: { persistSession: false } });
      const { data: ad, error: adError } = await userDb.from("ads").select("id,owner_id,title,company_name,category,price,description,target_url,status,created_at").eq("id", String(body.ad_id ?? "")).eq("owner_id", authData.user.id).maybeSingle();
      if (adError || !ad) return json({ error: "広告申請が見つかりません。" }, 404);
      if (ad.status !== "pending") return json({ error: "この広告は審査待ちではありません。" }, 409);
      if (!ADMIN_REVIEW_EMAIL || !RESEND_API_KEY || !RESEND_FROM_EMAIL) return json({ error: "広告審査メールの送信設定が未完了です。広告申請自体は保存されています。" }, 503);
      if (!(await claimNotificationSlot("ad-notify-owner:" + authData.user.id))) return json({ error: "同じアカウントからの通知は10分に1回までです。時間をおいて再度お試しください。", rateLimited: true }, 429);
      if (!(await claimNotificationSlot("ad-notify-owner:" + authData.user.id))) return json({ error: "同じアカウントからの通知は10分に1回までです。時間をおいて再度お試しください。", rateLimited: true }, 429);
      const applicantEmail = authData.user.email ?? "";
      const adminHtml = `<div style="font-family:Arial,sans-serif;line-height:1.7;color:#202333"><h2>広告ストア：新しい広告掲載申請</h2><p>広告主から新しい広告掲載申請が届きました。</p><p><b>広告名：</b>${esc(ad.title)}<br><b>企業名：</b>${esc(ad.company_name)}<br><b>カテゴリ：</b>${esc(ad.category)}<br><b>価格：</b>${esc(ad.price)}円<br><b>申請者メール：</b>${esc(applicantEmail || "取得できません")}<br><b>説明：</b><br>${esc(ad.description || "未入力")}</p><p>広告ストアの運営画面から審査してください。</p></div>`;
      try {
        await sendEmail(ADMIN_REVIEW_EMAIL, "【広告ストア】新しい広告掲載申請が届きました", adminHtml);
        if (applicantEmail) await sendEmail(applicantEmail, "【広告ストア】広告掲載申請を受け付けました", `<p>${esc(ad.company_name)} の「${esc(ad.title)}」の広告掲載申請を受け付けました。</p><p>現在の状態は「審査待ち」です。審査結果は別途お知らせします。</p>`);
      } catch (e) {
        console.error("ad application email failed", e);
        return json({ error: e instanceof Error ? e.message : "広告申請メールを送信できませんでした。", saved: true }, 502);
      }
      return json({ ok: true, message: "広告申請通知を送信しました。" });
    }

    if (body.action === "admin_business_decide") {
      const accessToken = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
      if (!accessToken) return json({ error: "ログインが必要です。" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(accessToken);
      if (authError || !authData.user) return json({ error: "ログイン状態を確認できません。" }, 401);
      const { data: adminProfile } = await admin.from("profiles").select("role").eq("id", authData.user.id).maybeSingle();
      if (adminProfile?.role !== "admin") return json({ error: "運営者権限が必要です。" }, 403);
      const decision = String(body.decision ?? "");
      if (!["approved", "rejected"].includes(decision)) return json({ error: "審査結果が不正です。" }, 400);
      const { data: app, error: decisionError } = await admin.rpc("admin_decide_business_application", {
        p_application_id: String(body.application_id ?? ""),
        p_decision: decision
      });
      if (decisionError || !app) return json({ error: decisionError?.message ?? "企業利用申請を更新できませんでした。" }, 409);
      const { data: applicant, error: applicantError } = await admin.auth.admin.getUserById(app.user_id);
      const email = applicant?.user?.email;
      let emailSent = false, emailError = null;
      if (email && !applicantError) {
        const approved = decision === "approved";
        try {
          await sendEmail(email, "【広告ストア】企業利用申請の審査結果", "<p>" + esc(app.company_name) + " の企業利用申請は" + (approved ? "承認" : "却下") + "されました。</p><p>" + (approved ? "企業広告主としてログインし、広告を登録できます。" : "内容を見直して、必要に応じて再申請してください。") + "</p>");
          emailSent = true;
        } catch (e) { emailError = e instanceof Error ? e.message : "メール送信に失敗しました。"; }
      } else {
        emailError = applicantError?.message ?? "申請者のメールアドレスを取得できませんでした。";
      }
      return json({ ok: true, status: decision, businessRoleGranted: decision === "approved", emailSent, emailError });
    }

    if (body.action === "notify_ad_result") {
      const accessToken = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
      if (!accessToken) return json({ error: "ログインが必要です。" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(accessToken);
      if (authError || !authData.user) return json({ error: "ログイン状態を確認できません。" }, 401);
      const { data: adminProfile } = await admin.from("profiles").select("role").eq("id", authData.user.id).maybeSingle();
      if (adminProfile?.role !== "admin") return json({ error: "運営者権限が必要です。" }, 403);
      const { data: ad, error: adError } = await admin.from("ads").select("id,owner_id,title,company_name,status").eq("id", String(body.ad_id ?? "")).maybeSingle();
      if (adError || !ad || !["approved","rejected"].includes(ad.status)) return json({ error: "審査結果を確認できません。" }, 404);
      const { data: ownerData, error: ownerError } = await admin.auth.admin.getUserById(ad.owner_id);
      if (ownerError || !ownerData.user?.email) return json({ error: "広告主のメールアドレスを取得できません。" }, 404);
      const approved = ad.status === "approved";
      const subject = approved ? "【広告ストア】広告掲載が承認されました" : "【広告ストア】広告掲載申請の審査結果";
      const html = approved
        ? `<p>${esc(ad.company_name)} の「${esc(ad.title)}」の広告掲載が承認されました。</p><p>広告ストアへの掲載準備が整いました。</p>`
        : `<p>${esc(ad.company_name)} の「${esc(ad.title)}」の広告掲載申請は承認されませんでした。</p><p>内容を見直して、必要に応じて再申請してください。</p>`;
      await sendEmail(ownerData.user.email, subject, html);
      return json({ ok: true, message: "審査結果メールを送信しました。" });
    }

    if (body.action === "notify") {
      const accessToken = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
      if (!accessToken) return json({ error: "ログインが必要です。" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(accessToken);
      if (authError || !authData.user) return json({ error: "ログイン状態を確認できません。" }, 401);
      const { data: app, error: appError } = await admin.from("business_applications").select("id,user_id,company_name,representative_name,website_url,details,status,created_at").eq("id", String(body.application_id ?? "")).eq("user_id", authData.user.id).maybeSingle();
      if (appError) { console.error("business application lookup failed", appError.message); return json({ error: "申請データの検索でエラーが発生しました。", detail: appError.message }, 500); }
      if (!app) return json({ error: "申請データが見つかりません。ログイン中のアカウントと申請者が一致しているか確認してください。" }, 404);
      if (app.status !== "pending") return json({ error: "この申請は審査待ちではありません。現在の状態: " + app.status }, 409);
      if (!ADMIN_REVIEW_EMAIL || !RESEND_API_KEY || !RESEND_FROM_EMAIL) return json({ error: "Gmail通知の設定がまだ完了していません。申請自体は保存されています。" }, 503);
      if (!(await claimNotificationSlot("business-application-user:" + app.user_id))) return json({ error: "同じアカウントからの審査通知は10分に1回までです。時間をおいて再度お試しください。", rateLimited: true }, 429);
      if (!(await claimNotificationSlot("business-application-user:" + app.user_id))) return json({ error: "同じアカウントからの審査通知は10分に1回までです。時間をおいて再度お試しください。", rateLimited: true }, 429);
      const token = randomToken(), tokenHash = await hash(token);
      const { error: tokenError } = await admin.from("business_application_review_tokens").insert({ token_hash: tokenHash, application_id: app.id, expires_at: new Date(Date.now() + 48 * 60 * 60 * 1000).toISOString() });
      if (tokenError) return json({ error: "審査リンクを作成できませんでした。" }, 500);
      const reviewUrl = `https://danjiangtomo.github.io/-ad-store/review.html?token=${encodeURIComponent(token)}`;
      const html = `<div style="font-family:Arial,sans-serif;line-height:1.7;color:#202333"><h2>広告ストア：企業利用申請</h2><p>新しい企業・広告主の利用申請が届きました。</p><p><b>企業名：</b>${esc(app.company_name)}<br><b>担当者：</b>${esc(app.representative_name)}<br><b>公式サイト：</b>${esc(app.website_url || "未入力")}<br><b>申請内容：</b><br>${esc(app.details || "未入力")}</p><p><a href="${reviewUrl}" style="display:inline-block;background:#315cdb;color:white;text-decoration:none;padding:12px 20px;border-radius:8px">審査ページを開く</a></p><p>このリンクは48時間で期限切れになります。承認・却下はリンク先の審査ページで行ってください。</p></div>`;
      try { await sendEmail(ADMIN_REVIEW_EMAIL, "【広告ストア】企業広告主の利用申請が届きました", html); }
      catch (e) { await admin.from("business_application_review_tokens").delete().eq("token_hash", tokenHash); return json({ error: e instanceof Error ? e.message : "メールを送信できませんでした。" }, 502); }
      return json({ ok: true, message: "審査通知を送信しました。" });
    }

    const token = String(body.token ?? "");
    const tokenRow = await getValidToken(token);
    if (!tokenRow) return json({ error: "審査リンクが無効、期限切れ、または使用済みです。" }, 401);
    const { data: app, error: appError } = await admin.from("business_applications").select("id,company_name,representative_name,website_url,details,status,created_at,user_id").eq("id", tokenRow.application_id).maybeSingle();
    if (appError || !app) return json({ error: "申請が見つかりません。" }, 404);
    if (body.action === "inspect") return json({ application: app });
    if (body.action === "decide") {
      const decision = String(body.decision ?? "");
      if (!["approved", "rejected"].includes(decision)) return json({ error: "審査結果が不正です。" }, 400);
      if (app.status !== "pending") return json({ error: "この申請はすでに審査済みです。" }, 409);
      const { data: decidedApp, error: decisionError } = await admin.rpc("admin_decide_business_application", {
        p_application_id: app.id,
        p_decision: decision
      });
      if (decisionError || !decidedApp) return json({ error: decisionError?.message ?? "審査結果を保存できませんでした。" }, 409);
      const { error: tokenUseError } = await admin.from("business_application_review_tokens")
        .update({ used_at: new Date().toISOString() })
        .eq("token_hash", await hash(token)).is("used_at", null);
      if (tokenUseError) console.error("review token could not be marked used", tokenUseError.message);
      const { data: applicant, error: applicantError } = await admin.auth.admin.getUserById(app.user_id);
      const email = applicant?.user?.email;
      let emailSent = false, emailError = null;
      if (email && !applicantError) {
        const outcome = decision === "approved"
          ? "承認されました。企業広告主としてログインし、広告を登録できます。"
          : "今回は承認されませんでした。内容を見直して再申請できます。";
        try {
          await sendEmail(email, "【広告ストア】企業利用申請の審査結果", "<p>" + esc(app.company_name) + " の企業利用申請は" + (decision === "approved" ? "承認" : "却下") + "されました。</p><p>" + outcome + "</p>");
          emailSent = true;
        } catch (e) {
          emailError = e instanceof Error ? e.message : "メールを送信できませんでした。";
        }
      } else {
        emailError = applicantError?.message ?? "申請者のメールアドレスを取得できませんでした。";
      }
      return json({ ok: true, status: decision, businessRoleGranted: decision === "approved", emailSent, emailError });
    }
    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : "Internal server error" }, 500);
  }
});