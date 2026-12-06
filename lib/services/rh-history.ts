type HistoryPayload = {
  agentId: number | string
  type: string
  titre?: string
  description: string
  utilisateur?: string
}

// Legacy callers remain compatible. The database trigger records the event
// within the original transaction; browser-authored actor/descriptions are ignored.
export async function addHistory(payload: HistoryPayload) {
  if (!payload.agentId) throw new Error("Agent requis pour l’historique.")
}
