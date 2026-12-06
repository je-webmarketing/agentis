export function importFailure(error: { code?: string; message?: string }) {
  const message = error.message ?? ""
  const known = /^(INVALID_IMPORT|AMBIGUOUS_IDENTITY|AGENT_UNAVAILABLE|PLANNING_CONFLICT|STALE_REVISION|IDEMPOTENCY_CONFLICT|FORBIDDEN|IMPORT_FAILED)(?::\s*(.*))?$/.exec(message)
  const code = known?.[1]
  if (error.code === "42501" || code === "FORBIDDEN") return { status: 403, code: "FORBIDDEN", message: known?.[2] || "Import refusé avec vos droits actuels." }
  if (["40001", "40P01", "55P03", "57014"].includes(error.code ?? "")) return { status: 503, code: "RETRYABLE_FAILURE", message: "Opération interrompue ou planning occupé. Réessayez avec le même identifiant d’import." }
  if (code === "INVALID_IMPORT" || ["22023", "22P02", "22007", "22008"].includes(error.code ?? "")) return { status: 400, code: "INVALID_IMPORT", message: known?.[2] || "Date, horaires ou format du fichier invalides." }
  if (code && ["AMBIGUOUS_IDENTITY", "AGENT_UNAVAILABLE", "PLANNING_CONFLICT", "STALE_REVISION", "IDEMPOTENCY_CONFLICT"].includes(code)) return { status: 409, code, message: known?.[2] || "Import incompatible avec le planning actuel." }
  if (error.code === "23514") return { status: 409, code: "AGENT_UNAVAILABLE", message: "Affectation refusée : absence, conflit ou site désactivé. Aucun changement de l’import n’a été conservé." }
  return { status: 503, code: "IMPORT_UNCONFIRMED", message: "Résultat de l’import non confirmé. Réessayez avec le même identifiant pour vérifier le reçu, sans créer un nouvel import." }
}
