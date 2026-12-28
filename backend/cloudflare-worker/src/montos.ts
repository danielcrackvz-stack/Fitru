export function montoParaBaneco(monto: number): number {
  return Math.round(monto * 100) / 100;
}

export function montosIguales(a: number, b: number): boolean {
  return Math.round(a * 100) === Math.round(b * 100);
}

export function montoValido(monto: unknown): monto is number {
  if (typeof monto !== "number" || !Number.isFinite(monto)) return false;
  const redondeado = montoParaBaneco(monto);
  return redondeado >= 1 && redondeado <= 2000;
}
