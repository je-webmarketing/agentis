import type { SupabaseClient } from "@supabase/supabase-js"

// An unreadable site must not be interpreted as an active site.
export async function ensureActiveSite(client: SupabaseClient, siteId: string | number | null | undefined) {
  if (siteId == null) throw new Error("Site requis pour une nouvelle affectation.")
  const { data, error } = await client.from("sites").select("id, actif").eq("id", siteId).single()
  if (error || !data) throw new Error("Impossible de vérifier le site : affectation refusée.")
  if (data.actif !== true) throw new Error("Ce site est désactivé : nouvelle affectation interdite.")
}
