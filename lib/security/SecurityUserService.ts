import { supabase } from "@/lib/supabase"
import { ProfileService } from "@/lib/services/ProfileService"
import { resolveProfilePermissions } from "./resolvePermissions"

export const SecurityUserService = {
  async getCurrent() {
    const profile = await ProfileService.getCurrent()
    if (!profile) return null
    return (await resolveProfilePermissions(supabase, profile)).user
  },
}
export default SecurityUserService
