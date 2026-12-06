export const handler = async () => ({
  statusCode: 503,
  headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'retry-after': '600',
    'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'", 'x-content-type-options': 'nosniff' },
  body: '<!doctype html><html lang="fr"><meta charset="utf-8"><title>Agentis — Maintenance</title><body style="font-family:Arial;color:#0f172a;background:#fff;padding:48px"><h1>Agentis</h1><p>Une maintenance est en cours. Veuillez réessayer ultérieurement.</p></body></html>',
})
