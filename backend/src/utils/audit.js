import { AuditLog } from '../models/index.js';

export async function logAudit({
  user,
  action,
  entityType,
  entityId = null,
  summary = '',
  oldData = null,
  newData = null,
}) {
  try {
    await AuditLog.create({
      userId: user?.id || user?._id || null,
      userName: user?.name || 'System',
      userRole: user?.role || 'system',
      action,
      entityType,
      entityId: entityId ? String(entityId) : null,
      summary,
      oldData,
      newData,
    });
  } catch (err) {
    console.error('[AuditLog Error]', err.message);
  }
}
