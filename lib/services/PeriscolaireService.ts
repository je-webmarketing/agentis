import type { SupabaseClient } from "@supabase/supabase-js"
import { supabase } from "@/lib/supabase"
import PeriscolaireStorage, { type PeriscolaireActivityStatus } from "@/lib/storage/PeriscolaireStorage"
export type { PeriscolaireActivityStatus } from "@/lib/storage/PeriscolaireStorage"
export type PeriscolaireActivity = {
  id: string
  version: number
  can_edit: boolean
  can_delete: boolean
  nom: string
  date: string
  heure_depart: string | null
  heure_retour: string | null
  site_id: string | null
  responsable_agent_id: string | null
  lieu: string | null
  transport: string | null
  nombre_enfants: number
  ratio_enfants_par_accompagnant: number
  accompagnants_requis: number
  statut: PeriscolaireActivityStatus
  commentaire: string | null
  created_at: string
  updated_at: string
  site: {
    id: string
    nom: string | null
  } | null
  responsable: {
    id: string
    nom: string | null
  } | null
  accompagnants: Array<{
    id: string
    agent_id: string
    role: string
    commentaire: string | null
    created_at: string
    agent: {
      id: string
      nom: string | null
    } | null
  }>
}

export type CreatePeriscolaireActivityPayload = {
  nom: string
  date: string
  heure_depart?: string | null
  heure_retour?: string | null
  site_id?: string | number | null
  site_name?: string | null
  nombre_enfants: number
  ratio_enfants_par_accompagnant?: number
  accompagnants_requis?: number
  responsable_agent_id?: string | number | null
  responsable_agent_name?: string | null
  transport?: string | null
  lieu?: string | null
  statut?: PeriscolaireActivityStatus
  commentaire?: string | null
}

export type UpdatePeriscolaireActivityPayload =
  Partial<CreatePeriscolaireActivityPayload>

export type PeriscolaireActivitySummary = {
  total: number
  conformes: number
  incompletes: number
  enfants: number
  accompagnantsRequis: number
  accompagnantsAffectes: number
  accompagnantsManquants: number
  activitesDuJour: number
  sortiesExterieures: number
  tauxCouverture: number
}


