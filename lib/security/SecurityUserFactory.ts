import type {
  ProfileRecord,
} from "@/lib/services/ProfileService"

import { getRolePermissions } from "./RolePermissions"

import type {
  PermissionKey,
  SecurityScope,
  SecurityScopeType,
  SecurityUser,
} from "./types"

export type SecurityProfile = Pick<ProfileRecord,
  "id" | "email" | "nom" | "prenom" | "role" | "actif" | "custom_role_id" |
  "structure_id" | "site_id" | "service_id" | "agent_id">

function buildCustomScope(
  profile: SecurityProfile,
  scopeType: SecurityScopeType
): SecurityScope {
  switch (scopeType) {
    case "global":
      return {
        type: "global",
      }

    case "structure":
      return {
        type: "structure",
        structureIds:
          profile.structure_id != null
            ? [profile.structure_id]
            : [],
      }

    case "site":
      return {
        type: "site",
        siteIds:
          profile.site_id != null
            ? [profile.site_id]
            : [],
      }

    case "service":
      return {
        type: "service",
        serviceIds:
          profile.service_id != null
            ? [profile.service_id]
            : [],
      }

    case "self":
      return {
        type: "self",
        agentId:
          profile.agent_id ?? null,
      }

    default:
      return {
        type: "self",
        agentId: null,
      }
  }
}

function buildDefaultScope(
  profile: SecurityProfile
): SecurityScope {
  switch (profile.role) {
    case "super_admin":
    case "admin_rh":
      return {
        type: "global",
      }

    case "responsable_rh":
  return {
    type: "structure",
    structureIds:
      profile.structure_id != null
        ? [profile.structure_id]
        : [],
  }

    case "responsable_site":
      return {
        type: "site",
        siteIds:
          profile.site_id != null
            ? [profile.site_id]
            : [],
      }

    case "chef_service":
      return {
        type: "service",
        serviceIds:
          profile.service_id != null
            ? [profile.service_id]
            : [],
      }

    case "agent":
      return {
        type: "self",
        agentId:
          profile.agent_id ?? null,
      }

    default:
      return {
        type: "self",
        agentId: null,
      }
  }
}

export function createSecurityUser(
  profile: SecurityProfile,
  customPermissions?: PermissionKey[],
  customScopeType?: SecurityScopeType
): SecurityUser {
  const scope =
    profile.custom_role_id != null && !customScopeType
      ? { type: "self" as const, agentId: null }
      : customScopeType
      ? buildCustomScope(
          profile,
          customScopeType
        )
      : buildDefaultScope(profile)

  const displayName = [
    profile.prenom,
    profile.nom,
  ]
    .filter(Boolean)
    .join(" ")
    .trim()

  return {
    id: profile.id,

    email:
      profile.email,

    displayName:
      displayName ||
      profile.email,

    role:
      profile.role,

    active:
      profile.actif,

    permissions: profile.actif !== true ? [] :
      profile.custom_role_id != null ? (customPermissions ?? []) : getRolePermissions(profile.role),

    scope,
  }
}