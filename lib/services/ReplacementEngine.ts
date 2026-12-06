import { confirmPlanningAudit } from "@/lib/security/confirmPlanningAudit"
import { supabase } from "@/lib/supabase"
import { agentisCore } from "@/lib/core"
import AvailabilityEngine from "@/lib/services/AvailabilityEngine"
import {
  mapPosteToRequirementRole,
} from "@/lib/planning/roleMapping"

import type {
  PlanningRequirementRoleKey,
} from "@/lib/services/PlanningRequirementsService"

export type ReplacementCandidate = {
  agentId: number
  agentName: string
  score: number
  available: boolean
  reasons: string[]
  warnings: string[]
  sameSite: boolean
  sameService: boolean
  samePoste: boolean
  hasValidMedicalVisit: boolean
  activeContract: boolean
  planningConflict: boolean
  absenceConflict: boolean
}

export type ReplacementContext = {
  vacancyId: string | number
  date: string
  siteId: string | number
  service: string | null
  serviceId: string | number | null
  start: string | null
  end: string | null
}

type VacancyRow = {
  id: string | number
  date: string
  agent_id: string | number | null
  site_id: string | number
  service: string | null
  service_id?: string | number | null
  heure_debut: string | null
  heure_fin: string | null
  statut: string | null
  est_poste_vacant?: boolean | null
}

type AgentRow = {
  id: number
  nom: string | null
  poste: { id: number; nom: string | null } | null
}

type ReplacementFact = {
  agentId: number
  sameSite: boolean
  sameService: boolean
  isPolyvalent: boolean
  planningConflict: boolean
  absenceConflict: boolean
  hasValidMedicalVisit: boolean
  activeContract: boolean
  hasFormation: boolean
  hasHabilitation: boolean
  hasCompetence: boolean
}

type CandidateData = { agents: AgentRow[]; facts: ReplacementFact[] }

export const ReplacementEngine = {
  async getCandidates(
  vacancyId: string | number,
  requiredRole?: PlanningRequirementRoleKey | null
): Promise<ReplacementCandidate[]> {
    const vacancy = await loadVacancy(vacancyId)

    if (!vacancy.est_poste_vacant && vacancy.agent_id !== null) {
      throw new Error(
        "Cette affectation n’est pas identifiée comme un poste vacant."
      )
    }

    const context: ReplacementContext = {
      vacancyId: vacancy.id,
      date: vacancy.date,
      siteId: vacancy.site_id,
      service: vacancy.service,
      serviceId: vacancy.service_id ?? null,
      start: vacancy.heure_debut,
      end: vacancy.heure_fin,
    }

    const data = await loadCandidateData(context)

    return data.agents
      .map((agent) =>
        buildCandidate(
  agent,
  data,
  requiredRole
)
      )
      .filter((candidate) => candidate.available)
      .sort((a, b) => {
        if (b.score !== a.score) {
          return b.score - a.score
        }

        return a.agentName.localeCompare(
          b.agentName,
          "fr"
        )
      })
  },

 async getBestCandidates(
  vacancyId: string | number,
  limit = 5,
  requiredRole?: PlanningRequirementRoleKey | null
): Promise<ReplacementCandidate[]> {
  const candidates = await this.getCandidates(
    vacancyId,
    requiredRole
  )

  return candidates.slice(
    0,
    Math.max(1, limit)
  )
},

async assignCandidate(params: {
    vacancyId: string | number
    agentId: string | number
    commentaire?: string | null
  }) {
    const vacancy = await loadVacancy(
      params.vacancyId
    )

    await AvailabilityEngine.ensureAvailable(params.agentId, vacancy.date, undefined, undefined, {start:vacancy.heure_debut,end:vacancy.heure_fin,siteId:vacancy.site_id,serviceId:vacancy.service_id})

    const candidates = await this.getCandidates(
      params.vacancyId
    )

    const selectedCandidate = candidates.find(
      (candidate) =>
        String(candidate.agentId) ===
        String(params.agentId)
    )

    if (!selectedCandidate) {
      throw new Error(
        "Cet agent n’est pas disponible pour ce remplacement."
      )
    }

    let mutation = supabase
      .from("planning_journalier")
      .update({
        agent_id: Number(params.agentId),
        statut: "Remplacé",
        est_poste_vacant: false,
        commentaire:
          params.commentaire?.trim() ||
          `Remplacement proposé par AGENTIS — score ${selectedCandidate.score}%`,
      })
      .eq("id", params.vacancyId)
      .eq("date", vacancy.date)
      .eq("site_id", vacancy.site_id)
      .eq("est_poste_vacant", true)
      .is("agent_id", null)
    for (const column of ["service_id", "heure_debut", "heure_fin"] as const) {
      const value = vacancy[column]
      mutation = value == null ? mutation.is(column, null) : mutation.eq(column, value)
    }
    const { data, error } = await mutation.select("*").single()

    if (error) {
      throw new Error("Remplacement non confirmé : le poste vacant a changé ou n’est plus accessible. Vérifiez son état avant toute nouvelle tentative.")
    }

    if (!data || String(data.id) !== String(params.vacancyId)) {
      throw new Error("Remplacement non confirmé : aucune affectation autorisée n’a été modifiée.")
    }

    await confirmPlanningAudit(supabase, data.id)

    await agentisCore.emit({
  name: "REPLACEMENT_CREATED",
  module: "remplacements",
  entityType: "replacement",
  entityId: String(data.id),
  severity: "success",
  payload: {
    assignment: data,
    candidate: selectedCandidate,
  },
})

    return data
  },
}

