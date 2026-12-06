import "server-only"

type SendInvitationInput = { to: string; inviteUrl: string; recipientName?: string | null }

function configuration() {
  const apiKey = process.env.BREVO_API_KEY?.trim()
  const email = process.env.BREVO_FROM_EMAIL?.trim()
  const name = process.env.BREVO_FROM_NAME?.trim() || "Agentis"
  if (!apiKey) throw new Error("BREVO_API_KEY est manquant.")
  if (!email || !/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(email)) {
    throw new Error("BREVO_FROM_EMAIL est manquant ou invalide.")
  }
  return { apiKey, sender: { email, name } }
}
function escapeHtml(value: string) {
  return value.replace(/[&<>"']/g, char => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[char]!)
}
export const EmailService = {
  validateInvitationConfiguration(to: string | null | undefined) {
    configuration()
    if (!to || !/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(to)) {
      throw new Error("Une adresse email de contact valide est obligatoire pour envoyer l’invitation.")
    }
  },
  async sendInvitation({ to, inviteUrl, recipientName }: SendInvitationInput) {
    this.validateInvitationConfiguration(to)
    const { apiKey, sender } = configuration()
    const url = new URL(inviteUrl)
    if (url.protocol !== "https:" && !(url.protocol === "http:" && ["localhost", "127.0.0.1"].includes(url.hostname))) {
      throw new Error("Le lien d’invitation est invalide.")
    }
    const name = recipientName?.trim() || "utilisateur"
    const htmlContent = `<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Votre invitation Agentis</title></head>
<body style="margin:0;background:#f1f5f9;font-family:Arial,sans-serif;color:#0f172a"><div style="max-width:600px;margin:32px auto;background:#ffffff;border-radius:12px;overflow:hidden">
<div style="background:#0f172a;color:#ffffff;padding:28px;font-size:26px;font-weight:bold">Agentis<span style="color:#f59e0b">.</span></div>
<div style="padding:32px"><h1 style="font-size:24px">Bienvenue sur Agentis</h1><p>Bonjour ${escapeHtml(name)},</p>
<p>Vous êtes invité à accéder à votre espace professionnel Agentis. Choisissez votre mot de passe à l’aide du bouton ci-dessous.</p>
<p style="margin:32px 0"><a href="${escapeHtml(inviteUrl)}" style="display:inline-block;background:#f59e0b;color:#0f172a;padding:14px 24px;border-radius:8px;text-decoration:none;font-weight:bold">Définir mon mot de passe</a></p>
<p>Ce lien est personnel et à usage unique. Ne le transmettez à personne. Votre identifiant de connexion vous est communiqué par votre administrateur ; votre adresse de contact reste distincte.</p>
<p>Si vous n’attendiez pas cette invitation, ignorez ce message ou contactez votre administrateur.</p><p>L’équipe Agentis</p></div></div></body></html>`
    let response: Response
    try {
      response = await fetch("https://api.brevo.com/v3/smtp/email", {
        method: "POST", redirect: "error", signal: AbortSignal.timeout(15000),
        headers: { "api-key": apiKey, "Content-Type": "application/json", Accept: "application/json" },
        body: JSON.stringify({ sender, to: [{ email: to }], subject: "Votre invitation à Agentis", htmlContent,
          textContent: `Bonjour ${name},\nVous êtes invité à accéder à Agentis. Définissez votre mot de passe : ${inviteUrl}\nCe lien est personnel et à usage unique. Ne le transmettez à personne.\nL’équipe Agentis` }),
      })
    } catch {
      // Never expose provider bodies, headers, keys or invitation tokens.
      throw new Error("Envoi de l’invitation non confirmé. Vérifiez l’état du compte avant toute nouvelle tentative.")
    }
    if (!response.ok) throw new Error("Brevo a refusé l’envoi de l’invitation. Vérifiez la configuration et le quota d’envoi.")
    // An HTTP success is acceptance by Brevo, not proof of delivery to the mailbox.
    return { accepted: true }
  },
}
export default EmailService
