import { NextResponse } from "next/server"
import { createClient } from "@supabase/supabase-js"
import { requireApiRole } from "@/lib/security/requireApiRole"
import { importFailure } from "@/lib/planning/atomicImport"

function requestClient(request: Request) {
  const token = request.headers.get("authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1]
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL
  const publicKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  if (!token || !url || !publicKey) return null
  return createClient(url, publicKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  })
}

export async function GET(request: Request) {
  const denied = await requireApiRole(request, ["super_admin", "admin_rh"])
  if (denied) return denied
  const client = requestClient(request)
  if (!client) return NextResponse.json({ success: false, message: "Configuration ou session indisponible." }, { status: 503 })
  try {
    const { data, error } = await client.rpc("agentis_import_snapshot_v1", { p_date_iso: new URL(request.url).searchParams.get("date") })
    if (error) { const failure = importFailure(error); return NextResponse.json({ success: false, ...failure }, { status: failure.status }) }
    if (!data || typeof data.revision !== "string") throw new Error("Invalid snapshot")
    return NextResponse.json({ success: true, ...data }, { headers: { "Cache-Control": "no-store" } })
  } catch {
    return NextResponse.json({ success: false, message: "Impossible de vérifier la révision du planning." }, { status: 503 })
  }
}

export async function POST(request: Request) {
  const denied = await requireApiRole(request, ["super_admin", "admin_rh"])
  if (denied) return denied
  const client = requestClient(request)
  if (!client) return NextResponse.json({ success: false, message: "Configuration ou session indisponible." }, { status: 503 })
  let body: unknown
  try { body = await request.json() } catch { return NextResponse.json({ success: false, message: "Fichier JSON invalide." }, { status: 400 }) }
  if (!body || typeof body !== "object" || !("affectations" in body) || !Array.isArray(body.affectations) || body.affectations.length === 0 ||
      !("date" in body) || typeof body.date !== "string" || !("requestId" in body) || typeof body.requestId !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.requestId) ||
      !("expectedRevision" in body) || typeof body.expectedRevision !== "string") {
    return NextResponse.json({ success: false, code: "INVALID_IMPORT", message: "Date, lot, identifiant de reprise et révision obligatoires." }, { status: 400 })
  }
  const requestId = body.requestId.toLowerCase()
  try {
    // One RPC / one database transaction. Never fall back to DELETE + INSERT.
    const { data, error } = await client.rpc("import_planning_atomic_v1", {
      p_date_iso: body.date, p_affectations: body.affectations,
      p_request_id: requestId, p_expected_revision: body.expectedRevision,
    })
    if (error) { const failure = importFailure(error); return NextResponse.json({ success: false, ...failure }, { status: failure.status }) }
    if (!data || data.success !== true || data.requestId !== requestId || data.date !== body.date ||
        !Number.isSafeInteger(data.imported) || data.imported !== body.affectations.length || typeof data.replayed !== "boolean") {
      throw new Error("Import acknowledgement missing")
    }
    return NextResponse.json(data)
  } catch {
    const failure = importFailure({})
    return NextResponse.json({ success: false, ...failure }, { status: failure.status })
  }
}
