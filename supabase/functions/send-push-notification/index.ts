// Supabase Edge Function: send-push-notification
// Dispatches pending/retrying `app_notifications` via Firebase Cloud Messaging HTTP v1 API,
// records delivery/failure audit rows in `app_notification_delivery_logs`, and handles retries.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

function base64UrlEncode(data: Uint8Array | string): string {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data;
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const pemContents = pem
    .replace('-----BEGIN PRIVATE KEY-----', '')
    .replace('-----END PRIVATE KEY-----', '')
    .split('')
    .filter((ch) => ch.trim().length > 0)
    .join('');
  const binaryDer = Uint8Array.from(atob(pemContents), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey(
    'pkcs8',
    binaryDer.buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
}

async function getFcmAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    }),
  );
  const unsigned = `${header}.${claim}`;
  const key = await importPrivateKey(sa.private_key);
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    new TextEncoder().encode(unsigned),
  );
  const jwt = `${unsigned}.${base64UrlEncode(new Uint8Array(signature))}`;

  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: jwt,
    }),
  });
  if (!tokenRes.ok) {
    const errText = await tokenRes.text();
    throw new Error(`Google OAuth error (${tokenRes.status}): ${errText}`);
  }
  const tokenJson = await tokenRes.json();
  return tokenJson.access_token as string;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    const saRaw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? '';

    if (!supabaseUrl || !serviceRoleKey) {
      return new Response(
        JSON.stringify({ error: 'Missing Supabase server credentials' }),
        { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    const adminClient = createClient(supabaseUrl, serviceRoleKey);

    let notificationIds: string[] | null = null;
    try {
      const body = await req.json();
      if (Array.isArray(body?.notification_ids)) {
        notificationIds = body.notification_ids.map((v: unknown) => String(v));
      }
    } catch (_) {
      // Optional JSON body
    }

    let query = adminClient
      .from('app_notifications')
      .select('id, recipient_user_id, recipient_vendor_id, notification_type, module_name, title, push_preview, route_target, reference_type, reference_id, reference_label, push_attempts')
      .in('delivery_status', ['pending_push', 'retrying'])
      .lt('push_attempts', 5)
      .order('created_at', { ascending: true })
      .limit(50);

    if (notificationIds && notificationIds.length > 0) {
      query = query.in('id', notificationIds);
    }

    const { data: pending, error: fetchErr } = await query;
    if (fetchErr) throw fetchErr;
    if (!pending || pending.length === 0) {
      return new Response(
        JSON.stringify({ processed: 0, sent: 0, failed: 0, message: 'No pending notifications' }),
        { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    if (!saRaw.trim()) {
      // Mark truthfully that FCM service account is not configured yet
      for (const row of pending) {
        const nextAttempt = (row.push_attempts ?? 0) + 1;
        await adminClient.from('app_notifications').update({
          delivery_status: 'failed',
          push_attempts: nextAttempt,
          last_error: 'FIREBASE_SERVICE_ACCOUNT secret not configured on Edge Function',
        }).eq('id', row.id);
        await adminClient.from('app_notification_delivery_logs').insert({
          notification_id: row.id,
          channel: 'fcm_android',
          attempt_number: nextAttempt,
          status: 'failed',
          error_code: 'MISSING_SECRET',
          error_message: 'FIREBASE_SERVICE_ACCOUNT secret not configured on Edge Function',
        });
      }
      return new Response(
        JSON.stringify({ processed: pending.length, sent: 0, failed: pending.length, error: 'FIREBASE_SERVICE_ACCOUNT not set' }),
        { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    const sa = JSON.parse(saRaw) as ServiceAccount;
    const accessToken = await getFcmAccessToken(sa);
    const fcmEndpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    let sentCount = 0;
    let failedCount = 0;

    for (const row of pending) {
      const nextAttempt = (row.push_attempts ?? 0) + 1;
      let tokenQuery = adminClient
        .from('user_push_tokens')
        .select('id, device_token, platform')
        .eq('is_active', true);

      if (row.recipient_user_id && row.recipient_vendor_id) {
        tokenQuery = tokenQuery.or(`user_id.eq.${row.recipient_user_id},vendor_id.eq.${row.recipient_vendor_id}`);
      } else if (row.recipient_user_id) {
        tokenQuery = tokenQuery.eq('user_id', row.recipient_user_id);
      } else if (row.recipient_vendor_id) {
        tokenQuery = tokenQuery.eq('vendor_id', row.recipient_vendor_id);
      }

      const { data: tokens } = await tokenQuery;
      if (!tokens || tokens.length === 0) {
        await adminClient.from('app_notifications').update({
          delivery_status: 'skipped_no_token',
          push_attempts: nextAttempt,
          last_error: 'No active FCM device token registered for recipient',
        }).eq('id', row.id);
        await adminClient.from('app_notification_delivery_logs').insert({
          notification_id: row.id,
          channel: 'fcm_android',
          attempt_number: nextAttempt,
          status: 'skipped',
          error_code: 'NO_TOKEN',
          error_message: 'No active device token registered',
        });
        continue;
      }

      let rowSentAny = false;
      let lastErrMsg: string | null = null;

      for (const tok of tokens) {
        const fcmPayload = {
          message: {
            token: tok.device_token,
            notification: {
              title: String(row.title ?? 'SIYA ONE'),
              body: String(row.push_preview ?? 'New update in SIYA ONE. Tap to view.'),
            },
            data: {
              notification_id: String(row.id),
              notification_type: String(row.notification_type ?? ''),
              module_name: String(row.module_name ?? ''),
              route_target: String(row.route_target ?? 'dashboard'),
              reference_type: String(row.reference_type ?? ''),
              reference_id: String(row.reference_id ?? ''),
              reference_label: String(row.reference_label ?? ''),
              click_action: 'FLUTTER_NOTIFICATION_CLICK',
            },
            android: {
              priority: 'HIGH',
              notification: {
                channel_id: 'siya_one_alerts',
                tag: String(row.id),
              },
            },
          },
        };

        const res = await fetch(fcmEndpoint, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${accessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify(fcmPayload),
        });

        const resBody = await res.json().catch(() => ({}));
        if (res.ok) {
          rowSentAny = true;
          await adminClient.from('app_notification_delivery_logs').insert({
            notification_id: row.id,
            token_id: tok.id,
            channel: 'fcm_android',
            attempt_number: nextAttempt,
            status: 'sent',
            provider_message_id: resBody?.name ? String(resBody.name) : null,
          });
        } else {
          const errCode = resBody?.error?.details?.[0]?.errorCode ?? resBody?.error?.status ?? String(res.status);
          lastErrMsg = resBody?.error?.message ? String(resBody.error.message) : `HTTP ${res.status}`;
          await adminClient.from('app_notification_delivery_logs').insert({
            notification_id: row.id,
            token_id: tok.id,
            channel: 'fcm_android',
            attempt_number: nextAttempt,
            status: 'failed',
            error_code: String(errCode),
            error_message: lastErrMsg,
          });
          if (errCode === 'UNREGISTERED' || errCode === 'INVALID_ARGUMENT') {
            await adminClient.from('user_push_tokens').update({ is_active: false }).eq('id', tok.id);
          }
        }
      }

      if (rowSentAny) {
        sentCount++;
        await adminClient.from('app_notifications').update({
          delivery_status: 'sent',
          push_attempts: nextAttempt,
          delivered_at: new Date().toISOString(),
          last_error: null,
        }).eq('id', row.id);
      } else {
        failedCount++;
        await adminClient.from('app_notifications').update({
          delivery_status: nextAttempt < 3 ? 'retrying' : 'failed',
          push_attempts: nextAttempt,
          last_error: lastErrMsg ?? 'FCM delivery failed',
        }).eq('id', row.id);
      }
    }

    return new Response(
      JSON.stringify({ processed: pending.length, sent: sentCount, failed: failedCount }),
      { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
    );
  } catch (e) {
    return new Response(
      JSON.stringify({ error: String(e) }),
      { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
    );
  }
});
