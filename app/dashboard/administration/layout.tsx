import type { ReactNode } from "react"
import { createClient } from "@/lib/supabase/server"
import { resolveRequestPermissions } from "@/lib/security/resolvePermissions"

export default async function AdministrationLayout({ children }: { children: ReactNode }) {
  let resolved
  try { resolved = await resolveRequestPermissions(await createClient()) }
  catch (error) {
    return <div role="alert">{error instanceof Error ? error.message : "Autorisations non vérifiables."}</div>
  }
    if (!resolved.user.active || resolved.customRole) {
      return <div role="alert">Accès refusé : les permissions et périmètres des parcours administratifs personnalisés ne sont pas encore définis.</div>
    }
    return <>{children}</>
}
