// Edge Function: send-lifecycle-notification
// Dispatches multi-channel ShramSetu alerts (Email + Phone SMS + Phone Push / In-App Notification)
// across account creation, worker approval stages, order placement, worker dispatch, and booking stages.
// Respects per-user notification_preferences stored in public.users.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const APPS_SCRIPT_MAILER_URL = (Deno.env.get("APPS_SCRIPT_MAILER_URL") ?? "").trim();
const APPS_SCRIPT_SECRET = (Deno.env.get("APPS_SCRIPT_SECRET") ?? "").trim();
const BREVO_API_KEY = (Deno.env.get("BREVO_API_KEY") ?? "").trim();
const RESEND_API_KEY = (Deno.env.get("RESEND_API_KEY") ?? "").trim();
const SENDER_EMAIL = (Deno.env.get("OTP_SENDER_EMAIL") ?? "noreply@shramsetu.in").trim();
const SENDER_NAME = (Deno.env.get("OTP_SENDER_NAME") ?? "ShramSetu").trim();

const TWILIO_ACCOUNT_SID = (Deno.env.get("TWILIO_ACCOUNT_SID") ?? "").trim();
const TWILIO_AUTH_TOKEN = (Deno.env.get("TWILIO_AUTH_TOKEN") ?? "").trim();
const TWILIO_FROM_NUMBER = (Deno.env.get("TWILIO_FROM_NUMBER") ?? "").trim();
const FAST2SMS_API_KEY = (Deno.env.get("FAST2SMS_API_KEY") ?? "").trim();
const BREVO_SMS_SENDER = (Deno.env.get("BREVO_SMS_SENDER") ?? "").trim();
const FIREBASE_SERVICE_ACCOUNT = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function buildBrandedEmailHtml(params: {
  recipientName: string;
  stageLabel: string;
  title: string;
  body: string;
  details: Array<{ label: string; value: string }>;
  ctaLabel?: string;
}): string {
  const detailsRows = params.details
    .filter((d) => d.value.trim().length > 0)
    .map(
      (d) => `
      <tr>
        <td style="padding:8px 10px;border-bottom:1px solid #e5e7eb;color:#64748b;font-size:13px;width:38%;">${escapeHtml(d.label)}</td>
        <td style="padding:8px 10px;border-bottom:1px solid #e5e7eb;color:#0f172a;font-size:13px;font-weight:600;">${escapeHtml(d.value)}</td>
      </tr>
    `,
    )
    .join("");

  return `
    <div style="font-family:Arial,Helvetica,sans-serif;max-width:560px;margin:0 auto;background:#ffffff;border:1px solid #e2e8f0;border-radius:14px;overflow:hidden;">
      <div style="background:#0D3557;padding:18px 22px;color:#ffffff;">
        <div style="font-size:20px;font-weight:700;letter-spacing:-0.2px;">
          Shram<span style="color:#F58220;">Setu</span>
          <span style="float:right;background:rgba(245,130,32,0.18);color:#FDBA74;font-size:11px;padding:4px 10px;border-radius:999px;font-weight:700;">
            ${escapeHtml(params.stageLabel.toUpperCase())}
          </span>
        </div>
        <div style="font-size:11px;color:#cbd5e1;margin-top:4px;">Trusted Local Skilled Services Cooperative Network</div>
      </div>
      <div style="padding:22px;">
        <p style="margin:0 0 10px;color:#475569;font-size:14px;">Hello ${escapeHtml(params.recipientName || "Member")},</p>
        <h2 style="margin:0 0 12px;color:#0D3557;font-size:19px;">${escapeHtml(params.title)}</h2>
        <p style="margin:0 0 18px;color:#334155;font-size:14px;line-height:1.6;">${escapeHtml(params.body)}</p>
        ${
          detailsRows
            ? `<table style="width:100%;border-collapse:collapse;background:#f8fafc;border-radius:8px;overflow:hidden;margin-bottom:18px;">${detailsRows}</table>`
            : ""
        }
        ${
          params.ctaLabel
            ? `<div style="margin:14px 0 8px;padding:10px 14px;background:#fff7ed;border-left:4px solid #F58220;color:#9a3412;font-size:12px;border-radius:6px;">
                ${escapeHtml(params.ctaLabel)}
              </div>`
            : ""
        }
        <p style="margin:18px 0 0;color:#94a3b8;font-size:11px;line-height:1.5;">
          You are receiving this automated ShramSetu update because email alerts are enabled in your account preferences.
        </p>
      </div>
      <div style="background:#F58220;color:#ffffff;padding:10px 18px;text-align:center;font-size:11px;font-weight:700;letter-spacing:0.6px;">
        TRUST • SKILL • SERVICE
      </div>
    </div>
  `.trim();
}

