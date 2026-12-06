import type { SupabaseClient } from "@supabase/supabase-js"
import { resolveRequestPermissions } from "./resolvePermissions"
import { PermissionService } from "./PermissionService"
import { ensureActiveSite } from "@/lib/services/SiteAvailability"

export async function requireProfessionalEdit(client: SupabaseClient, agentId: string | number,
  destination?: { siteId?: string | number | null; serviceId?: string | number | null }, newAssignment = false) {
  const { user } = await resolveRequestPermissions(client)
  const agent = await client.from("agents").select("id, site_id, service_id").eq("id", agentId)
    .maybeSingle<{ id: string | number; site_id: string | number | null; service_id: string | number | null }>()
  if (agent.error || !agent.data) throw new Error("Agent inaccessible : affectation refusée.")
  const siteId = destination?.siteId === undefined ? agent.data.site_id : destination.siteId
  const serviceId = destination?.serviceId === undefined ? agent.data.service_id : destination.serviceId
  for (const context of [agent.data, { id: agentId, site_id: siteId, service_id: serviceId }]) {
    let structureId: string | number | null = null
    if (context.site_id != null) {
      const site = await client.from("sites").select("id, structure_id").eq("id", context.site_id)
        .maybeSingle<{ id: string | number; structure_id: string | number | null }>()
      if (site.error || !site.data) throw new Error("Périmètre du site non vérifiable.")
      structureId = site.data.structure_id
    }
    if (!PermissionService.can(user, "agents.edit", { agentId, siteId: context.site_id, serviceId: context.service_id, structureId })) {
      throw new Error("Modification professionnelle hors permissions ou périmètre.")
    }
  }
  if (siteId != null && (newAssignment || String(siteId) !== String(agent.data.site_id))) await ensureActiveSite(client, siteId)
}

// Table allowlist is fixed: no account/profile field is forwarded to this writer.
export async function updateProfessionalAgent(client: SupabaseClient, agentId: string | number, payload: Record<string, unknown>) {
  try {
    for (const key of ["role", "custom_role_id", "structure_id", "agent_id", "actif"]) {
      if (key in payload) throw new Error("Les autorisations du compte ne sont pas des données professionnelles.")
    }
    const asId = (value: unknown): string | number | null | undefined => {
      if (value === undefined || value === null || typeof value === "string" || typeof value === "number") return value
      throw new Error("Identifiant professionnel invalide.")
    }
    await requireProfessionalEdit(client, agentId, { siteId: asId(payload.site_id), serviceId: asId(payload.service_id) })
    return await client.from("agents").update(payload).eq("id", agentId).select("*")
  } catch (error) {
    return { data: null, error: { message: error instanceof Error ? error.message : "Modification professionnelle refusée." } }
  }
}
