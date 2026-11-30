// Edge Function: verify-email-otp
// Verifies a 6-digit OTP issued by send-email-otp and marks public.users.email_verified = true.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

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

async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function timingSafeEquals(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const body = await req.json();
    const cleanEmail = String(body?.email ?? "").trim().toLowerCase();
    const cleanOtp = String(body?.otp ?? "").replace(/\D/g, "");
    const userId = typeof body?.userId === "string" ? body.userId.trim() : null;

    if (!cleanEmail || cleanOtp.length !== 6) {
      return jsonResponse({ ok: false, verified: false, error: "Valid email and 6-digit OTP required." }, 400);
    }

    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const nowIso = new Date().toISOString();

    const { data: rows, error } = await supabaseAdmin
      .from("email_otp_verifications")
      .select("id, user_id, code_hash, expires_at, attempts")
      .eq("email", cleanEmail)
      .is("consumed_at", null)
      .gt("expires_at", nowIso)
      .order("created_at", { ascending: false })
      .limit(1);

    if (error || !rows || rows.length === 0) {
      return jsonResponse({ ok: false, verified: false, error: "No active OTP found. Please request a new code." }, 400);
    }

    const record = rows[0];
    if ((record.attempts ?? 0) >= 5) {
      return jsonResponse({ ok: false, verified: false, error: "Too many incorrect attempts. Request a new code." }, 429);
    }

    const expectedHash = await sha256Hex(`${cleanEmail}:${cleanOtp}:${SUPABASE_SERVICE_ROLE_KEY}`);
    if (!timingSafeEquals(expectedHash, String(record.code_hash))) {
      await supabaseAdmin
        .from("email_otp_verifications")
        .update({ attempts: (record.attempts ?? 0) + 1 })
        .eq("id", record.id);
      return jsonResponse({ ok: false, verified: false, error: "Invalid verification code." }, 400);
    }

    await supabaseAdmin
      .from("email_otp_verifications")
      .update({ consumed_at: nowIso })
      .eq("id", record.id);

    const targetUserId = userId || record.user_id;
    if (targetUserId) {
      const { data: existingOwner } = await supabaseAdmin
        .from("users")
        .select("id")
        .ilike("email", cleanEmail)
        .maybeSingle();

      if (!existingOwner || existingOwner.id === targetUserId) {
        await supabaseAdmin
          .from("users")
          .update({
            email: cleanEmail,
            email_verified: true,
            updated_at: nowIso,
          })
          .eq("id", targetUserId);
      }
    }

    return jsonResponse({ ok: true, verified: true, email: cleanEmail });
  } catch (err) {
    return jsonResponse(
      { ok: false, verified: false, error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
