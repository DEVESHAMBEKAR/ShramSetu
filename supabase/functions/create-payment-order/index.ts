// Edge Function: create-payment-order
// Creates a Razorpay order server-side and records it in the DB.
// NEVER trusts the client for amount — reads from authoritative booking data.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const RAZORPAY_KEY_ID = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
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

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (!RAZORPAY_KEY_ID || !RAZORPAY_KEY_SECRET) {
      return jsonResponse({ error: "Razorpay gateway secrets are not configured on server" }, 500);
    }

    // 1. Parse input
    const { bookingId, customerId: bodyCustomerId } = await req.json();
    if (!bookingId) {
      return jsonResponse({ error: "bookingId required" }, 400);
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
      return jsonResponse({ error: "Unauthorized: customer identity missing" }, 401);
    }

    // 3. Validate booking belongs to customer and is in a payable state
    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const { data: booking, error: bookingError } = await supabaseAdmin
      .from("bookings")
      .select("id, customer_id, worker_id, base_amount, labor_allowance, status")
      .eq("id", bookingId)
      .single();

    if (bookingError || !booking) {
      return jsonResponse({ error: "Booking not found" }, 404);
    }

    if (booking.customer_id !== effectiveCustomerId) {
      return jsonResponse({ error: "Unauthorized for this booking" }, 403);
    }

    const normalizedStatus = String(booking.status ?? "").toLowerCase();
    if (!["pending", "accepted", "ontheway", "on_the_way", "arrived"].includes(normalizedStatus)) {
      return jsonResponse({ error: `Booking not payable. Status: ${booking.status}` }, 400);
    }

    // 4. Calculate authoritative amount from DB (base_amount holds the total booking quote)
    const baseAmount = parseFloat(String(booking.base_amount ?? "0")) || 0;
    const laborAllowance = parseFloat(String(booking.labor_allowance ?? "0")) || 0;
    const amountRupees = baseAmount > 0 ? baseAmount : laborAllowance;

    if (amountRupees <= 0 || amountRupees >= 1000000) {
      return jsonResponse({ error: "Invalid booking amount" }, 400);
    }

    const amountPaise = Math.round(amountRupees * 100);

    // 5. Check for existing payment (idempotency)
    const { data: existingPayment } = await supabaseAdmin
      .from("payments")
      .select("id, razorpay_order_id, amount_paise, status")
      .eq("booking_id", bookingId)
      .maybeSingle();

    if (existingPayment?.status === "PAID") {
      return jsonResponse({ error: "Booking already paid" }, 400);
    }

    if (
      existingPayment?.status === "PENDING" &&
      existingPayment?.razorpay_order_id &&
      String(existingPayment.razorpay_order_id).startsWith("order_") &&
      !String(existingPayment.razorpay_order_id).startsWith("order_sandbox_") &&
      existingPayment.amount_paise === amountPaise
    ) {
      return jsonResponse({
        orderId: existingPayment.razorpay_order_id,
        amount: amountPaise,
        currency: "INR",
        keyId: RAZORPAY_KEY_ID,
        bookingId,
      });
    }

    // 6. Create Razorpay order server-side using RAZORPAY_KEY_ID:RAZORPAY_KEY_SECRET
    const razorpayAuth = btoa(`${RAZORPAY_KEY_ID}:${RAZORPAY_KEY_SECRET}`);
    const razorpayRes = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: {
        "Authorization": `Basic ${razorpayAuth}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        amount: amountPaise,
        currency: "INR",
        receipt: `booking_${String(bookingId).substring(0, 8)}`,
        notes: { bookingId, customerId: effectiveCustomerId },
      }),
    });

    if (!razorpayRes.ok) {
      const errBody = await razorpayRes.text();
      console.error("Razorpay order creation failed:", errBody);
      return jsonResponse({ error: "Payment gateway error" }, 502);
    }

    const razorpayOrder = await razorpayRes.json();

    // 7. Store payment record via SECURITY DEFINER RPC
    const { error: dbError } = await supabaseAdmin.rpc("create_payment_record", {
      p_booking_id: bookingId,
      p_customer_id: effectiveCustomerId,
      p_worker_id: booking.worker_id,
      p_amount: amountRupees,
      p_amount_paise: amountPaise,
      p_razorpay_order_id: razorpayOrder.id,
      p_payment_method: "razorpay",
    });

    if (dbError) {
      console.error("DB payment record error:", dbError);
      return jsonResponse({ error: "Failed to record payment order" }, 500);
    }

    // 8. Return ONLY public checkout parameters (never return secret key)
    return jsonResponse({
      orderId: razorpayOrder.id,
      amount: amountPaise,
      currency: "INR",
      keyId: RAZORPAY_KEY_ID,
      bookingId,
    });
  } catch (err) {
    console.error("create-payment-order error:", err);
    return jsonResponse({ error: "Internal server error" }, 500);
  }
});
