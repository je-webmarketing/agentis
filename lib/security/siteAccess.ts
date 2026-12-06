import type { SupabaseClient } from "@supabase/supabase-js"
import type { PermissionKey, SecurityUser } from "./types"
import { resolveEffectivePermissionsContext } from "./effectivePermissionsRpc"
import { PermissionService } from "./PermissionService"

// Client supplied by the caller: SSR request or current browser session, never admin.
export async function requireSitePermission(client: SupabaseClient, permission: PermissionKey, referencesOnly = false) {
  const resolved = await resolveEffectivePermissionsContext(client)
  let securityUser = resolved.user
  const hasCustomRole = resolved.hasCustomRole
  // Limited reference reads never grant access to the full Sites management pages.
  if (referencesOnly && permission === "sites.view" && !hasCustomRole &&
      (securityUser.role === "agent" || securityUser.role === "chef_service")) {
    securityUser = { ...securityUser, permissions: [...securityUser.permissions, "sites.view"] }
  }
  if (referencesOnly && (securityUser.scope.type === "service" || securityUser.scope.type === "self")) {
    if (!PermissionService.has(securityUser, permission)) throw new Error(`Accès refusé : permission ${permission} requise.`)
    if (securityUser.scope.type === "self" && securityUser.scope.agentId == null) throw new Error("Agent du périmètre non vérifiable.")
    const response = await client.rpc("agentis_site_references_v1")
    if (response.error) throw new Error("Références de sites non vérifiables.")
    const siteReferences = decodeSiteReferences(response.data, securityUser.id)
    return { ...securityUser, scope: { type: "site" as const, siteIds: siteReferences.map(site => site.id) }, siteReferences }
  }
  if (!PermissionService.has(securityUser, permission)) throw new Error(`Accès refusé : permission ${permission} requise.`)
  return securityUser
}


export type SiteReference = { id: string; nom: string; actif: boolean; structure_id: string | null }
function object(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}
function referenceId(value: unknown): value is string {
  return typeof value === "string" && /^-?(0|[1-9][0-9]*)$/.test(value)
}
export function decodeSiteReferences(value: unknown, userId: string): SiteReference[] {
  if (!object(value) || value.version !== 1 || value.complete !== true || value.user_id !== userId || !Array.isArray(value.sites)) {
    throw new Error("Références de sites invalides ou incomplètes.")
  }
  return value.sites.map((site: unknown) => {
    if (!object(site) || !referenceId(site.id) || typeof site.nom !== "string" || typeof site.actif !== "boolean" ||
      !(site.structure_id === null || referenceId(site.structure_id))) throw new Error("Référence de site invalide.")
    return { id: site.id, nom: site.nom, actif: site.actif, structure_id: site.structure_id }
  })
}

export function scopeSites<T>(query: T, user: SecurityUser): T {
  const filtered = query as T & { in(column: string, values: (string | number)[]): T }
  switch (user.scope.type) {
    case "global": return query
    case "structure": return filtered.in("structure_id", user.scope.structureIds ?? [])
    case "site": return filtered.in("id", user.scope.siteIds ?? [])
    default: throw new Error("Accès bloqué : visibilité des sites pour ce périmètre non validée.")
  }
}

export async function allowedStructureIds(client: SupabaseClient, user: SecurityUser) {
  if (user.scope.type === "global") return null
  if (user.scope.type === "structure") return user.scope.structureIds ?? []
  const result = await scopeSites(client.from("sites").select("structure_id"), user)
  if (result.error || !result.data) throw new Error("Impossible de vérifier le périmètre des structures.")
  return result.data.flatMap(row => row.structure_id == null ? [] : [row.structure_id as string | number])
}

export type SiteWrite = {
  nom: string
  structure_id: string | number | null
  actif: boolean
  type: string
  adresse: string
  code_postal: string
  ville: string
  telephone: string
  email: string
  responsable: string
  commentaire: string
}

export async function saveSite(client: SupabaseClient, payload: SiteWrite, id?: string) {
  const permission = id === undefined ? "sites.create" : "sites.edit"
  const user = await requireSitePermission(client, permission)
  if (id !== undefined) {
    const current = await scopeSites(client.from("sites").select("id, structure_id").eq("id", id), user).single()
    if (current.error || !current.data) throw new Error("Site inaccessible : modification interrompue.")
    if (!PermissionService.can(user, permission, { siteId: current.data.id, structureId: current.data.structure_id })) {
      throw new Error("Accès refusé au site actuel.")
    }
  }
  if (!PermissionService.can(user, permission, { siteId: id, structureId: payload.structure_id })) {
    throw new Error("Accès refusé au périmètre de destination.")
  }
  const query = id === undefined
    ? client.from("sites").insert(payload)
    : scopeSites(client.from("sites").update(payload).eq("id", id), user)
  const result = await query.select("id, actif, structure_id").single()
  if (result.error || !result.data || result.data.actif !== payload.actif ||
      String(result.data.structure_id ?? "") !== String(payload.structure_id ?? "") ||
      (id !== undefined && String(result.data.id) !== id)) {
    throw new Error("Enregistrement non confirmé : accès refusé ou résultat inattendu. Vérifiez le site avant de réessayer.")
  }
  return result.data
}
