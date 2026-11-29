// Edge Function: verify-payment
// Server-side HMAC-SHA256 verification of Razorpay payment.
// NEVER trusts client callback — always verifies signature cryptographically.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const RAZORPAY_KEY_SECRET = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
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

async function computeHmacSha256Hex(secret: string, message: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    enc.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sigBuffer = await crypto.subtle.sign("HMAC", key, enc.encode(message));
  return Array.from(new Uint8Array(sigBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function constantTimeEquals(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let mismatch = 0;
  for (let i = 0; i < a.length; i++) {
    mismatch |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return mismatch === 0;
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (!RAZORPAY_KEY_SECRET) {
      return jsonResponse({ error: "Razorpay key secret not configured" }, 500);
    }

    // 1. Parse Razorpay callback payload
    const {
      bookingId,
      customerId: bodyCustomerId,
      razorpayOrderId,
      razorpayPaymentId,
      razorpaySignature,
    } = await req.json();

    if (!bookingId || !razorpayOrderId || !razorpayPaymentId || !razorpaySignature) {
      return jsonResponse({ error: "Missing required verification fields" }, 400);
    }

    // 2. Resolve caller identity (Supabase Auth JWT or bridged Phone Auth customerId)
    let authUserId: string | null = null;
    const authHeader = req.headers.get("Authorization");
    if (authHeader) {
      try {
        const supabaseAnon = createClient(SUPABASE_URL, Deno.env.get("SUPABASE_ANON_KEY")!, {
          global: { headers: { Authorization: authHeader } },
        });
        const { data: { user } } = await supabaseAnon.auth.getUser();
        authUserId = user?.id ?? null;
      } catch (_) {}
    }

    const effectiveCustomerId = authUserId ?? (typeof bodyCustomerId === "string" ? bodyCustomerId.trim() : null);
    if (!effectiveCustomerId) {
      return jsonResponse({ error: "Unauthorized" }, 401);
    }

    // 3. Verify payment record exists and belongs to customer
    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const { data: payment, error: paymentError } = await supabaseAdmin
      .from("payments")
      .select("id, customer_id, status, razorpay_payment_id")
      .eq("booking_id", bookingId)
      .eq("razorpay_order_id", razorpayOrderId)
      .single();

    if (paymentError || !payment) {
      return jsonResponse({ error: "Payment record not found" }, 404);
    }

    if (payment.customer_id !== effectiveCustomerId) {
      return jsonResponse({ error: "Unauthorized" }, 403);
    }

    // 4. Server-side HMAC-SHA256 signature verification
    const expectedSignature = await computeHmacSha256Hex(
      RAZORPAY_KEY_SECRET,
      `${razorpayOrderId}|${razorpayPaymentId}`,
    );
    const isVerified = constantTimeEquals(expectedSignature, String(razorpaySignature));

    // 5. Update payment record atomically via SECURITY DEFINER RPC
    const { data: result, error: rpcError } = await supabaseAdmin.rpc(
      "record_payment_verification",
      {
        p_booking_id: bookingId,
        p_razorpay_order_id: razorpayOrderId,
        p_razorpay_payment_id: razorpayPaymentId,
        p_razorpay_signature: razorpaySignature,
        p_verified: isVerified,
      },
    );

    if (rpcError) {
      console.error("record_payment_verification RPC error:", rpcError);
      return jsonResponse({ error: "DB update failed" }, 500);
    }

    return jsonResponse({
      success: isVerified,
      idempotent: result?.idempotent ?? false,
    });
  } catch (err) {
    console.error("verify-payment error:", err);
    return jsonResponse({ error: "Internal server error" }, 500);
  }
});
