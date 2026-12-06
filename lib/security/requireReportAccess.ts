import "server-only"
import type { SupabaseClient } from "@supabase/supabase-js"
import { resolveEffectivePermissionsContext } from "./effectivePermissionsRpc"
import { PermissionService } from "./PermissionService"

export class ReportAccessError extends Error {}

export async function requireReportAccess(client: SupabaseClient, mode: "planning" | "temps") {
  let securityUser
  try { securityUser = (await resolveEffectivePermissionsContext(client)).user }
  catch (error) { throw new ReportAccessError(error instanceof Error ? error.message : "Autorisation non vérifiable.") }
  if (!PermissionService.has(securityUser, "rapports.view")) {
    throw new ReportAccessError("Accès refusé : permission rapports.view requise.")
  }
  const scope = securityUser.scope
  if (scope.type === "global") return { siteIds: null }
  // Validated rule: aggregate only planning rows visible under this request's
  // reviewed RLS, never all assignments of an agent found inside the scope.
  if (mode === "temps") return { siteIds: null, scoped: true }

  if (scope.type !== "site" && scope.type !== "structure") {
    // A service/personnel scope is a row scope, not a site-wide grant.
    return { siteIds: null, scoped: true }
  }
  let query = client.from("sites").select("id, structure_id")
  if (scope.type === "site") query = query.in("id", scope.siteIds ?? [])
  else query = query.in("structure_id", scope.structureIds ?? [])
  const { data: sites, error: siteError } = await query
    .returns<Array<{ id: string | number; structure_id: string | number | null }>>()
  if (siteError || !sites?.length) throw new ReportAccessError("Aucun périmètre de sites vérifiable pour ce rapport.")
  const siteIds = sites.filter(site => PermissionService.can(securityUser, "rapports.view", {
    siteId: site.id, structureId: site.structure_id,
  })).map(site => site.id)
  if (!siteIds.length) throw new ReportAccessError("Accès refusé : aucun site autorisé.")
  return { siteIds }
}
