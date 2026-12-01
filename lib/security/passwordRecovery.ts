import type { Session, SupabaseClient } from "@supabase/supabase-js"

export const recoveryMarkerKey = "agentis-password-recovery"
const invalidLink = "Le lien de réinitialisation est invalide, a expiré ou a déjà été utilisé. Demandez un nouveau lien."

export function authErrorFrench(error: unknown, fallback = "Impossible de vérifier le lien. Réessayez ou demandez un nouveau lien."): string {
  const code = error && typeof error === "object" && "code" in error ? String(error.code) : ""
  const message = error instanceof Error ? error.message : ""
  if (["otp_expired", "flow_state_expired", "flow_state_not_found", "bad_code_verifier", "validation_failed", "session_not_found"].includes(code)) return invalidLink
  if (code === "pkce_code_verifier_not_found" || /code verifier|PKCE.*verifier/i.test(message)) return "Ouvrez ce lien dans le navigateur utilisé pour demander la réinitialisation. Sinon, demandez un nouveau lien depuis ce navigateur."
  if (["over_email_send_rate_limit", "over_request_rate_limit"].includes(code) || /rate limit|too many requests/i.test(message)) return "Trop de demandes ont été effectuées. Patientez avant de réessayer."
  if (code === "same_password") return "Choisissez un mot de passe différent de l’ancien."
  if (code === "weak_password") return "Le mot de passe ne respecte pas les exigences de sécurité du compte. Choisissez-en un plus robuste."
  if (code === "invalid_credentials") return "Identifiant ou mot de passe incorrect."
  if (code === "email_address_invalid") return "L’adresse e-mail n’est pas valide."
  if (/fetch|network|connection/i.test(message)) return "Connexion au service d’authentification impossible. Vérifiez votre connexion et réessayez."
  // Never echo a provider response, URL, token or arbitrary server message.
  return fallback
}

function sessionIdentity(session: Session): string {
  try {
    const part = session.access_token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")
    const claims: unknown = JSON.parse(atob(part))
    if (claims && typeof claims === "object" && "session_id" in claims && typeof claims.session_id === "string") return claims.session_id
  } catch { /* Identity is accepted only after Auth validates the user. */ }
  throw new Error(invalidLink)
}

async function verifiedSession(client: SupabaseClient): Promise<Session> {
  const { data, error } = await client.auth.getSession()
  if (error) throw error
  if (!data.session) throw new Error(invalidLink)
  const identity = await client.auth.getUser()
  if (identity.error) throw identity.error
  if (!identity.data.user || identity.data.user.id !== data.session.user.id) throw new Error(invalidLink)
  return data.session
}

export async function initializeRecovery(client: SupabaseClient, href: string, storage: Storage, confirmTokenHash = false): Promise<"ready" | "confirm"> {
  const url = new URL(href)
  const hash = new URLSearchParams(url.hash.slice(1))
  if (url.searchParams.has("error") || url.searchParams.has("error_code") || url.searchParams.has("error_description") || hash.has("error") || hash.has("error_code") || hash.has("error_description")) {
    storage.removeItem(recoveryMarkerKey)
    throw new Error(invalidLink)
  }
  const tokenHash = hash.get("token_hash")
  const access = hash.get("access_token"), refresh = hash.get("refresh_token")
  const code = url.searchParams.get("code")
  if (tokenHash) {
    storage.removeItem(recoveryMarkerKey)
    if (hash.get("type") !== "recovery") throw new Error(invalidLink)
    // A GET or email scanner must not redeem a direct recovery token.
    if (!confirmTokenHash) return "confirm"
    const result = await client.auth.verifyOtp({ token_hash: tokenHash, type: "recovery" })
    if (result.error) throw result.error
  } else if (access || refresh) {
    storage.removeItem(recoveryMarkerKey)
    if (!access || !refresh || hash.get("type") !== "recovery") throw new Error(invalidLink)
    const result = await client.auth.setSession({ access_token: access, refresh_token: refresh })
    if (result.error) throw result.error
  } else if (code) {
    storage.removeItem(recoveryMarkerKey)
    const flowId = url.searchParams.get("sb_flow_id")
    const result = await client.auth.exchangeCodeForSession(code, flowId ? { flowId } : undefined)
    if (result.error) throw result.error
    if (!("redirectType" in result.data) || result.data.redirectType !== "recovery") throw new Error(invalidLink)
  } else {
    // A normal login session alone is not a recovery link. Permit F5 only for
    // the exact recovery session previously verified in this tab.
    await assertRecoverySession(client, storage)
    return "ready"
  }
  const session = await verifiedSession(client)
  storage.setItem(recoveryMarkerKey, JSON.stringify({ userId: session.user.id, sessionId: sessionIdentity(session) }))
  return "ready"
}

export async function assertRecoverySession(client: SupabaseClient, storage: Storage): Promise<void> {
  const session = await verifiedSession(client)
  let marker: unknown
  try { marker = JSON.parse(storage.getItem(recoveryMarkerKey) ?? "null") } catch { throw new Error(invalidLink) }
  if (!marker || typeof marker !== "object" || !("userId" in marker) || !("sessionId" in marker)
    || marker.userId !== session.user.id || marker.sessionId !== sessionIdentity(session)) throw new Error(invalidLink)
}

export function recoveryErrorFrench(error: unknown): string {
  return error instanceof Error && error.message === invalidLink ? invalidLink : authErrorFrench(error)
}
