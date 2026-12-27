import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return Response.json({ message: "method_not_allowed" }, {
      status: 405,
      headers: { Allow: "POST" },
    });
  }

  const authHeader = request.headers.get("Authorization");
  if (!authHeader) {
    return Response.json({ message: "unauthorized" }, { status: 401 });
  }

  const url = Deno.env.get("SUPABASE_URL")!;
  const auth = { persistSession: false, autoRefreshToken: false };
  const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authHeader } },
    auth,
  });
  const { data: { user }, error: userError } = await userClient.auth.getUser();
  if (userError || !user) {
    return Response.json({ message: "unauthorized" }, { status: 401 });
  }

  const { error: rpcError } = await userClient.rpc("delete_my_account_data");
  if (rpcError) {
    if (rpcError.message.includes("owner_must_transfer_or_delete")) {
      return Response.json({ message: "owner_must_transfer_or_delete" }, {
        status: 409,
      });
    }
    return Response.json({ message: rpcError.message }, { status: 400 });
  }

  const adminClient = createClient(
    url,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth },
  );
  const { error: deleteError } = await adminClient.auth.admin.deleteUser(
    user.id,
  );
  if (deleteError) {
    return Response.json({ message: deleteError.message }, { status: 500 });
  }
  return Response.json({ deleted: true });
});