export type PeriscolaireSnapshot = {
  activities: PeriscolaireActivity[]
  agents: Array<{id: string; nom: string | null}>
  sites: Array<{id: string; nom: string | null}>
  can_create: boolean
}
function object(value: unknown): value is Record<string, unknown> { return typeof value === "object" && value !== null && !Array.isArray(value) }
function activity(value: unknown): value is PeriscolaireActivity {
  return object(value) && typeof value.id === "string" && typeof value.nom === "string" && typeof value.date === "string" &&
    Number.isSafeInteger(value.version) && Number(value.version)>0 && typeof value.can_edit === "boolean" && typeof value.can_delete === "boolean" &&
    Array.isArray(value.accompagnants) && value.accompagnants.every(c=>object(c) && typeof c.agent_id === "string" && c.commentaire === null)
}
function options(value: unknown): value is Array<{id: string;nom: string|null}> {
 return Array.isArray(value) && value.every(v=>object(v) && typeof v.id === "string" && (v.nom === null || typeof v.nom === "string"))
}
async function rpc(client: SupabaseClient, name: string, args?: Record<string, unknown>, expectedActor?: string) {
 const {data:{user},error:authError}=await client.auth.getUser()
 if(authError || !user || (expectedActor && expectedActor!==user.id))throw new Error("Authentification requise pour le périscolaire.")
 const session = client === supabase && typeof window !== "undefined" && client.auth.getSession
   ? await client.auth.getSession() : null
 if(session?.error)throw new Error("Session périscolaire non vérifiable.")
 const token = session?.data.session?.access_token
 if(token){const verified=await client.auth.getUser(token);if(verified.error||verified.data.user?.id!==user.id)throw new Error("La session a changé ; opération refusée.")}
 const call = client.rpc(name,args)
 const {data,error}=await (token ? call.setHeader("Authorization",`Bearer ${token}`) : call)
 if(error){
  if(["55P03","40P01","40001"].includes(error.code))throw new Error("Une opération concurrente est en cours. Rechargez les données avant de réessayer.")
  throw new Error(error.message || "Enregistrement périscolaire refusé.")
 }
 const after=await client.auth.getUser()
 if(after.error || after.data.user?.id!==user.id)throw new Error("La session a changé ; rechargez le périscolaire.")
 if(!object(data) || data.version!==1 || data.complete!==true)throw new Error("Réponse périscolaire incomplète ; aucun succès confirmé.")
 return {data,userId:user.id}
}
async function mutate(action: string,id: string|number|null,payload: Record<string,unknown>,version?: number,requestId?: string,client: SupabaseClient=supabase,expectedActor?: string){
 if(action!=="create" && (!Number.isSafeInteger(version) || Number(version)<1))throw new Error("Version de l’activité manquante : rechargez avant modification.")
 const {data}=await rpc(client,"agentis_periscolaire_mutate_v1",{action,activity_id:id,payload,expected_version:version??null,request_id:requestId??null},expectedActor)
 if(action==="delete") {if(data.deleted!==true)throw new Error("Suppression non confirmée.");return null}
 if(!activity(data.activity))throw new Error("Activité enregistrée non vérifiable ; rechargez avant nouvelle tentative.")
 return data.activity
}
export const PeriscolaireService = {
 calculateRequiredChaperones(children: number,ratio=12){return PeriscolaireStorage.calculateRequiredChaperones(children,ratio)},
 getAssignedChaperones(a: PeriscolaireActivity){return a.accompagnants.length},
 getMissingChaperones(a: PeriscolaireActivity){return Math.max(0,a.accompagnants_requis-a.accompagnants.length)},
 isCompliant(a: PeriscolaireActivity){return a.accompagnants.length>=a.accompagnants_requis},
 async load(client: SupabaseClient=supabase,onDate?: string): Promise<PeriscolaireSnapshot>{
  const {data,userId}=await rpc(client,"agentis_periscolaire_list_v1",onDate ? {on_date:onDate}: {})
  if(data.user_id!==userId || !Array.isArray(data.activities) || !data.activities.every(activity) || !options(data.agents) || !options(data.sites) || typeof data.can_create!=="boolean")throw new Error("Accès périscolaire non vérifiable.")
  return {activities:data.activities,agents:data.agents,sites:data.sites,can_create:data.can_create}
 },
 async list(client: SupabaseClient=supabase){return (await this.load(client)).activities},
 async getById(id: string|number,client: SupabaseClient=supabase){const a=(await this.list(client)).find(x=>x.id===String(id));if(!a)throw new Error("Activité introuvable ou accès refusé.");return a},
 async create(payload: CreatePeriscolaireActivityPayload,requestId=crypto.randomUUID(),client: SupabaseClient=supabase){return mutate("create",null,cleanPayload(payload),undefined,requestId,client)},
 async update(id: string|number,payload: UpdatePeriscolaireActivityPayload,version?: number,client: SupabaseClient=supabase){return mutate("update",id,cleanPayload(payload),version,undefined,client)},
 async delete(id: string|number,version?: number,client: SupabaseClient=supabase){await mutate("delete",id,{},version,undefined,client)},
 async assignChaperone(id: string|number,agentId: string|number,version?: number,client: SupabaseClient=supabase){return mutate("assign",id,{agent_id:String(agentId)},version,undefined,client)},
 async removeChaperone(id: string|number,agentId: string|number,version?: number,client: SupabaseClient=supabase){return mutate("remove",id,{agent_id:String(agentId)},version,undefined,client)},
 // Voluntary recovery only. Never deletes or rewrites the browser's originals.
 // Stable actor-bound keys make interrupted recovery retryable without duplicates.
 async exportData(client: SupabaseClient=supabase){
  const activities=(await this.list(client)).map(a=>({id:a.id,nom:a.nom,date:a.date,heureDepart:a.heure_depart,heureRetour:a.heure_retour,
   siteId:a.site_id,siteName:a.site?.nom??null,responsableAgentId:a.responsable_agent_id,responsableAgentName:a.responsable?.nom??null,
   lieu:a.lieu,transport:a.transport,nombreEnfants:a.nombre_enfants,ratioEnfantsParAccompagnant:a.ratio_enfants_par_accompagnant,
   accompagnantsRequis:a.accompagnants_requis,statut:a.statut,commentaire:a.commentaire,createdAt:a.created_at,updatedAt:a.updated_at,
   accompagnants:a.accompagnants.map(c=>({id:c.id,activityId:a.id,agentId:c.agent_id,agentName:c.agent?.nom??null,role:c.role,commentaire:null,createdAt:c.created_at}))}))
  return {version:1,exportedAt:new Date().toISOString(),activities}
 },
 async recoverLocal(client: SupabaseClient=supabase){
  const raw=window.localStorage.getItem(PeriscolaireStorage.storageKey)
  if(!raw)return {recovered:0}
  return this.importData(raw,false,client)
 },
 async importData(raw: string,replace=false,client: SupabaseClient=supabase){
  if(replace)throw new Error("Le remplacement global des données est interdit. Utilisez une récupération contrôlée.")
  const {data:{user},error}=await client.auth.getUser();if(error||!user)throw new Error("Authentification requise.")
  const parsed: unknown=JSON.parse(raw)
  const source: unknown=object(parsed)&&parsed.version===1 ? parsed.activities : parsed
  if(!Array.isArray(source))throw new Error("Sauvegarde locale invalide, laissée intacte.")
  const ids=new Set<string>();let recovered=0
  for(const row of source){
   if(!object(row)||typeof row.id!=="string"||!row.id||ids.has(row.id)||typeof row.nom!=="string"||typeof row.date!=="string"||!row.siteId||!Array.isArray(row.accompagnants))throw new Error(`Récupération interrompue après ${recovered} activité(s) : données locales incomplètes ou sans site. Originaux conservés.`)
   ids.add(row.id)
   const bytes=new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode("agentis-periscolaire-v1:"+user.id+":"+row.id)))
   const hex=Array.from(bytes.slice(0,16),b=>b.toString(16).padStart(2,"0")).join("")
   const key=`${hex.slice(0,8)}-${hex.slice(8,12)}-4${hex.slice(13,16)}-8${hex.slice(17,20)}-${hex.slice(20,32)}`
   const payload={nom:row.nom,date:row.date,site_id:row.siteId,heure_depart:row.heureDepart??null,heure_retour:row.heureRetour??null,
    responsable_agent_id:row.responsableAgentId??null,lieu:row.lieu??null,transport:row.transport??null,nombre_enfants:row.nombreEnfants,
    ratio_enfants_par_accompagnant:row.ratioEnfantsParAccompagnant,statut:row.statut,commentaire:row.commentaire??null,
    accompagnants:row.accompagnants.map(c=>{if(!object(c)||!c.agentId)throw new Error("Accompagnant local invalide.");return {agent_id:String(c.agentId),role:c.role??"Accompagnant",commentaire:c.commentaire??null}})}
   try{await mutate("create",null,payload,undefined,key,client,user.id);recovered++}catch(e){throw new Error(`Récupération interrompue après ${recovered} activité(s). Originaux conservés ; la reprise utilise les mêmes identifiants. ${e instanceof Error?e.message:"Échec"}`)}
  }
  return {recovered}
 },
  getSummary(
    activities: PeriscolaireActivity[]
  ): PeriscolaireActivitySummary {
    const summary = activities.reduce(
      (accumulator, activity) => {
        const assigned =
          this.getAssignedChaperones(activity)

        const missing = Math.max(
          0,
          activity.accompagnants_requis -
            assigned
        )

        accumulator.total += 1
        accumulator.enfants +=
          activity.nombre_enfants
        accumulator.accompagnantsRequis +=
          activity.accompagnants_requis
        accumulator.accompagnantsAffectes +=
          assigned
        accumulator.accompagnantsManquants +=
          missing

        if (missing === 0) {
          accumulator.conformes += 1
        } else {
          accumulator.incompletes += 1
        }

        if (
          activity.date ===
          new Date()
            .toISOString()
            .slice(0, 10)
        ) {
          accumulator.activitesDuJour += 1
        }

        if (
          Boolean(activity.lieu) ||
          Boolean(activity.transport)
        ) {
          accumulator.sortiesExterieures += 1
        }

        return accumulator
      },
      {
        total: 0,
        conformes: 0,
        incompletes: 0,
        enfants: 0,
        accompagnantsRequis: 0,
        accompagnantsAffectes: 0,
        accompagnantsManquants: 0,
        activitesDuJour: 0,
        sortiesExterieures: 0,
        tauxCouverture: 0,
      }
    )

    summary.tauxCouverture =
      summary.accompagnantsRequis > 0
        ? Math.min(
            100,
            Math.round(
              (summary.accompagnantsAffectes /
                summary.accompagnantsRequis) *
                100
            )
          )
        : 100

    return summary
  },

}
function cleanPayload(payload: UpdatePeriscolaireActivityPayload): Record<string,unknown>{
 const result: Record<string,unknown>={...payload}
 delete result.site_name;delete result.responsable_agent_name;delete result.accompagnants_requis
 return result
}
export default PeriscolaireService
