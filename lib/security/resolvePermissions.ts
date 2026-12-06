import type { SupabaseClient } from "@supabase/supabase-js"
import type { SecurityProfile } from "./SecurityUserFactory"
import type { SecurityRoleRecord } from "@/lib/services/RoleService"
import type { PermissionKey } from "./types"
import { createSecurityUser } from "./SecurityUserFactory"

export class PermissionResolutionError extends Error {}

// No session or client is stored here. completeVisibility is permitted ONLY at an
// existing privileged resolution path whose reads already bypass permission RLS.
export async function resolveProfilePermissions(
  client: SupabaseClient,
  profile: SecurityProfile,
  { completeVisibility = false } = {}
) {
  if (profile.actif !== true) return { user: createSecurityUser(profile, []), customRole: null }
  if (profile.custom_role_id == null) return { user: createSecurityUser(profile), customRole: null }
  const role = await client.from("security_roles").select("*").eq("id", profile.custom_role_id)
    .maybeSingle<SecurityRoleRecord>()
  if (role.error || !role.data || role.data.active !== true) {
    throw new PermissionResolutionError("Accès refusé : rôle personnalisé absent, inactif ou non vérifiable.")
  }
  const scope = role.data.scope_type
  if (!["global", "structure", "site", "service", "self"].includes(scope)) {
    throw new PermissionResolutionError("Accès refusé : périmètre personnalisé invalide.")
  }
  const result = await client.from("security_role_permissions").select("permission_key")
    .eq("role_id", role.data.id).returns<Array<{ permission_key: PermissionKey }>>()
  if (result.error || !result.data) throw new PermissionResolutionError("Accès refusé : lecture des permissions impossible.")
  if (result.data.length === 0 && !completeVisibility) {
    throw new PermissionResolutionError("Accès refusé : liste vide ou masquée par RLS, visibilité non vérifiable.")
  }
  const permissions = result.data.map(row => row.permission_key)
  return { user: createSecurityUser(profile, permissions, scope), customRole: role.data }
}

export async function resolveRequestPermissions(client: SupabaseClient) {
  const { data: { user }, error } = await client.auth.getUser()
  if (error || !user) throw new PermissionResolutionError("Authentification requise.")
  const result = await client.from("profiles").select("*").eq("id", user.id).maybeSingle<SecurityProfile>()
  if (result.error || !result.data) throw new PermissionResolutionError("Accès refusé : profil non vérifiable.")
  return resolveProfilePermissions(client, result.data)
}
