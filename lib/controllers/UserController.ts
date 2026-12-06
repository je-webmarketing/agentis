import { NextResponse } from "next/server"
import type { NextRequest } from "next/server"
import { createClient } from "@supabase/supabase-js"
import { supabaseAdmin } from "@/lib/supabase-admin"
import AdminUserService from "@/lib/services/AdminUserService"
import type { ProfileRecord } from "@/lib/services/ProfileService"
import UserValidator from "@/lib/validators/UserValidator"
import SecurityAuditService from "@/lib/services/SecurityAuditService"
import { resolveProfilePermissions, PermissionResolutionError } from "@/lib/security/resolvePermissions"
import { authorizeUserChanges, authorizationFields, UserAuthorizationError } from "@/lib/security/authorizeUserChanges"
import type { UserMutation } from "@/lib/security/authorizeUserChanges"
import type { SecurityUser } from "@/lib/security/types"

type AuthorizedAdmin = { id: string; role: "super_admin" | "admin_rh"; user: SecurityUser; token: string }
const jsonError = (error: string, status: number) => NextResponse.json({ ok: false, error }, { status })

async function requireAdmin(request: NextRequest): Promise<AuthorizedAdmin> {
  const token = request.headers.get("authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1]
  if (!token) throw new UserAuthorizationError("Authentification requise.", 401)
  const { data: { user }, error } = await supabaseAdmin.auth.getUser(token)
  if (error || !user) throw new UserAuthorizationError("Session invalide.", 401)
  // Existing administrative profile read; no privileged role/permission lookup added.
  const result = await supabaseAdmin.from("profiles").select("*").eq("id", user.id).maybeSingle<ProfileRecord>()
  if (result.error) throw new UserAuthorizationError("Autorisations non vérifiables.", 503)
  const profile = result.data
  if (!profile || !profile.actif || profile.custom_role_id != null ||
      (profile.role !== "super_admin" && profile.role !== "admin_rh")) {
    throw new UserAuthorizationError("Accès administratif refusé.")
  }
  const resolved = await resolveProfilePermissions(supabaseAdmin, profile)
  if (!resolved.user.active || resolved.user.scope.type !== "global") throw new UserAuthorizationError("Périmètre administratif non autorisé.")
  return { id: user.id, role: profile.role, user: resolved.user, token }
}
function metadataClient(admin: AuthorizedAdmin) {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  if (!url || !key) throw new UserAuthorizationError("Configuration publique de vérification indisponible.", 503)
  return createClient(url, key, { global: { headers: { Authorization: `Bearer ${admin.token}` } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } })
}
async function recheckActor(request: NextRequest, expected: AuthorizedAdmin) {
  const latest = await requireAdmin(request)
  if (latest.id !== expected.id || latest.role !== expected.role) throw new UserAuthorizationError("Vos autorisations ont changé : opération interrompue.", 409)
}
async function target(id: string) {
  // Reuse the existing authorized administrative listing, not a new privileged
  // client/table capability. Optimization to a narrower read is a separate change.
  const profile = (await AdminUserService.list()).find(item => item.id === id)
  if (!profile) throw new UserAuthorizationError("Compte cible introuvable ou non vérifiable.", 404)
  return profile
}
const extraSites = (profile: ProfileRecord) => (profile.responsable_site_affectations ?? [])
  .filter(link => link.actif && !link.principal).map(link => link.site_id)
const getId = (body: { id?: unknown }) => {
  if (typeof body.id !== "string" || !body.id.trim()) throw new UserAuthorizationError("Identifiant utilisateur obligatoire.", 400)
  return body.id.trim()
}
async function preflight(admin: AuthorizedAdmin, current: ProfileRecord | null, future: ProfileRecord,
  operation: UserMutation, nextSites = current ? extraSites(current) : []) {
  await authorizeUserChanges(admin.user, current, future, operation, metadataClient(admin), current ? extraSites(current) : [], nextSites)
}
function handleControllerError(error: unknown) {
  if (error instanceof UserAuthorizationError) return jsonError(error.message, error.status)
  if (error instanceof PermissionResolutionError) return jsonError(error.message, 403)
  return jsonError(error instanceof Error ? error.message : "Opération impossible.", 400)
}
export const UserController = {
  async list(request: NextRequest) {
    try { await requireAdmin(request); return NextResponse.json({ ok: true, data: await AdminUserService.list() }) }
    catch (error) { return handleControllerError(error) }
  },
  async create(request: NextRequest) {
    try {
      const admin = await requireAdmin(request)
      const input = UserValidator.validateCreate(await request.json())
      if (!input.login_identifier || !input.contact_email) return jsonError("Identifiant de connexion et email de contact obligatoires.", 400)
      // Creation must not be usable as an update/upsert of an existing identity.
      const login = input.login_identifier.trim().toLowerCase()
      const technicalEmail = `${login.replace(/[^a-z0-9._-]/g, "-")}@auth.agentis.local`
      const existing = await AdminUserService.list()
      if (existing.some(account => account.login_identifier?.trim().toLowerCase() === login || account.email.toLowerCase() === technicalEmail)) {
        throw new UserAuthorizationError("Cette identité existe déjà : utiliser le parcours de modification autorisé.", 409)
      }
      const future: ProfileRecord = { id: "new-user", email: input.email ?? "", contact_email: input.contact_email ?? null,
        nom: input.nom ?? null, prenom: input.prenom ?? null, telephone: input.telephone ?? null, fonction: input.fonction ?? null,
        role: input.role ?? "agent", custom_role_id: input.custom_role_id ?? null, agent_id: input.agent_id ?? null,
        structure_id: input.structure_id ?? null, site_id: input.site_id ?? null, service_id: input.service_id ?? null,
        actif: input.actif ?? true, avatar_url: null, derniere_connexion: null, created_at: "", updated_at: "" }
      await preflight(admin, null, future, "create", input.additional_site_ids ?? [])
      await recheckActor(request, admin)
      const user = await AdminUserService.create(input, metadataClient(admin), () => recheckActor(request, admin))
      try { await SecurityAuditService.log({ actorId: admin.id, targetUserId: user.id, action: "USER_CREATED", description: "Création d'un compte utilisateur." }) }
      catch { console.error("Création effectuée, journalisation indisponible.") }
      return NextResponse.json({ ok: true, data: user }, { status: 201 })
    } catch (error) { return handleControllerError(error) }
  },
  async update(request: NextRequest) {
    try {
      const admin = await requireAdmin(request)
      const input = UserValidator.validateUpdate(await request.json())
      const current = await target(input.id)
      const future: ProfileRecord = { ...current, ...input, email: input.email ?? current.email }
      const nextSites = future.role === "responsable_site" ? (input.additional_site_ids ?? extraSites(current)) : []
      await preflight(admin, current, future, "update", nextSites)
      // A form may resend unchanged authorization fields. Do not replay them,
      // especially old additional sites after another administrator revoked a link.
      const sameValue = (a: unknown, b: unknown) => (a == null && b == null) || String(a) === String(b)
      const siteSignature = (ids: readonly (string | number)[]) => [...new Set(ids.map(String))].sort().join(",")
      const rebuildLinks = (input.role !== undefined && !sameValue(input.role, current.role)) ||
        (input.site_id !== undefined && !sameValue(input.site_id, current.site_id)) ||
        siteSignature(nextSites) !== siteSignature(extraSites(current))
      if (rebuildLinks) {
        input.additional_site_ids = nextSites
        input.role = future.role
        input.site_id = future.site_id
      } else {
        delete input.additional_site_ids
        for (const key of authorizationFields) {
          if (sameValue(input[key], current[key])) delete input[key]
        }
      }
      await recheckActor(request, admin)
      return NextResponse.json({ ok: true, data: await AdminUserService.update(input, current) })
    } catch (error) { return handleControllerError(error) }
  },
  async remove(request: NextRequest) {
    try {
      const admin = await requireAdmin(request)
      const id = getId(await request.json())
      const current = await target(id)
      await preflight(admin, current, current, "delete")
      await recheckActor(request, admin)
      return NextResponse.json({ ok: true, data: await AdminUserService.delete(id, current) })
    } catch (error) { return handleControllerError(error) }
  },
  async revokeSessions(request: NextRequest) {
    try {
      const admin = await requireAdmin(request)
      const id = getId(await request.json())
      const current = await target(id)
      await preflight(admin, current, current, "sessions")
      await recheckActor(request, admin)
      const data = await AdminUserService.revokeSessions(id)
      await SecurityAuditService.log({ actorId: admin.id, targetUserId: id, action: "SESSIONS_REVOKED", description: "Révocation administrative des sessions." })
      return NextResponse.json({ ok: true, data })
    } catch (error) { return handleControllerError(error) }
  },
  async setActiveStatus(request: NextRequest) {
    try {
      const admin = await requireAdmin(request)
      const body = await request.json()
      const id = getId(body)
      if (typeof body.actif !== "boolean") return jsonError("Statut actif obligatoire.", 400)
      const current = await target(id)
      await preflight(admin, current, { ...current, actif: body.actif }, "status")
      await recheckActor(request, admin)
      return NextResponse.json({ ok: true, data: await AdminUserService.setActiveStatus(id, body.actif, current) })
    } catch (error) { return handleControllerError(error) }
  },
}
export default UserController
