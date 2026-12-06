import type { SupabaseClient } from "@supabase/supabase-js"
import type { ProfileRecord } from "@/lib/services/ProfileService"
import type { SecurityUser } from "./types"
import { getRolePermissions } from "./RolePermissions"
import { resolveProfilePermissions } from "./resolvePermissions"

export class UserAuthorizationError extends Error {
  constructor(message: string, readonly status = 403) { super(message) }
}
export const authorizationFields = ["role", "custom_role_id", "structure_id", "site_id", "service_id", "agent_id", "actif"] as const
export type UserMutation = "create" | "update" | "status" | "delete" | "sessions"
const same = (a: unknown, b: unknown) => (a == null && b == null) || String(a) === String(b)
const siteSet = (ids: readonly (string | number)[]) => [...new Set(ids.map(String))].sort().join(",")

// Actor is resolved server-side, never from request JSON. Metadata client is
// request-bound PUBLIC configuration + verified Bearer, never an admin client.
export async function authorizeUserChanges(
  actor: SecurityUser, current: ProfileRecord | null, future: ProfileRecord,
  operation: UserMutation, metadataClient: SupabaseClient,
  currentSites: readonly (string | number)[] = [], futureSites: readonly (string | number)[] = []
) {
  const deny = (message: string): never => { throw new UserAuthorizationError(message) }
  if (!actor.active || !["super_admin", "admin_rh"].includes(actor.role) || actor.scope.type !== "global") {
    deny("Délégation de gestion des utilisateurs non autorisée pour ce rôle ou périmètre.")
  }
  const defaults = [...getRolePermissions(actor.role)].sort()
  const effective = [...actor.permissions].sort()
  if (defaults.length !== effective.length || defaults.some((key, index) => key !== effective[index])) {
    deny("Permissions administratives effectives non autorisées pour cette délégation.")
  }
  const changed = authorizationFields.filter(key => !same(current?.[key], future[key]))
  const extraSitesChanged = siteSet(currentSites) !== siteSet(futureSites)
  if (current?.id === actor.id && (changed.length || extraSitesChanged || operation === "delete" || operation === "sessions")) {
    deny("Vous ne pouvez pas modifier vos propres autorisations ou votre statut depuis cette interface.")
  }
  if (actor.role === "admin_rh") {
    if (operation === "delete" || operation === "sessions") deny("Suppression réservée au super administrateur standard.")
    if (current?.id !== actor.id && ["super_admin", "admin_rh"].includes(current?.role ?? "")) {
      deny("Gestion d'un compte administratif privilégié interdite à admin_rh.")
    }
    if (future.role === "super_admin" || (future.role === "admin_rh" && current?.id !== actor.id)) {
      deny("Un admin_rh ne peut pas créer ou promouvoir un compte administratif privilégié.")
    }
    if (operation === "create" && (future.role !== "agent" || future.custom_role_id != null)) {
      deny("La création RH est réservée aux agents standards.")
    }
    if (current && current.id !== actor.id && current.role !== "agent") deny("La gestion RH des comptes est limitée aux agents standards.")
    if (current && (current.custom_role_id != null || future.custom_role_id != null ||
        changed.some(key => key !== "actif") || extraSitesChanged)) {
      deny("Modification des rôles et périmètres interdite à admin_rh.")
    }
  }

  // Check BOTH states before any profile/Auth/link write. Inactive profiles can
  // be reactivated by an authorized actor; an inactive custom role never inherits.
  for (const target of current ? [current, future] : [future]) {
    const resolved = await resolveProfilePermissions(metadataClient, target)
    if (actor.role !== "super_admin" && resolved.user.permissions.some(p => !actor.permissions.includes(p))) {
      deny("Les droits du compte cible dépassent les permissions de l'administrateur.")
    }
    if (resolved.customRole && resolved.customRole.base_role !== target.role) {
      deny("Le rôle standard ne correspond pas au rôle personnalisé attribué.")
    }
  }
  if (operation === "create" && future.agent_id != null) deny("Création avec agent existant non définie : association refusée.")
  if (future.role === "responsable_site" && future.site_id == null) deny("Le site principal du responsable est obligatoire.")
  if (futureSites.length && future.role !== "responsable_site") deny("Sites supplémentaires réservés au parcours responsable_site.")
  if (!["create", "update", "status"].includes(operation)) return

  // Referential checks use the caller's visibility. Missing/masked is a refusal,
  // not permission to write via the existing privileged service.
  type Reference = { id: string | number; structure_id?: string | number | null; site_id?: string | number | null;
    service_id?: string | number | null; actif?: boolean }
  async function reference(table: string, id: string | number | null) {
    if (id == null) return null
    const columns = table === "sites" ? "id, structure_id, actif" : table === "agents" ? "id, site_id, service_id" : "id"
    const result = await metadataClient.from(table).select(columns).eq("id", id).returns<Reference[]>().maybeSingle()
    if (result.error || !result.data) throw new UserAuthorizationError("Référence de périmètre inaccessible ou non vérifiable.", 403)
    return result.data
  }
  if (changed.length || extraSitesChanged) {
    await reference("structures", future.structure_id)
    const site = await reference("sites", future.site_id)
    if (operation === "create" && site && site.actif !== true) deny("Site désactivé : nouveau rattachement interdit.")
    await reference("services", future.service_id)
    const agent = await reference("agents", future.agent_id)
    if (site && future.structure_id != null && !same(site.structure_id, future.structure_id)) deny("Site hors de la structure demandée.")
    if (agent && future.site_id != null && !same(agent.site_id, future.site_id)) deny("Agent hors du site demandé.")
    if (agent && future.service_id != null && !same(agent.service_id, future.service_id)) deny("Agent hors du service demandé.")
    for (const siteId of futureSites) await reference("sites", siteId)
  }
}
