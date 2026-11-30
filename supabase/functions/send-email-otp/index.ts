// Edge Function: send-email-otp
// Generates a 6-digit OTP stored as a SHA-256 hash in public.email_otp_verifications
// and sends it using whichever FREE email transport secret is configured:
//   1) APPS_SCRIPT_MAILER_URL (+ optional APPS_SCRIPT_SECRET) - Free Gmail Apps Script (100/day, $0)
//   2) BREVO_API_KEY (+ optional OTP_SENDER_EMAIL)            - Free Brevo API (300/day, $0, no domain required)
//   3) RESEND_API_KEY (+ optional OTP_SENDER_EMAIL)           - Free Resend API (100/day, $0)

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const APPS_SCRIPT_MAILER_URL = (Deno.env.get("APPS_SCRIPT_MAILER_URL") ?? "").trim();
const APPS_SCRIPT_SECRET = (Deno.env.get("APPS_SCRIPT_SECRET") ?? "").trim();
const BREVO_API_KEY = (Deno.env.get("BREVO_API_KEY") ?? "").trim();
const RESEND_API_KEY = (Deno.env.get("RESEND_API_KEY") ?? "").trim();
const OTP_SENDER_EMAIL = (Deno.env.get("OTP_SENDER_EMAIL") ?? "noreply@shramsetu.in").trim();
const OTP_SENDER_NAME = (Deno.env.get("OTP_SENDER_NAME") ?? "ShramSetu Verification").trim();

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

function generateSixDigitOtp(): string {
  const arr = new Uint32Array(1);
  crypto.getRandomValues(arr);
  return String(100000 + (arr[0] % 900000));
}

async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function buildEmailHtml(otp: string): string {
  return `
    <div style="font-family: Arial, sans-serif; max-width: 480px; margin: 0 auto; padding: 24px; border: 1px solid #e5e7eb; border-radius: 12px;">
      <h2 style="margin: 0 0 12px; color: #0f3d4c;">ShramSetu Email Verification</h2>
      <p style="margin: 0 0 18px; color: #374151; font-size: 15px;">
        Use the 6-digit verification code below to verify your primary email address on ShramSetu:
      </p>
      <div style="font-size: 32px; font-weight: 700; letter-spacing: 8px; text-align: center; padding: 14px 20px; background: #f3f6f8; color: #0f3d4c; border-radius: 8px; margin-bottom: 18px;">
        ${otp}
      </div>
      <p style="margin: 0; color: #6b7280; font-size: 13px;">
        This code expires in 10 minutes. If you did not request it, you can ignore this email.
      </p>
    </div>
  `.trim();
}

async function sendViaFreeProvider(email: string, otp: string): Promise<string> {
  const subject = `${otp} is your ShramSetu verification code`;
  const text = `Your ShramSetu email verification OTP is ${otp}. It expires in 10 minutes.`;
  const html = buildEmailHtml(otp);

  if (APPS_SCRIPT_MAILER_URL) {
    const res = await fetch(APPS_SCRIPT_MAILER_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        to: email,
        subject,
        text,
        html,
        otp,
        secret: APPS_SCRIPT_SECRET,
      }),
    });
    if (!res.ok) {
      const msg = await res.text();
      throw new Error(`Apps Script mailer failed (${res.status}): ${msg}`);
    }
    return "gmail_apps_script";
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
        sender: { name: OTP_SENDER_NAME, email: OTP_SENDER_EMAIL },
        to: [{ email }],
        subject,
        htmlContent: html,
        textContent: text,
      }),
    });
    if (!res.ok) {
      const msg = await res.text();
      throw new Error(`Brevo API failed (${res.status}): ${msg}`);
    }
    return "brevo";
  }

  if (RESEND_API_KEY) {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${RESEND_API_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: `${OTP_SENDER_NAME} <${OTP_SENDER_EMAIL}>`,
        to: [email],
        subject,
        html,
        text,
      }),
    });
    if (!res.ok) {
      const msg = await res.text();
      throw new Error(`Resend API failed (${res.status}): ${msg}`);
    }
    return "resend";
  }

  throw new Error("NO_PROVIDER");
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (!APPS_SCRIPT_MAILER_URL && !BREVO_API_KEY && !RESEND_API_KEY) {
      return jsonResponse({
        ok: false,
        configured: false,
        sent: false,
        reason: "no_free_provider_configured",
      });
    }

    const body = await req.json();
    const cleanEmail = String(body?.email ?? "").trim().toLowerCase();
    const userId = typeof body?.userId === "string" ? body.userId.trim() : null;

    if (!/^[\w\.-]+@[\w-]+\.\w{2,}$/.test(cleanEmail)) {
      return jsonResponse({ ok: false, error: "Please enter a valid email address." }, 400);
    }

    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Opportunistic cleanup of stale records (>24h)
    const dayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
    await supabaseAdmin.from("email_otp_verifications").delete().lt("created_at", dayAgo);

    // Fair per-email throttle: max 5 codes per email in 15 minutes
    const windowStart = new Date(Date.now() - 15 * 60 * 1000).toISOString();
    const { count } = await supabaseAdmin
      .from("email_otp_verifications")
      .select("id", { count: "exact", head: true })
      .eq("email", cleanEmail)
      .gte("created_at", windowStart);

    if ((count ?? 0) >= 5) {
      return jsonResponse(
        {
          ok: false,
          configured: true,
          rateLimited: true,
          error: "Too many codes sent to this email. Please wait a few minutes or verify with Google.",
        },
        429,
      );
    }

    const otp = generateSixDigitOtp();
    const codeHash = await sha256Hex(`${cleanEmail}:${otp}:${SUPABASE_SERVICE_ROLE_KEY}`);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

    const { data: inserted, error: insertError } = await supabaseAdmin
      .from("email_otp_verifications")
      .insert({
        email: cleanEmail,
        user_id: userId,
        code_hash: codeHash,
        expires_at: expiresAt,
      })
      .select("id")
      .single();

    if (insertError) {
      throw new Error(insertError.message);
    }

    try {
      const provider = await sendViaFreeProvider(cleanEmail, otp);
      return jsonResponse({
        ok: true,
        configured: true,
        sent: true,
        provider,
        message: `Verification OTP sent to ${cleanEmail}. Check your inbox and spam folder.`,
      });
    } catch (sendErr) {
      if (inserted?.id) {
        await supabaseAdmin.from("email_otp_verifications").delete().eq("id", inserted.id);
      }
      throw sendErr;
    }
  } catch (err) {
    return jsonResponse(
      { ok: false, configured: true, error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
