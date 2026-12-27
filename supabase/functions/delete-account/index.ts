import "jsr:@supabase/functions-js@2/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const statuses = {
  method_not_allowed: 405,
  unauthorized: 401,
  owner_must_transfer_or_delete: 409,
  account_data_delete_failed: 400,
  auth_delete_failed: 500,
  server_misconfigured: 500,
} as const;

function failure(message: keyof typeof statuses, error?: unknown) {
  if (error) console.error(message, error);
  return Response.json({ message }, {
    status: statuses[message],
    headers: message === "method_not_allowed" ? { Allow: "POST" } : undefined,
  });
}

function transient(error: unknown): boolean {
  if (error instanceof TypeError) return true; // fetch network failure
  if (!error || typeof error !== "object") return false;
  if ("name" in error && error.name === "AuthRetryableFetchError") return true;
  const status = "status" in error ? error.status : undefined;
  return typeof status === "number" &&
    (status === 0 || status === 408 || status === 429 || status >= 500);
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return failure("method_not_allowed");

  const authHeader = request.headers.get("Authorization");
  if (!authHeader) return failure("unauthorized");

  let stage: keyof typeof statuses = "server_misconfigured";
  try {
    const url = Deno.env.get("SUPABASE_URL")?.trim();
    const anon = Deno.env.get("SUPABASE_ANON_KEY")?.trim();
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim();
    if (!url || !anon || !service) return failure("server_misconfigured");

    const auth = { persistSession: false, autoRefreshToken: false };
    const userClient = createClient(url, anon, {
      global: { headers: { Authorization: authHeader } },
      auth,
    });
    const adminClient = createClient(url, service, { auth });

    stage = "unauthorized";
    const { data: { user }, error: userError } = await userClient.auth
      .getUser();
    if (userError || !user) return failure(stage, userError);

    stage = "account_data_delete_failed";
    const { error: rpcError } = await userClient.rpc("delete_my_account_data");
    if (rpcError) {
      return failure(
        rpcError.message === "owner_must_transfer_or_delete"
          ? "owner_must_transfer_or_delete"
          : stage,
        rpcError,
      );
    }

    stage = "auth_delete_failed";
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        const { error } = await adminClient.auth.admin.deleteUser(user.id);
        if (!error) return Response.json({ deleted: true });
        throw error;
      } catch (error) {
        if (attempt > 0 || !transient(error)) return failure(stage, error);
        console.error("Retrying Auth deletion", error);
        await new Promise((resolve) => setTimeout(resolve, 200));
      }
    }
    return failure(stage);
  } catch (error) {
    return failure(stage, error);
  }
});
