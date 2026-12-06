import "server-only"

import { NextResponse } from "next/server"
import type { SecurityRoleKey } from "./types"

function deny(message: string, status: number) {
  return NextResponse.json(
    { success: false, error: message, message },
    { status }
  )
}

export async function requireApiRole(
  request: Request,
  allowedRoles: readonly SecurityRoleKey[]
): Promise<NextResponse | null> {
  const authorization = request.headers.get("authorization")
  const token = authorization?.match(/^Bearer\s+(\S+)$/i)?.[1]

  if (!token) return deny("Authentification requise.", 401)

  try {
    // Reuse the existing server client, only after a token was provided.
    const { supabaseAdmin } = await import("@/lib/supabase-admin")
    const { data: { user }, error: userError } =
      await supabaseAdmin.auth.getUser(token)

    if (userError || !user) return deny("Session invalide.", 401)

    const { data: profile, error: profileError } = await supabaseAdmin
      .from("profiles")
      .select("id, role, actif, custom_role_id")
      .eq("id", user.id)
      .maybeSingle()

    if (profileError) return deny("Impossible de vérifier les autorisations.", 503)
    // No validated endpoint permission/scope mapping exists for custom profiles.
    // Their base role must never authorize this role-only API.
    if (!profile || profile.actif !== true || profile.custom_role_id != null || !allowedRoles.includes(profile.role)) {
      return deny("Vous n’avez pas l’autorisation d’effectuer cette action.", 403)
    }

    return null
  } catch {
    // Fail closed without exposing tokens, configuration or backend errors.
    return deny("Impossible de vérifier les autorisations.", 503)
  }
}
