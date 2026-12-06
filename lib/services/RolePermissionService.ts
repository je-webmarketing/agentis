import { supabase } from "@/lib/supabase"
import type { PermissionKey } from "@/lib/security/types"

export type RolePermissionRecord = {
  id: number
  role_id: number
  permission_key: PermissionKey
  created_at: string
}

export const RolePermissionService = {
  async listByRole(
    roleId: number
  ): Promise<PermissionKey[]> {
    const { data, error } = await supabase
      .from("security_role_permissions")
      .select("permission_key")
      .eq("role_id", roleId)
      .order("permission_key")

    if (error) {
      throw error
    }

    return (data || []).map(
      (row) =>
        row.permission_key as PermissionKey
    )
  },

  async replaceForRole(roleId: number, permissions: PermissionKey[], expected?: PermissionKey[]) {
    if(!expected)throw new Error("Permissions initiales non vérifiables : rechargez le rôle.")
    const {data:{user},error:authError}=await supabase.auth.getUser()
    if(authError || !user)throw new Error("Authentification requise.")
    const {data,error}=await supabase.rpc("agentis_replace_role_permissions_v1",{p_role_id:roleId,p_permissions:permissions,p_expected:expected})
    if(error)throw new Error(error.message)
    if(data?.version!==1 || data?.complete!==true || data?.user_id!==user.id || data?.role_id!==String(roleId)
      || !Array.isArray(data.permissions) || [...new Set(permissions)].sort().join("|")!==[...data.permissions].sort().join("|"))throw new Error("Permissions non confirmées ; rechargez avant nouvelle tentative.")
    return true
  },
}
export default RolePermissionService
