export type PagoQr = {
  qrId?: string;
  transactionId?: string;
  paymentDate?: string;
  paymentTime?: string;
  currency?: string;
  amount?: number;
  senderBankCode?: string;
  senderName?: string;
  senderDocumentId?: string;
  senderAccount?: string;
  description?: string;
  branchCode?: string;
};

function texto(valor: unknown): string | undefined {
  if (valor == null) return undefined;
  const limpio = String(valor).trim();
  return limpio.length === 0 ? undefined : limpio;
}

function decimal(valor: unknown): number | undefined {
  if (typeof valor === "number" && Number.isFinite(valor)) return valor;
  if (typeof valor === "string" && valor.trim() !== "") {
    const n = Number(valor);
    return Number.isFinite(n) ? n : undefined;
  }
  return undefined;
}

export function pagoDesde(valor: unknown): PagoQr | null {
  if (Array.isArray(valor)) {
    return valor.length > 0 ? pagoDesde(valor[0]) : null;
  }
  if (!valor || typeof valor !== "object") return null;
  const json = valor as Record<string, unknown>;
  return {
    qrId: texto(json.qrId),
    transactionId: texto(json.transactionId),
    paymentDate: texto(json.paymentDate) ?? texto(json.date),
    paymentTime: texto(json.paymentTime),
    currency: texto(json.currency),
    amount: decimal(json.amount),
    senderBankCode:
      texto(json.senderBankCode) ?? texto(json.originBank) ?? texto(json.bankName),
    senderName: texto(json.senderName) ?? texto(json.originName) ?? texto(json.clientName),
    senderDocumentId: texto(json.senderDocumentId),
    senderAccount: texto(json.senderAccount),
    description: texto(json.description),
    branchCode: texto(json.branchCode),
  };
}

export function statusQrDe(json: Record<string, unknown>): number {
  const valor = json.statusQrCode ?? json.statusQRCode;
  if (typeof valor === "number") return valor;
  const n = Number(valor);
  return Number.isFinite(n) ? n : 0;
}

export function responseCodeDe(json: Record<string, unknown>): number | null {
  if (!("responseCode" in json)) return null;
  const valor = json.responseCode;
  if (typeof valor === "number") return valor;
  const n = Number(valor);
  return Number.isFinite(n) ? n : -1;
}

export function mensajeDe(json: Record<string, unknown>, respaldo: string): string {
  const mensaje = texto(json.message) ?? texto(json.Message);
  return mensaje ?? respaldo;
}
