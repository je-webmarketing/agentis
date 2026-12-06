import { requireSitePermission, scopeSites } from "@/lib/security/siteAccess"
import { supabase } from "@/lib/supabase"

export const SiteService = {
  async list() {
    const access = await requireSitePermission(supabase, "sites.view", true)
    if ("siteReferences" in access) return access.siteReferences
    const { data, error } = await scopeSites(supabase
      .from("sites")
      .select(`
        id,
        nom,
        actif,
        structure_id
      `)
      .order("nom", { ascending: true }), access)

    if (error) throw error

    return data ?? []
  },

  async getById(id: string | number) {
    const access = await requireSitePermission(supabase, "sites.view", true)
    if ("siteReferences" in access) {
      const site = access.siteReferences.find(reference => reference.id === String(id))
      if (!site) throw new Error("Site inaccessible dans les références autorisées.")
      return site
    }
    const { data, error } = await scopeSites(supabase
      .from("sites")
      .select(`
        id,
        nom,
        actif,
        structure_id
      `)
      .eq("id", id), access)
      .single()

    if (error) throw error

    return data
  },
}