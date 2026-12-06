import { supabase } from "@/lib/supabase"
import type { SupabaseClient } from "@supabase/supabase-js"

type AvailabilityContext = { client: SupabaseClient; requireCompleteVisibility: true }
export type AvailabilityWindow = { start?: string | null; end?: string | null; siteId?: string | number | null; serviceId?: string | number | null }
export type AvailabilityResult = { available: boolean; reason: string | null; absenceId: string | number | null; indeterminate?: boolean }
export type ReleasedAssignment = { id: string | number; date: string; site_id: string | number | null; service: string | null; heure_debut: string | null; heure_fin: string | null }
export type AbsenceProcessingResult = { absenceId: string | number; agentId: string | number; startDate: string; endDate: string; releasedCount: number; releasedAssignments: ReleasedAssignment[]; restoredCount?: number; preservedCount?: number }

function validateIsoDate(date: string, label: string) {
 if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(Date.parse(`${date}T12:00:00Z`)) || new Date(`${date}T12:00:00Z`).toISOString().slice(0,10)!==date) throw new Error(`${label} est invalide.`)
}
export const AvailabilityEngine = {
 async checkAgentAvailability(agentId: string | number,date: string,excludeAbsenceId?: string | number,context?: AvailabilityContext,window?: AvailabilityWindow): Promise<AvailabilityResult> {
  validateIsoDate(date,"La date d’affectation")
  const client=context?.client??supabase
  // A request-scoped Bearer client has no persisted GoTrue session. Its RPC
  // identity is verified by PostgREST/auth.uid(); browser callers also bind it
  // to their current Auth identity. Never mutate a shared client's session.
  const identity=context?null:await client.auth.getUser()
  if(identity&&(identity.error||!identity.data.user))throw new Error("Session de disponibilité invalide.")
  const {data,error}=await client.rpc("agentis_check_agent_availability_v1",{
   p_agent:agentId,p_date:date,p_start:window?.start??null,p_end:window?.end??null,
   p_site:window?.siteId??null,p_service:window?.serviceId??null,p_exclude:excludeAbsenceId??null,
  })
  if(error)throw new Error("Impossible de vérifier la disponibilité avec vos droits actuels.")
  if(!data||data.version!==1||data.complete!==true||(typeof data.user_id!=="string"||!data.user_id||(identity&&data.user_id!==identity.data.user?.id))||String(data.agent_id)!==String(agentId)||data.date!==date||typeof data.available!=="boolean"){
   return {available:false,indeterminate:true,absenceId:null,reason:"Visibilité complète des absences non confirmée."}
  }
  return {available:data.available,absenceId:null,reason:data.available?null:"Une absence validée couvre le créneau concerné."}
 },
 async ensureAvailable(agentId:string|number,date:string,excludeAbsenceId?:string|number,context?:AvailabilityContext,window?:AvailabilityWindow){
  const result=await this.checkAgentAvailability(agentId,date,excludeAbsenceId,context,window)
  if(result.indeterminate)throw new Error(result.reason??"Disponibilité non vérifiable.")
  if(!result.available)throw new Error(`Affectation impossible : l’agent possède une absence validée couvrant le ${date}.`)
  return true
 },
 async processValidatedAbsence(absenceId:string|number):Promise<AbsenceProcessingResult>{
  const {data,error}=await supabase.rpc("agentis_mutate_absence_v1",{p_action:"resync",p_id:absenceId,p_payload:{},p_expected:null})
  if(error||!data?.sync||data.sync.version!==1||data.sync.complete!==true)throw new Error(error?.message??"Synchronisation serveur non confirmée.")
  return data.sync as AbsenceProcessingResult
 },
 async releaseAssignmentsForAbsence(agentId:string|number,startDate:string,endDate:string):Promise<ReleasedAssignment[]>{
  validateIsoDate(startDate,"La date de début");validateIsoDate(endDate,"La date de fin")
  if(endDate<startDate)throw new Error("La date de fin est antérieure à la date de début.")
  const {data,error}=await supabase.rpc("agentis_resync_absence_range_v1",{p_agent:agentId,p_start:startDate,p_end:endDate})
  if(error||!Array.isArray(data))throw new Error(error?.message??"Synchronisation serveur non confirmée.")
  return data as ReleasedAssignment[]
 },
}
export default AvailabilityEngine