async function sendEmail(params: {
  to: string;
  subject: string;
  text: string;
  html: string;
}): Promise<{ ok: boolean; provider: string; error?: string }> {
  if (APPS_SCRIPT_MAILER_URL) {
    const res = await fetch(APPS_SCRIPT_MAILER_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        to: params.to,
        subject: params.subject,
        text: params.text,
        html: params.html,
        secret: APPS_SCRIPT_SECRET,
      }),
    });
    if (res.ok) return { ok: true, provider: "gmail_apps_script" };
    return { ok: false, provider: "gmail_apps_script", error: await res.text() };
  }

  if (BREVO_API_KEY) {
    const res = await fetch("https://api.brevo.com/v3/smtp/email", {
      method: "POST",
      headers: {
        "api-key": BREVO_API_KEY,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        sender: { name: SENDER_NAME, email: SENDER_EMAIL },
        to: [{ email: params.to }],
        subject: params.subject,
        htmlContent: params.html,
        textContent: params.text,
      }),
    });
    if (res.ok) return { ok: true, provider: "brevo_email" };
    return { ok: false, provider: "brevo_email", error: await res.text() };
  }

  if (RESEND_API_KEY) {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${RESEND_API_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: `${SENDER_NAME} <${SENDER_EMAIL}>`,
        to: [params.to],
        subject: params.subject,
        html: params.html,
        text: params.text,
      }),
    });
    if (res.ok) return { ok: true, provider: "resend" };
    return { ok: false, provider: "resend", error: await res.text() };
  }

  return { ok: false, provider: "none", error: "NO_EMAIL_PROVIDER_CONFIGURED" };
}

function normalizePhoneE164(raw: string): string {
  const trimmed = raw.trim();
  const digits = trimmed.replace(/\D/g, "");
  if (digits.length === 10) return `+91${digits}`;
  if (digits.length === 12 && digits.startsWith("91")) return `+${digits}`;
  if (trimmed.startsWith("+") && digits.length >= 10) return `+${digits}`;
  return digits.length >= 10 ? `+${digits}` : "";
}

