import Link from "next/link"
import { createClient } from "@/lib/supabase/server"
import { requireSitePermission, scopeSites } from "@/lib/security/siteAccess"
import PlanningRequirementsEditor from "@/components/agentis/planning/PlanningRequirementsEditor"
import type { PlanningRequirementRow } from "@/lib/services/PlanningRequirementsService"

export const dynamic = "force-dynamic"
export const revalidate = 0

type SiteRow = {
  id: string | number
  nom: string
}

async function PlanningRequirementsPage() {
  const supabase = await createClient()
  const access = await requireSitePermission(supabase, "planning.view")
  await requireSitePermission(supabase, "planning.edit")
  const { data: sites, error: sitesError } = await scopeSites(
    supabase.from("sites").select("id, nom").order("nom", { ascending: true }), access)
  if (sitesError || !sites) throw new Error("Impossible de charger les sites autorisés.")
  // Do not call the shared browser singleton from this server page.
  const { data: rows, error: requirementsError } = await supabase.from("planning_requirements")
    .select("id, site_id, slot_key, role_key, required_agents, created_at, updated_at")
    .in("site_id", sites.map(site => site.id))
    .order("site_id").order("slot_key").order("role_key")
  if (requirementsError || !rows) throw new Error("Impossible de charger les besoins autorisés.")
  const requirements = rows.map(row => ({ ...row,
    required_agents: Number.isFinite(Number(row.required_agents)) ? Math.max(0, Math.trunc(Number(row.required_agents))) : 0,
  })) as PlanningRequirementRow[]


  return (
    <main className="min-h-screen bg-slate-100 px-6 py-8 text-slate-900">
      <div className="mx-auto w-full max-w-[1500px] space-y-6">
        <Link
          href="/dashboard/planning"
          className="inline-flex rounded-xl border border-slate-300 bg-white px-4 py-2.5 text-sm font-medium text-slate-700 shadow-sm transition hover:border-amber-400 hover:text-amber-700"
        >
          ← Retour au planning
        </Link>

        <section className="rounded-3xl border border-slate-200 bg-white p-8 shadow-sm">
          <p className="text-xs font-bold uppercase tracking-[0.18em] text-amber-600">
            AGENTIS
          </p>

          <h1 className="mt-2 text-3xl font-bold text-slate-950">
            Besoins d’effectif par site
          </h1>

          <p className="mt-3 max-w-3xl text-slate-600">
            Définissez le nombre d’agents attendus pour chaque créneau.
            Ces valeurs alimentent automatiquement les manquants, les alertes
            et le taux de couverture du planning.
          </p>
        </section>

        <PlanningRequirementsEditor
          sites={(sites || []) as SiteRow[]}
          initialRequirements={requirements}
        />
      </div>
    </main>
  )
}

export default async function Page(...args: Parameters<typeof PlanningRequirementsPage>) {
  try {
    return await PlanningRequirementsPage(...args)
  } catch (error) {
    return <div role="alert" className="p-8 text-red-600">{error instanceof Error ? error.message : "Accès ou chargement impossible."}</div>
  }
}
