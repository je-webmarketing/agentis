import type { SupabaseClient } from "@supabase/supabase-js"

type Location = { bucket: string; path: string }
export async function deleteDocumentAndFile(client: SupabaseClient, id: number, location: Location | null): Promise<{ complete: boolean; message?: string }> {
  const { error } = await client.from("agent_documents").delete().eq("id", id).select("id").single()
  if (error) throw new Error(error.message)
  if (!location) return { complete: true }
  const { data, error: fileError } = await client.storage.from(location.bucket).remove([location.path])
  if (fileError || !data?.some(file => file.name === location.path)) {
    return { complete: false, message: "La référence du document a été supprimée, mais la suppression du fichier n’est pas confirmée. Une reprise administrative est nécessaire." }
  }
  return { complete: true }
}
