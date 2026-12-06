import type { ReactNode } from "react"
import { createClient } from "@/lib/supabase/server"
import { resolveRequestPermissions } from "@/lib/security/resolvePermissions"

export default async function PermissionConfigurationGate({ children }: { children: ReactNode }) {
  let resolved
  try { resolved = await resolveRequestPermissions(await createClient()) }
  catch (error) { return <div role="alert">{error instanceof Error ? error.message : "Autorisation non vérifiable."}</div> }
  if (!resolved.user.active || resolved.customRole || resolved.user.role !== "super_admin" || resolved.user.scope.type !== "global") {
    return <div role="alert">Configuration des rôles et permissions réservée au super administrateur standard actif.</div>
  }
  return <>{children}</>
}
