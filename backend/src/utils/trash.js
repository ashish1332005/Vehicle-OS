import {
  TrashItem,
  RentEntry,
  Expense,
  Vehicle,
  Party,
  Driver,
  Payment,
  CreditPart,
  TimerSession,
  ServiceLog,
  CashHandover,
  DriverAdvance,
  Supplier,
  SupplierPayment,
} from '../models/index.js';

export const TRASH_MODELS = {
  rent: RentEntry,
  expense: Expense,
  vehicle: Vehicle,
  party: Party,
  driver: Driver,
  driver_advance: DriverAdvance,
  payment: Payment,
  credit_part: CreditPart,
  timer: TimerSession,
  service: ServiceLog,
  cash_handover: CashHandover,
  supplier: Supplier,
  supplier_payment: SupplierPayment,
};

export async function moveToTrash({ entityType, doc, title, subtitle, amount, date, user }) {
  const raw = typeof doc.toObject === 'function' ? doc.toObject({ depopulate: true }) : { ...doc };
  const originalId = String(raw._id || raw.id);
  delete raw.id;

  const trashDoc = await TrashItem.create({
    entityType,
    originalId,
    title: title || `${entityType} #${originalId.slice(-5)}`,
    subtitle: subtitle || undefined,
    amount: amount != null ? Number(amount) : undefined,
    date: date || raw.date || undefined,
    data: raw,
    deletedBy: user?.id || undefined,
    deletedByName: user?.name || 'Admin',
    deletedByRole: user?.role || 'owner',
  });
  return trashDoc;
}
