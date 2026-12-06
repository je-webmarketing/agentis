import { agentisCore } from "@/lib/core"
import { supabase } from "@/lib/supabase"
export type AbsencePayload = { agent_id:number;type:string;date_debut:string;date_fin:string;statut_validation:string;commentaire?:string|null;heure_debut?:string|null;heure_fin?:string|null }
export type AbsenceSyncResult={releasedCount:number;restoredCount:number;preservedCount:number;operationId:number}
export type AbsenceRow=AbsencePayload&{id:number;sync?:AbsenceSyncResult}
const select="id,agent_id,type,date_debut,date_fin,statut_validation,commentaire,heure_debut,heure_fin"
async function mutate(action:"create"|"update"|"delete",id:string|number|null,payload:Partial<AbsencePayload>,loadedExpected?:Record<string,unknown>){
 let expected:unknown=null
 let beforeStatus:string|null=null
 if(action!=="create"&&loadedExpected){
  expected=loadedExpected
  beforeStatus=typeof loadedExpected.statut_validation==="string"?loadedExpected.statut_validation:null
 } else if(action!=="create"){
  const {data,error}=await supabase.from("absences").select(select).eq("id",id).single()
  if(error||!data)throw new Error("Absence inaccessible avec vos droits.")
  expected=data
  beforeStatus=data.statut_validation
 }
 const {data,error}=await supabase.rpc("agentis_mutate_absence_v1",{p_action:action,p_id:id,p_payload:payload,p_expected:expected})
 if(error||!data?.absence||!Number.isSafeInteger(data.absence.id)||!data.sync||data.sync.version!==1||data.sync.complete!==true||!Number.isSafeInteger(data.sync.operationId)||String(data.absence.id)!==String(id??data.absence.id))throw new Error(error?.message??"Opération d’absence non confirmée.")
 // Telemetry is not the transaction or the audit. Never include confidential notes.
 const events: Array<"ABSENCE_CREATED"|"ABSENCE_UPDATED"|"ABSENCE_VALIDATED"|"ABSENCE_REFUSED">=[action==="create"?"ABSENCE_CREATED":"ABSENCE_UPDATED"]
 if(action!=="delete"&&beforeStatus!==data.absence.statut_validation){
  if(data.absence.statut_validation==="Validée")events.push("ABSENCE_VALIDATED")
  if(data.absence.statut_validation==="Refusée")events.push("ABSENCE_REFUSED")
 }
 try{for(const name of events)await agentisCore.emit({name,module:"absences",entityType:"absence",entityId:String(data.absence.id),payload:{absenceId:data.absence.id,status:data.absence.statut_validation,operation:action}})}catch{console.warn("Notifications indisponibles ; opération d’absence enregistrée.")}

 return {...data.absence,sync:data.sync} as AbsenceRow
}
const AbsenceService={
 createAbsence(payload:AbsencePayload){return mutate("create",null,payload)},
 updateAbsence(id:string|number,updates:Partial<AbsencePayload>,expected?:Record<string,unknown>){return mutate("update",id,updates,expected)},
 deleteAbsence(id:string|number,expected?:Record<string,unknown>){return mutate("delete",id,{},expected)},
 cancelAbsence(id:string|number){return mutate("update",id,{statut_validation:"Annulée"})},
 async resyncAbsence(id:string|number):Promise<AbsenceSyncResult>{
  const {data,error}=await supabase.rpc("agentis_mutate_absence_v1",{p_action:"resync",p_id:id,p_payload:{},p_expected:null})
  if(error||!data?.sync||data.sync.version!==1||data.sync.complete!==true)throw new Error(error?.message??"Synchronisation non confirmée.")
  return data.sync as AbsenceSyncResult
 },
}
export default AbsenceService
