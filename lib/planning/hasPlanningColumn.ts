// Column lists must be those actually rendered, not every configured column.
// Do not infer a business slot from the time interval.
export function hasPlanningColumn(
  row: { service: string | null; service_id?: string | number | null; isVacancy: boolean },
  slotKeys: readonly string[],
  serviceIds: readonly (string | number)[],
): boolean {
  return (row.service !== null && slotKeys.includes(row.service)) ||
    (!row.isVacancy && row.service_id != null && serviceIds.some(id => String(id) === String(row.service_id)))
}
