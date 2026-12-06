import type { SupabaseClient } from "@supabase/supabase-js"
import type { PermissionKey, SecurityRoleKey, SecurityScope, SecurityUser } from "./types"
import { PermissionResolutionError } from "./resolvePermissions"
import { getRolePermissions } from "./RolePermissions"

const roles: readonly string[] = ["super_admin", "admin_rh", "responsable_rh", "responsable_site", "chef_service", "agent"]
const modules: readonly string[] = ["dashboard", "periscolaire", "planning", "supervision", "agents", "absences", "documents", "formations", "habilitations", "visites_medicales", "temps", "rapports", "sites", "services", "postes", "structures", "administration", "utilisateurs", "roles", "permissions", "parametres", "journaux", "securite"]
function record(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}
function permission(value: unknown): value is PermissionKey {
  if (value === "*") return true
  if (typeof value !== "string") return false
  const parts = value.split(".")
  const [module, action] = parts
  return parts.length === 2 && modules.includes(module) && ["view", "create", "edit", "delete", "export", "manage"].includes(action)
}
function role(value: unknown): value is SecurityRoleKey { return typeof value === "string" && roles.includes(value) }
function id(value: unknown): value is string { return typeof value === "string" && /^-?(0|[1-9][0-9]*)$/.test(value) }
function ids(value: unknown): value is string[] { return Array.isArray(value) && value.every(id) }

// Decoder is deliberately strict: no trust in a malformed/partial RPC response.
// expectedUserId must come from client.auth.getUser(), never from a URL or form.
export function decodeEffectivePermissions(value: unknown, expectedUserId: string): SecurityUser {
  const deny = () => new PermissionResolutionError("Accès refusé : réponse de permissions effective invalide ou incomplète.")
  if (!record(value) || value.version !== 1 || value.complete !== true || value.user_id !== expectedUserId ||
      value.active !== true || !role(value.role) || !Array.isArray(value.permissions) ||
      !value.permissions.every(permission) || !record(value.scope) ||
      !(value.custom_role_id === null || id(value.custom_role_id))) throw deny()
  const raw = value.scope
  let scope: SecurityScope
  switch (raw.type) {
    case "global": scope = { type: "global" }; break
    case "structure":
      if (!ids(raw.structureIds)) throw deny()
      scope = { type: "structure", structureIds: raw.structureIds }; break
    case "site":
      if (!ids(raw.siteIds)) throw deny()
      scope = { type: "site", siteIds: raw.siteIds }; break
    case "service":
      if (!ids(raw.serviceIds)) throw deny()
      scope = { type: "service", serviceIds: raw.serviceIds }; break
    case "self":
      if (!(raw.agentId === null || id(raw.agentId))) throw deny()
      scope = { type: "self", agentId: raw.agentId }; break
    default: throw deny()
  }
  if (value.custom_role_id === null) {
    const expected = [...getRolePermissions(value.role)].sort()
    const actual = [...value.permissions].sort()
    if (expected.length !== actual.length || expected.some((p, i) => p !== actual[i])) throw deny()
    const scopeType = { super_admin: "global", admin_rh: "global", responsable_rh: "structure", responsable_site: "site", chef_service: "service", agent: "self" }[value.role]
    if (scope.type !== scopeType) throw deny()
  }
  return { id: expectedUserId, role: value.role, active: true, permissions: value.permissions, scope }
}

// Request-scoped adapter for reviewed Sites and targeted planning writes.
// Deployment requires the reviewed SQL; no production activation is performed here.
// No fallback to standard-role rights or a privileged client.
export async function resolveEffectivePermissionsContext(client: SupabaseClient) {
  const { data: { user }, error } = await client.auth.getUser()
  if (error || !user) throw new PermissionResolutionError("Authentification requise.")
  const response = await client.rpc("agentis_effective_permissions_v1")
  if (response.error) throw new PermissionResolutionError("Accès refusé : résolution SQL du profil et des permissions impossible.")
  const securityUser = decodeEffectivePermissions(response.data, user.id)
  return { user: securityUser, hasCustomRole: response.data.custom_role_id !== null }
}

export async function resolveViaEffectivePermissionsRpc(client: SupabaseClient): Promise<SecurityUser> {
  return (await resolveEffectivePermissionsContext(client)).user
}