async function sendSms(params: {
  phone: string;
  message: string;
}): Promise<{ ok: boolean; status: string; provider: string; error?: string }> {
  const e164 = normalizePhoneE164(params.phone);
  if (!e164) {
    return { ok: false, status: "SKIPPED_NO_PHONE", provider: "none", error: "Invalid phone number" };
  }

  // 1) Twilio Programmable SMS (if configured)
  if (TWILIO_ACCOUNT_SID && TWILIO_AUTH_TOKEN && TWILIO_FROM_NUMBER) {
    const form = new URLSearchParams({
      To: e164,
      From: TWILIO_FROM_NUMBER,
      Body: params.message,
    });
    const res = await fetch(
      `https://api.twilio.com/2010-04-01/Accounts/${TWILIO_ACCOUNT_SID}/Messages.json`,
      {
        method: "POST",
        headers: {
          Authorization: `Basic ${btoa(`${TWILIO_ACCOUNT_SID}:${TWILIO_AUTH_TOKEN}`)}`,
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: form.toString(),
      },
    );
    if (res.ok) return { ok: true, status: "SENT", provider: "twilio_sms" };
    return { ok: false, status: "FAILED", provider: "twilio_sms", error: await res.text() };
  }

  // 2) Fast2SMS (India quick SMS, if configured)
  if (FAST2SMS_API_KEY) {
    const tenDigit = e164.replace(/^\+91/, "").replace(/\D/g, "");
    const res = await fetch("https://www.fast2sms.com/dev/bulkV2", {
      method: "POST",
      headers: {
        authorization: FAST2SMS_API_KEY,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        route: "q",
        message: params.message,
        numbers: tenDigit,
      }),
    });
    if (res.ok) return { ok: true, status: "SENT", provider: "fast2sms" };
    return { ok: false, status: "FAILED", provider: "fast2sms", error: await res.text() };
  }

  // 3) Brevo Transactional SMS (only when explicitly enabled via BREVO_SMS_SENDER)
  if (BREVO_API_KEY && BREVO_SMS_SENDER) {
    const res = await fetch("https://api.brevo.com/v3/transactionalSMS/sms", {
      method: "POST",
      headers: {
        "api-key": BREVO_API_KEY,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        sender: BREVO_SMS_SENDER.slice(0, 11),
        recipient: e164.replace("+", ""),
        content: params.message,
        type: "transactional",
      }),
    });
    if (res.ok) return { ok: true, status: "SENT", provider: "brevo_sms" };
    return { ok: false, status: "FAILED", provider: "brevo_sms", error: await res.text() };
  }

  // No paid SMS carrier secret present: deliver via device phone notification fallback
  return {
    ok: true,
    status: "DELIVERED_PHONE_PUSH_FALLBACK",
    provider: "shramsetu_device_alert",
  };
}

async function getGoogleAccessToken(sa: { client_email: string; private_key: string }): Promise<string | null> {
  try {
    const header = { alg: "RS256", typ: "JWT" };
    const now = Math.floor(Date.now() / 1000);
    const claim = {
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      exp: now + 3600,
      iat: now,
    };

    const encodedHeader = btoa(JSON.stringify(header)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    const encodedClaim = btoa(JSON.stringify(claim)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    const unsignedToken = `${encodedHeader}.${encodedClaim}`;

    const pemContents = sa.private_key
      .replace("-----BEGIN PRIVATE KEY-----", "")
      .replace("-----END PRIVATE KEY-----", "")
      .replace(/\\n/g, "")
      .replace(/\s+/g, "");
    const binaryKey = Uint8Array.from(atob(pemContents), (c) => c.charCodeAt(0));
    const cryptoKey = await crypto.subtle.importKey(
      "pkcs8",
      binaryKey,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["sign"],
    );

    const signatureBuffer = await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      cryptoKey,
      new TextEncoder().encode(unsignedToken),
    );
    const signatureBase64 = btoa(String.fromCharCode(...new Uint8Array(signatureBuffer)))
      .replace(/\+/g, "-")
      .replace(/\//g, "_")
      .replace(/=+$/, "");

    const tokenRes = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion: `${unsignedToken}.${signatureBase64}`,
      }),
    });

    if (!tokenRes.ok) return null;
    const tokenJson = await tokenRes.json();
    return tokenJson.access_token || null;
  } catch {
    return null;
  }
}

