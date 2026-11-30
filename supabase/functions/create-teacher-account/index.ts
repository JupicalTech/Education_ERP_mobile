// Supabase Edge Function: create-teacher-account
// Creates an auth.users record using the Service Role key, then invokes the
// transactional `create_teacher` Postgres RPC as the calling principal/super_admin.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')!;
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

  const authHeader = req.headers.get('Authorization') ?? '';
  const callerClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });

  // 1. Verify caller is principal or super_admin
  const { data: caller, error: authErr } = await callerClient.auth.getUser();
  if (authErr || !caller.user) {
    return jsonResponse({ error: 'Unauthorized' }, 401);
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey);
  const { data: callerProfile } = await adminClient
    .from('profiles')
    .select('role')
    .eq('id', caller.user.id)
    .single();

  if (!callerProfile || !['principal', 'super_admin'].includes(callerProfile.role)) {
    return jsonResponse({ error: 'Forbidden' }, 403);
  }

  const payload = await req.json();
  const email = (payload.email as string | undefined)?.trim();
  if (!email) {
    return jsonResponse({ error: 'Teacher email is required' }, 400);
  }

  // 2. Create auth user (auto-confirmed so it works without SMTP rate limits)
  const { data: createdUser, error: createErr } =
    await adminClient.auth.admin.createUser({
      email,
      email_confirm: true,
      user_metadata: {
        role: 'teacher',
        first_name: payload.first_name,
        last_name: payload.last_name,
      },
    });

  if (createErr || !createdUser.user) {
    return jsonResponse(
      { error: createErr?.message ?? 'Failed to create auth user' },
      400,
    );
  }

  // 3. Call transactional create_teacher RPC using caller's JWT context
  const { data: teacherId, error: rpcErr } = await callerClient.rpc(
    'create_teacher',
    { payload: { ...payload, profile_id: createdUser.user.id } },
  );

  if (rpcErr) {
    // Rollback auth user if DB transaction fails
    await adminClient.auth.admin.deleteUser(createdUser.user.id);
    return jsonResponse({ error: rpcErr.message }, 400);
  }

  return jsonResponse({ teacher_id: teacherId }, 200);
});
