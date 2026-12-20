export function todayStr() {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function currentMonthStr() {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  return `${y}-${m}`;
}

export function getMonthRange(monthStr) {
  const target = monthStr || currentMonthStr();
  const [yStr, mStr] = target.split('-');
  const y = Number(yStr);
  const m = Number(mStr);
  const lastDay = new Date(y, m, 0).getDate();
  return {
    month: target,
    start: `${target}-01`,
    end: `${target}-${String(lastDay).padStart(2, '0')}`,
    daysInMonth: lastDay,
  };
}

export function daysUntil(dateStr) {
  if (!dateStr) return null;
  const target = new Date(dateStr + 'T00:00:00');
  if (Number.isNaN(target.getTime())) return null;
  const today = new Date(todayStr() + 'T00:00:00');
  return Math.round((target - today) / (1000 * 60 * 60 * 24));
}

export function round2(val) {
  return Math.round((Number(val) || 0) * 100) / 100;
}

export function groupByDate(rows, dateField = 'date') {
  const map = new Map();
  for (const row of rows) {
    const key = row[dateField] || 'unknown';
    if (!map.has(key)) {
      map.set(key, { date: key, count: 0, totalAmount: 0, items: [] });
    }
    const bucket = map.get(key);
    bucket.count += 1;
    bucket.totalAmount = round2(bucket.totalAmount + Number(row.totalAmount ?? row.amount ?? 0));
    bucket.items.push(row);
  }
  return Array.from(map.values()).sort((a, b) => (a.date < b.date ? 1 : -1));
}

export function normalizePhoneForWhatsApp(mobile) {
  if (!mobile) return '';
  const digits = String(mobile).replace(/\D/g, '');
  if (digits.length === 10) return `91${digits}`;
  return digits;
}

export function buildUpiLink({ upiId, name, amount, note }) {
  const params = new URLSearchParams({
    pa: upiId,
    pn: name,
    cu: 'INR',
  });
  if (amount && Number(amount) > 0) {
    params.set('am', String(round2(amount)));
  }
  if (note) {
    params.set('tn', note.slice(0, 60));
  }
  return `upi://pay?${params.toString()}`;
}

export function safeNumber(val, fallback = 0) {
  const n = Number(val);
  return Number.isFinite(n) ? n : fallback;
}
