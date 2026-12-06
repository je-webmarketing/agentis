"use client"
import { useState } from "react"
import { useRouter } from "next/navigation"
import AbsenceService from "@/lib/services/AbsenceService"

type Props={id:number;statut:string;canEdit:boolean;canDelete?:boolean;snapshot?:Record<string,unknown>;onChanged?:()=>Promise<void>}
export default function AbsenceActions({id,statut,canEdit,canDelete=false,snapshot,onChanged}:Props){
 const router=useRouter()
 const [busy,setBusy]=useState(false)
 async function act(operation:"validate"|"refuse"|"cancel"|"delete"|"resync"){
  if(busy||((operation==="delete")?!canDelete:!canEdit))return
  setBusy(true)
  try{
   const result=operation==="resync"?await AbsenceService.resyncAbsence(id):
    (operation==="delete"?await AbsenceService.deleteAbsence(id,snapshot):await AbsenceService.updateAbsence(id,{statut_validation:operation==="validate"?"Validée":operation==="refuse"?"Refusée":"Annulée"},snapshot)).sync
   if(result?.preservedCount)alert(`${result.preservedCount} ligne(s) conservée(s) : remplacement, modification manuelle, origine non vérifiable ou conflit.`)
   await onChanged?.()
   router.refresh()
  }catch(error){alert(error instanceof Error?error.message:"Opération refusée")}
  finally{setBusy(false)}
 }
 return <div className="flex flex-wrap gap-2 text-sm">
  {!canEdit&&<span>Lecture seule</span>}
  {canEdit&&statut==="En attente"&&<><button disabled={busy} onClick={()=>void act("validate")} className="text-emerald-700">Valider</button><button disabled={busy} onClick={()=>void act("refuse")} className="text-red-700">Refuser</button></>}
  {canEdit&&statut==="Validée"&&<button disabled={busy} onClick={()=>void act("cancel")} className="text-red-700 underline">Annuler l’absence</button>}
  {canEdit&&(statut==="Annulée"||statut==="Refusée")&&<button disabled={busy} onClick={()=>void act("resync")} className="underline">Revérifier le planning</button>}
  {canDelete&&<button disabled={busy} onClick={()=>void act("delete")} className="text-red-700">Supprimer</button>}
 </div>
}
