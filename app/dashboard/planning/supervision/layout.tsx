import type { ReactNode } from "react"
import { createClient } from "@/lib/supabase/server"
import { resolveEffectivePermissionsContext } from "@/lib/security/effectivePermissionsRpc"

// Preserve the prior restriction around the independently modified page.
export default async function SupervisionAccess({children}:{children:ReactNode}) {
  let access
  try { access = await resolveEffectivePermissionsContext(await createClient()) }
  catch { return <main role="alert">Autorisations de supervision non vérifiables.</main> }
  if (access.hasCustomRole) return <main role="alert">Accès refusé : les périmètres personnalisés de la supervision restent à valider.</main>
  return <>{children}</>
}