export default ReplacementEngine

async function loadVacancy(
  vacancyId: string | number
): Promise<VacancyRow> {
  const { data, error } = await supabase
    .from("planning_journalier")
    .select(`
      id,
      date,
      agent_id,
      site_id,
      service,
      service_id,
      heure_debut,
      heure_fin,
      statut,
      est_poste_vacant
    `)
    .eq("id", vacancyId)
    .single()

  if (error) {
    throw error
  }

  return data as VacancyRow
}

async function loadCandidateData(context: ReplacementContext): Promise<CandidateData> {
  const { data: identity, error: identityError } = await supabase.auth.getUser()
  if (identityError || !identity.user) throw new Error("Session de remplacement invalide.")
  const { data: snapshot, error } = await supabase.rpc("agentis_replacement_facts_v1", {
    vacancy_id: context.vacancyId,
  })
  if (error) throw new Error(`Visibilité complète du remplacement non vérifiable : ${error.message}`)
  // Validate the explicit completeness contract; a filtered empty table cannot
  // prove that an absence, collision or personnel constraint does not exist.
  if (!snapshot || snapshot.version !== 1 || snapshot.complete !== true ||
      snapshot.user_id !== identity.user.id || String(snapshot.vacancy_id) !== String(context.vacancyId) ||
      snapshot.date !== context.date || !Array.isArray(snapshot.facts)) {
    throw new Error("Contexte complet de remplacement non confirmé.")
  }
  const facts: ReplacementFact[] = []
  const seen = new Set<number>()
  for (const fact of snapshot.facts as unknown[]) {
    if (!fact || typeof fact !== "object" || !("agentId" in fact) ||
        typeof fact.agentId !== "number" || !Number.isSafeInteger(fact.agentId) || seen.has(fact.agentId)) {
      throw new Error("Candidats de remplacement non vérifiables.")
    }
    for (const key of ["sameSite", "sameService", "isPolyvalent", "planningConflict", "absenceConflict", "hasValidMedicalVisit", "activeContract",
      "hasFormation", "hasHabilitation", "hasCompetence"] as const) {
      if (!(key in fact) || typeof fact[key as keyof typeof fact] !== "boolean") {
        throw new Error("Informations de disponibilité incomplètes.")
      }
    }
    facts.push(fact as ReplacementFact)
    seen.add(fact.agentId)
  }
  if (!Array.isArray(snapshot.agents)) throw new Error("Références des candidats incomplètes.")
  const agents: AgentRow[] = []
  for (const value of snapshot.agents as unknown[]) {
    if (!value || typeof value !== "object" || !("id" in value) || typeof value.id !== "number" ||
        !seen.has(value.id) || !("nom" in value) || (value.nom !== null && typeof value.nom !== "string") || !("poste" in value)) {
      throw new Error("Références des candidats incomplètes.")
    }
    const poste = value.poste
    if (poste !== null && (!poste || typeof poste !== "object" || !("id" in poste) ||
        typeof poste.id !== "number" || !("nom" in poste) || (poste.nom !== null && typeof poste.nom !== "string"))) {
      throw new Error("Poste du candidat non vérifiable.")
    }
    agents.push(value as AgentRow)
  }
  if (agents.length !== facts.length || new Set(agents.map(agent => agent.id)).size !== facts.length) {
    throw new Error("Références des candidats incomplètes avec vos droits actuels.")
  }
  return { agents, facts }
}

