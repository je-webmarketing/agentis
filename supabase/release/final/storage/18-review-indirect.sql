-- One read-only metadata result. No object bytes, Auth accounts or role passwords.
SELECT encode(sha256(convert_to(inventory::text,'UTF8')),'hex')AS inventory_sha256,inventory
FROM(SELECT private.agentis_storage_security_inventory_v1()AS inventory)s;
