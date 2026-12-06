import Link from "next/link"
import { createClient } from "@/lib/supabase/server"
import { requireReportAccess, ReportAccessError } from "@/lib/security/requireReportAccess"
import PlanningReportClient from "@/components/agentis/reports/PlanningReportClient"

export const dynamic = "force-dynamic"
export const revalidate = 0

export default async function RapportPlanningPage({
  searchParams,
}: {
  searchParams?: Promise<{
    date?: string
  }>
}) {
  const supabase = await createClient()
  let access: Awaited<ReturnType<typeof requireReportAccess>>
  try {
    access = await requireReportAccess(supabase, "planning")
  } catch (error) {
    return <main role="alert">{error instanceof ReportAccessError ? error.message : "Impossible de vérifier l’accès au rapport."}</main>
  }
  const params = await searchParams
  const selectedDate =
    params?.date ||
    new Date().toISOString().slice(0, 10)

  let planningQuery = supabase.from("planning_journalier").select(`
    *, agent:agent_id (id, nom), site:site_id (id, nom)
  `).eq("date", selectedDate).order("heure_debut")
  let sitesQuery = supabase.from("sites").select("id, nom").order("nom")
  if (access.siteIds) {
    planningQuery = planningQuery.in("site_id", access.siteIds)
    sitesQuery = sitesQuery.in("id", access.siteIds)
  }
  const [{ data: planning, error: planningError }, { data: sites, error: sitesError }] =
    await Promise.all([planningQuery, sitesQuery])
  if (planningError || sitesError) return <main role="alert">Impossible de charger le rapport avec vos droits actuels.</main>
  if (!planning?.length) return <main role="status">Aucune affectation visible pour cette date et vos droits. Cela ne confirme pas l’absence de données en base.</main>

  return (
    <main className="min-h-screen bg-[#020817] p-8 text-slate-100">
      <div className="mx-auto w-full max-w-[1800px] space-y-6">

        <Link
          href="/dashboard/rapports"
          className="inline-flex rounded-xl border border-slate-700 bg-[#111827] px-4 py-2 text-sm text-slate-300 transition hover:border-yellow-500/50 hover:text-yellow-300"
        >
          ← Retour aux rapports
        </Link>

        <PlanningReportClient
          initialRows={(planning || []) as any}
          sites={(sites || []) as any}
          selectedDate={selectedDate}
        />

      </div>
    </main>
  )
}