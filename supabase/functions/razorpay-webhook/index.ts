// Edge Function: razorpay-webhook
// Server-to-server webhook from Razorpay for payment event reconciliation.
// Validates X-Razorpay-Signature using RAZORPAY_WEBHOOK_SECRET.
// Idempotent — same payment ID processed twice has no effect.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const RAZORPAY_WEBHOOK_SECRET = Deno.env.get("RAZORPAY_WEBHOOK_SECRET") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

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
  try {
    if (!RAZORPAY_WEBHOOK_SECRET) {
      return new Response("Webhook secret not configured", { status: 500 });
    }

    const rawBody = await req.text();
    const signature = req.headers.get("X-Razorpay-Signature");

    if (!signature) {
      return new Response("Missing signature", { status: 400 });
    }

    const expectedSig = await computeHmacSha256Hex(RAZORPAY_WEBHOOK_SECRET, rawBody);
    if (!constantTimeEquals(expectedSig, signature)) {
      console.error("Webhook signature mismatch");
      return new Response("Invalid signature", { status: 401 });
    }

    const event = JSON.parse(rawBody);
    const eventType = event.event as string;
    const paymentEntity = event.payload?.payment?.entity;

    if (!paymentEntity) {
      return new Response("OK", { status: 200 });
    }

    const razorpayPaymentId = paymentEntity.id as string;
    const razorpayOrderId = paymentEntity.order_id as string;
    const status = paymentEntity.status as string;

    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    const { data: existing } = await supabase
      .from("payments")
      .select("id, status, razorpay_payment_id")
      .eq("razorpay_order_id", razorpayOrderId)
      .maybeSingle();

    if (!existing) {
      return new Response("OK", { status: 200 });
    }

    if (
      existing.razorpay_payment_id === razorpayPaymentId &&
      ["PAID", "FAILED"].includes(existing.status)
    ) {
      return new Response("OK", { status: 200 });
    }

    if (eventType === "payment.captured" && status === "captured") {
      await supabase
        .from("payments")
        .update({
          status: "PAID",
          escrow_status: "held",
          razorpay_payment_id: razorpayPaymentId,
          updated_at: new Date().toISOString(),
        })
        .eq("razorpay_order_id", razorpayOrderId);
    } else if (eventType === "payment.failed" || status === "failed") {
      await supabase
        .from("payments")
        .update({
          status: "FAILED",
          updated_at: new Date().toISOString(),
        })
        .eq("razorpay_order_id", razorpayOrderId);
    }

    return new Response("OK", { status: 200 });
  } catch (err) {
    console.error("razorpay-webhook error:", err);
    return new Response("Internal error", { status: 500 });
  }
});
