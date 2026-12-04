import "server-only"
import type { SupabaseClient } from "@supabase/supabase-js"
import { EmailService } from "@/lib/services/EmailService"

/** Reserve the technical identity atomically. Never reuse or delete an existing account. */
export async function withInvitationAccount<T>(
  client: SupabaseClient,
  technicalEmail: string,
  contactEmail: string | null,
  operation: (id: string, trackCreatedAgent: (id: string | number) => void) => Promise<T>,
): Promise<T> {
  EmailService.validateInvitationConfiguration(contactEmail)
  let reservation
  try {
    reservation = await client.auth.admin.createUser({ email: technicalEmail, email_confirm: false })
  } catch {
    throw new Error("Création Auth non confirmée. Une vérification administrative est nécessaire avant de réessayer.")
  }
  if (reservation.error || !reservation.data.user?.id) {
    throw new Error("Création refusée : identifiant déjà utilisé ou compte impossible à créer. Aucun compte existant ne sera modifié.")
  }
  const id = reservation.data.user.id
  const createdAgents = new Set<string | number>()
  try {
    return await operation(id, agentId => { createdAgents.add(agentId) })
  } catch {
    // Only the identity created by this operation may be compensated.
    try {
      // Remove only inserted agents first (profiles.agent_id is ON DELETE SET NULL).
      // Keep the reserved Auth identity if this step fails, blocking blind duplicate retries.
      for (const agentId of createdAgents) {
        const result = await client.from("agents").delete().eq("id", agentId).select("id")
        if (result.error || result.data?.length !== 1 || String(result.data[0].id) !== String(agentId)) {
          throw new Error("agent cleanup unconfirmed")
        }
      }
      const cleanup = await client.auth.admin.deleteUser(id)
      if (cleanup.error) throw new Error("cleanup")
      // profiles.id -> auth.users.id ON DELETE CASCADE also removes owned site links.
    } catch {
      throw new Error("Invitation interrompue et nettoyage compensatoire non confirmé. Ne recréez pas le compte ; une reprise administrative est nécessaire.")
    }
    throw new Error("Invitation interrompue. Le compte Auth et les rattachements créés ont été supprimés ; une nouvelle tentative est possible. Tout lien déjà reçu est inutilisable.")
  }
}
