import type { SupabaseClient } from "@supabase/supabase-js"

// An acknowledgement only: the caller cannot supply the actor, action or history.
export async function confirmPlanningAudit(client: SupabaseClient, assignmentId: string | number | null | undefined) {
  if (assignmentId == null) throw new Error("Identifiant requis pour confirmer la traçabilité du planning.")
  const { data, error } = await client.rpc("agentis_confirm_planning_audit_v1", {
    assignment_id: assignmentId,
  })
  if (error || data !== true) {
    throw new Error("Opération de planning écrite, mais sa traçabilité serveur n’a pas pu être confirmée. Vérifiez son état avant toute nouvelle tentative.")
  }
}
