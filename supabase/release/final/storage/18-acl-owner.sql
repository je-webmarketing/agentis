-- RETIRED for Supabase-managed Storage. Kept only to fail safely for old references.
DO $$BEGIN RAISE EXCEPTION 'No native ACL mutation in platform_managed_rls strategy. Follow DASHBOARD.md and the RLS review/verification scripts';END $$;
