import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Método no permitido." }), {
      status: 405, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const authHeader = req.headers.get("Authorization");
  if (!supabaseUrl || !anonKey || !serviceRoleKey || !authHeader) {
    return new Response(JSON.stringify({ error: "Falta configuración segura o sesión." }), {
      status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  try {
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData.user) throw new Error("La sesión no es válida. Vuelve a iniciar sesión.");

    const body = await req.json();
    const targetUserId = String(body?.targetUserId || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(targetUserId)) {
      throw new Error("El identificador del perfil no es válido.");
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: actor, error: actorError } = await admin
      .from("profiles").select("role").eq("id", userData.user.id).single();
    if (actorError || !actor || !["unit_director", "director", "subdirector", "maintenance"].includes(actor.role)) {
      throw new Error("No tienes permisos para eliminar perfiles.");
    }

    const { data: target } = await admin
      .from("profiles").select("photo_url").eq("id", targetUserId).maybeSingle();

    const { data, error } = await admin.rpc("delete_profile_with_archive", {
      p_actor_id: userData.user.id,
      p_target_id: targetUserId,
    });
    if (error) throw new Error(error.message);

    // Limpia el avatar de Storage si está guardado como ruta interna del bucket.
    if (target?.photo_url && !/^https:\/\//i.test(target.photo_url)) {
      const { error: storageError } = await admin.storage.from("officer-avatars").remove([target.photo_url]);
      if (storageError) console.warn("No se pudo limpiar el avatar antiguo:", storageError.message);
    }

    return new Response(JSON.stringify({ data }), {
      status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "No se pudo eliminar el perfil.";
    return new Response(JSON.stringify({ error: message }), {
      status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
