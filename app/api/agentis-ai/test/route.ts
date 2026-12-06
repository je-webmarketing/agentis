import { NextResponse } from "next/server"

import AgentisAIService from "@/lib/ai/AgentisAIService"
import { requireApiRole } from "@/lib/security/requireApiRole"

export async function GET(request: Request) {
  const denied = await requireApiRole(request, ["super_admin"])
  if (denied) return denied

  try {
    const message =
      await AgentisAIService.testConnection()

    return NextResponse.json({
      success: true,
      message,
    })
  } catch (error) {
    console.error(
      "[AGENTIS AI TEST ERROR]",
      error
    )

    return NextResponse.json(
      {
        success: false,
        error:
          error instanceof Error
            ? error.message
            : "Erreur OpenAI inconnue.",
      },
      {
        status: 500,
      }
    )
  }
}

// Avoid Next.js invoking GET (and OpenAI) for an implicit HEAD request.
export async function HEAD(request: Request) {
  const denied = await requireApiRole(request, ["super_admin"])
  if (denied) return denied
  return new NextResponse(null, { status: 200 })
}
