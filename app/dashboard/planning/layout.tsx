import type { ReactNode } from "react"
import { createClient } from "@/lib/supabase/server"
import { resolveEffectivePermissionsContext } from "@/lib/security/effectivePermissionsRpc"
import { PermissionService } from "@/lib/security/PermissionService"

export default async function PlanningLayout({ children }: { children: ReactNode }) {
  let resolved
  try { resolved = await resolveEffectivePermissionsContext(await createClient()) }
  catch (error) {
    return <div role="alert">{error instanceof Error ? error.message : "Autorisations non vérifiables."}</div>
  }
    if (!PermissionService.has(resolved.user, "planning.view")) return <div role="alert">Accès refusé : permission planning.view requise.</div>
    return <>{children}</>
}