function buildCandidate(
  agent: AgentRow,
  data: CandidateData,
  requiredRole?: PlanningRequirementRoleKey | null
): ReplacementCandidate {
  const reasons: string[] = []
  const warnings: string[] = []

  const fact = data.facts.find(row => row.agentId === agent.id)
  if (!fact) throw new Error("Disponibilité du candidat non confirmée.")
  const { planningConflict, absenceConflict } = fact

 const { sameSite, sameService, isPolyvalent } = fact
 const agentPoste = agent.poste

const agentRole =
  mapPosteToRequirementRole(
    agentPoste?.nom
  )

const samePoste =
  requiredRole
    ? agentRole === requiredRole
    : false

const { hasValidMedicalVisit, activeContract, hasFormation, hasHabilitation, hasCompetence } = fact

let score = 45

if (requiredRole) {
  if (samePoste) {
    score += 25
    reasons.push(
      "Poste compatible avec le besoin"
    )
  } else {
    warnings.push(
      "Poste différent du besoin"
    )
  }
}

  if (sameSite) {
  score += 20
  reasons.push("Même site")
} else if (isPolyvalent) {
  score += 10
  reasons.push(
    "Agent polyvalent sans site principal"
  )
} else {
  warnings.push(
    "Autre site principal"
  )
}

  if (sameService) {
    score += 15
    reasons.push("Même service")
  }

  if (hasFormation) {
    score += 5
    reasons.push("Formation enregistrée")
  } else {
    warnings.push("Aucune formation enregistrée")
  }

  if (hasHabilitation) {
    score += 5
    reasons.push("Habilitation enregistrée")
  } else {
    warnings.push("Aucune habilitation enregistrée")
  }

  if (hasCompetence) {
    score += 5
    reasons.push("Compétence enregistrée")
  } else {
    warnings.push("Aucune compétence enregistrée")
  }

  if (hasValidMedicalVisit) {
    score += 5
    reasons.push("Visite médicale valide")
  } else {
    warnings.push("Visite médicale absente ou échue")
  }

  if (activeContract) {
    score += 5
    reasons.push("Contrat actif")
  } else {
    warnings.push("Contrat non confirmé actif")
  }

  if (planningConflict) {
    score -= 50
    warnings.push("Déjà affecté sur ce créneau")
  } else {
    reasons.push("Disponible au planning")
  }

  if (absenceConflict) {
    score -= 50
    warnings.push("Absent ou en congé")
  } else {
    reasons.push("Aucune absence déclarée")
  }

  score = Math.max(
    0,
    Math.min(100, score)
  )

  return {
    agentId: agent.id,
    agentName:
      agent.nom?.trim() ||
      `Agent ${agent.id}`,
    score,
    available:
      !planningConflict &&
      !absenceConflict,
    reasons,
    warnings,
    sameSite,
    sameService,
    samePoste,
    hasValidMedicalVisit,
    activeContract,
    planningConflict,
    absenceConflict,
  }
}
