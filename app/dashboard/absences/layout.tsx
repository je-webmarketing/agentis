import { redirect } from "next/navigation"
import { createClient } from "@/lib/supabase/server"
import { resolveEffectivePermissionsContext } from "@/lib/security/effectivePermissionsRpc"
import { PermissionService } from "@/lib/security/PermissionService"

export const dynamic = "force-dynamic"
export const revalidate = 0

export default async function AbsencesLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  const client = await createClient()
  let user
  try { user = (await resolveEffectivePermissionsContext(client)).user }
  catch (error) { return <div role="alert">{error instanceof Error ? error.message : "Accès non vérifiable."}</div> }
  if (!PermissionService.has(user, "absences.view")) redirect("/dashboard")
  return <>{children}</>
}
