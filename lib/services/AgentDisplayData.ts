import type { SupabaseClient } from "@supabase/supabase-js"

type PersonalAgent = { id: number; nom: string | null; service_id: number | null; statut: string | null; temps: string | null }
export async function loadPersonalAgent(client: SupabaseClient, agentId: string | number) {
  try {
    const { data, error } = await client.from("agents").select("id, nom, service_id, statut, temps").eq("id", agentId).single()
    if (error || !data) return { agent: null, serviceLabel: "Service non chargé", error: "Impossible de charger votre dossier agent." }
    const agent = data as PersonalAgent
    if (agent.service_id == null) return { agent, serviceLabel: "Aucun service rattaché", error: null }
    const result = await client.from("services").select("nom").eq("id", agent.service_id).maybeSingle()
    if (result.error) return { agent, serviceLabel: "Erreur de chargement du service", error: null }
    if (!result.data?.nom) return { agent, serviceLabel: "Service non accessible ou introuvable", error: null }
    return { agent, serviceLabel: result.data.nom as string, error: null }
  } catch {
    return { agent: null, serviceLabel: "Service non chargé", error: "Impossible de charger votre dossier agent." }
  }
}

export async function loadAccountContact(client: SupabaseClient, agentId: string | number): Promise<string> {
  try {
    const { data: auth, error: authError } = await client.auth.getUser()
    if (authError || !auth.user) return "Session non valide : lecture refusée"
    const viewer = await client.from("profiles").select("actif").eq("id", auth.user.id).single()
    if (viewer.error || viewer.data?.actif !== true) return "Profil non vérifiable ou inactif : lecture refusée"
    // Same authenticated client throughout. RLS controls both dossier and account visibility.
    const agent = await client.from("agents").select("id").eq("id", agentId).maybeSingle()
    if (agent.error) return "Erreur de chargement du dossier : lecture refusée"
    if (!agent.data) return "Dossier non accessible : lecture refusée"
    const result = await client.from("profiles").select("contact_email").eq("agent_id", agentId).maybeSingle()
    if (result.error) return "Erreur de chargement de l’email de contact"
    if (!result.data) return "Aucun compte visible : lecture non confirmée"
    const email: unknown = result.data.contact_email
    if (email == null || email === "") return "Non renseigné"
    if (typeof email !== "string" || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim()) || /@auth\.agentis\.local$/i.test(email.trim())) {
      return "Email de contact invalide"
    }
    return email.trim()
  } catch {
    return "Erreur de chargement de l’email de contact"
  }
}