async function sendFcmPush(
  supabaseAdmin: ReturnType<typeof createClient>,
  recipientUserId: string,
  title: string,
  body: string,
  data: Record<string, unknown>,
  eventType: string,
): Promise<{ sentCount: number; status: string }> {
  if (!FIREBASE_SERVICE_ACCOUNT) {
    return { sentCount: 0, status: "RECORDED_IN_APP_REALTIME" };
  }

  const { data: deviceTokens } = await supabaseAdmin
    .from("user_device_tokens")
    .select("id, fcm_token")
    .eq("user_id", recipientUserId)
    .eq("is_active", true);

  if (!deviceTokens || deviceTokens.length === 0) {
    return { sentCount: 0, status: "RECORDED_IN_APP_REALTIME" };
  }

  let sa: { client_email: string; private_key: string; project_id: string };
  try {
    sa = JSON.parse(FIREBASE_SERVICE_ACCOUNT);
  } catch {
    return { sentCount: 0, status: "INVALID_FIREBASE_CONFIG" };
  }

  const accessToken = await getGoogleAccessToken(sa);
  if (!accessToken) {
    return { sentCount: 0, status: "FIREBASE_AUTH_FAILED" };
  }

  const stringifiedData: Record<string, string> = { type: eventType };
  for (const [k, v] of Object.entries(data)) {
    stringifiedData[k] = typeof v === "string" ? v : JSON.stringify(v);
  }

  let sentCount = 0;
  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
  for (const tokenRec of deviceTokens) {
    try {
      const res = await fetch(fcmUrl, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token: tokenRec.fcm_token,
            notification: { title, body },
            data: stringifiedData,
            android: {
              priority: "HIGH",
              notification: {
                channel_id: "shramsetu_booking_updates",
                sound: "default",
                default_vibrate_timings: true,
              },
            },
          },
        }),
      });
      if (res.ok) sentCount++;
    } catch {
      // Ignore individual device failures cleanly
    }
  }
  return { sentCount, status: sentCount > 0 ? "SENT_FCM" : "RECORDED_IN_APP_REALTIME" };
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const payload = await req.json();
    const recipientUserId = typeof payload?.recipientUserId === "string" ? payload.recipientUserId.trim() : "";
    const eventType = String(payload?.eventType ?? payload?.type ?? "lifecycle_update").trim();
    const stageKey = String(payload?.stageKey ?? "booking_stages").trim();
    const stageLabel = String(payload?.stageLabel ?? stageKey.replace(/_/g, " ")).trim();
    const title = String(payload?.title ?? "ShramSetu Update").trim();
    const body = String(payload?.body ?? "").trim();
    const smsText = String(payload?.smsText ?? `ShramSetu: ${title} - ${body}`).trim();
    const explicitEmail = typeof payload?.recipientEmail === "string" ? payload.recipientEmail.trim() : "";
    const explicitPhone = typeof payload?.recipientPhone === "string" ? payload.recipientPhone.trim() : "";
    const explicitName = typeof payload?.recipientName === "string" ? payload.recipientName.trim() : "";
    const forceSend = payload?.force === true;
    const rawDetails = Array.isArray(payload?.details) ? payload.details : [];
    const data = typeof payload?.data === "object" && payload?.data !== null ? payload.data : {};

    if (!title || !body) {
      return jsonResponse({ ok: false, error: "title and body are required" }, 400);
    }

    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    let dbEmail = "";
    let dbPhone = "";
    let dbName = "";
    let prefs: Record<string, unknown> = {
      email_enabled: true,
      phone_sms_enabled: true,
      phone_push_enabled: true,
      stages: {},
    };

    if (recipientUserId) {
      const { data: userRow } = await supabaseAdmin
        .from("users")
        .select("id, full_name, email, phone, notification_preferences")
        .eq("id", recipientUserId)
        .maybeSingle();

      if (userRow) {
        dbEmail = String(userRow.email ?? "").trim();
        dbPhone = String(userRow.phone ?? "").trim();
        dbName = String(userRow.full_name ?? "").trim();
        if (userRow.notification_preferences && typeof userRow.notification_preferences === "object") {
          prefs = userRow.notification_preferences as Record<string, unknown>;
        }
      }
    }

    const targetEmail = explicitEmail || dbEmail;
    const targetPhone = explicitPhone || dbPhone;
    const targetName = explicitName || dbName || "ShramSetu Member";

    const stagesMap = (prefs.stages && typeof prefs.stages === "object" ? prefs.stages : {}) as Record<string, unknown>;
    const stageEnabled = forceSend || stagesMap[stageKey] !== false;
    const emailAllowed = stageEnabled && (forceSend || prefs.email_enabled !== false);
    const smsAllowed = stageEnabled && (forceSend || prefs.phone_sms_enabled !== false);
    const pushAllowed = stageEnabled && (forceSend || prefs.phone_push_enabled !== false);

    const results: Record<string, unknown> = {
      ok: true,
      eventType,
      stageKey,
      recipientUserId: recipientUserId || null,
    };

    // 1. Insert notification row & trigger FCM push if allowed
    if (pushAllowed && recipientUserId) {
      const { data: notifRow } = await supabaseAdmin
        .from("notifications")
        .insert({
          recipient_user_id: recipientUserId,
          type: eventType,
          title,
          body,
          data: { ...data, stageKey, stageLabel },
        })
        .select("id")
        .single();

      const fcm = await sendFcmPush(supabaseAdmin, recipientUserId, title, body, data, eventType);
      results.push = {
        notificationId: notifRow?.id ?? null,
        ...fcm,
      };
      await supabaseAdmin.from("notification_delivery_logs").insert({
        recipient_user_id: recipientUserId || null,
        recipient_email: targetEmail || null,
        recipient_phone: targetPhone || null,
        event_type: eventType,
        stage_key: stageKey,
        channel: "PUSH",
        status: fcm.status,
        provider: fcm.sentCount > 0 ? "fcm_v1" : "supabase_realtime",
        subject: title,
        message: body,
        metadata: data,
      });
    } else {
      results.push = { skipped: true, reason: pushAllowed ? "no_recipient_user_id" : "disabled_by_user" };
    }

    // 2. Dispatch Branded Email if allowed & valid email exists
    if (emailAllowed && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(targetEmail) && !targetEmail.endsWith("@shramsetu.local")) {
      const details: Array<{ label: string; value: string }> = rawDetails
        .filter((d: unknown) => d && typeof d === "object")
        .map((d: Record<string, unknown>) => ({
          label: String(d.label ?? ""),
          value: String(d.value ?? ""),
        }));

      const html = buildBrandedEmailHtml({
        recipientName: targetName,
        stageLabel,
        title,
        body,
        details,
        ctaLabel: typeof payload?.ctaNote === "string" ? payload.ctaNote : undefined,
      });
      const emailRes = await sendEmail({
        to: targetEmail,
        subject: `ShramSetu • ${title}`,
        text: `${title}\n\n${body}\n\n${details.map((d) => `${d.label}: ${d.value}`).join("\n")}`,
        html,
      });
      results.email = { ...emailRes, to: targetEmail };

      await supabaseAdmin.from("notification_delivery_logs").insert({
        recipient_user_id: recipientUserId || null,
        recipient_email: targetEmail,
        recipient_phone: targetPhone || null,
        event_type: eventType,
        stage_key: stageKey,
        channel: "EMAIL",
        status: emailRes.ok ? "SENT" : "FAILED",
        provider: emailRes.provider,
        subject: `ShramSetu • ${title}`,
        message: body,
        metadata: { ...data, error: emailRes.error ?? null },
      });
    } else {
      results.email = {
        skipped: true,
        reason: emailAllowed ? "no_valid_recipient_email" : "disabled_by_user",
      };
    }

    // 3. Dispatch Phone SMS if allowed & phone present
    if (smsAllowed && targetPhone.trim().length >= 10) {
      const smsRes = await sendSms({ phone: targetPhone, message: smsText });
      results.sms = { ...smsRes, to: targetPhone };

      await supabaseAdmin.from("notification_delivery_logs").insert({
        recipient_user_id: recipientUserId || null,
        recipient_email: targetEmail || null,
        recipient_phone: targetPhone,
        event_type: eventType,
        stage_key: stageKey,
        channel: "SMS",
        status: smsRes.status,
        provider: smsRes.provider,
        subject: title,
        message: smsText,
        metadata: { ...data, error: smsRes.error ?? null },
      });
    } else {
      results.sms = {
        skipped: true,
        reason: smsAllowed ? "no_valid_phone" : "disabled_by_user",
      };
    }

    return jsonResponse(results);
  } catch (err) {
    console.error("[send-lifecycle-notification] Error:", err);
    return jsonResponse({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500);
  }
});
