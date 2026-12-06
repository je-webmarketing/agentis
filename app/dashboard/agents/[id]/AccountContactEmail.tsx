"use client"
import { useEffect, useState } from "react"
import { supabase } from "@/lib/supabase"
import { loadAccountContact } from "@/lib/services/AgentDisplayData"

export default function AccountContactEmail({ agentId }: { agentId: string }) {
  const [result, setResult] = useState<{ id: string; text: string } | null>(null)
  useEffect(() => {
    let current = true
    void loadAccountContact(supabase, agentId).then(text => {
      if (current) setResult({ id: agentId, text })
    })
    return () => { current = false }
  }, [agentId])
  return <div className="rounded-2xl border border-slate-200 bg-white p-6">
    <p className="text-sm text-slate-500">Email de contact du compte</p>
    <p role="status" className="mt-1 text-slate-900">{result?.id === agentId ? result.text : "Chargement de l’email de contact…"}</p>
  </div>
}
