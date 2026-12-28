import { Hono } from "hono";
import { cors } from "hono/cors";
import { cifrarBaneco } from "./aes";
import {
  appKeyDe,
  bearerDe,
  firmarSesion,
  igualesSeguros,
  leerSesion,
  type SesionSubi,
} from "./auth";
import { ClienteBaneco, ErrorBaneco, type FetchLike } from "./baneco";
import { montoParaBaneco, montosIguales, montoValido } from "./montos";
import { mensajeDe, pagoDesde, statusQrDe, type PagoQr } from "./pago";

type Recarga = {
  qr_id: string;
  transaction_id: string;
  cuenta_id: string;
  monto: number;
  moneda: string;
  estado: number;
  acreditado: number;
  sender_bank_code: string | null;
  sender_name: string | null;
  sender_account: string | null;
  payment_date: string | null;
  payment_time: string | null;
  bank_transaction_id: string | null;
  descripcion: string | null;
  creado_en: string;
  vence_en: string;
  pagado_en: string | null;
  anulado_en: string | null;
};

export type CrearAppOpciones = {
  fetchImpl?: FetchLike;
  ahora?: () => Date;
};

function ahoraIso(ahora: Date): string {
  return ahora.toISOString();
}

function fechaVence(ahora: Date): { dueDate: string; vence: Date } {
  const vence = new Date(ahora.getTime() + 15 * 60 * 1000);
  const yyyy = vence.getUTCFullYear().toString().padStart(4, "0");
  const mm = (vence.getUTCMonth() + 1).toString().padStart(2, "0");
  const dd = vence.getUTCDate().toString().padStart(2, "0");
  return { dueDate: `${yyyy}-${mm}-${dd}`, vence };
}

function transactionIdNuevo(ahora: Date): string {
  const bruto = `SUBI${ahora.getTime()}${crypto.randomUUID().replaceAll("-", "").slice(0, 8)}`;
  return bruto.slice(0, 30);
}

function jsonError(mensaje: string, status: number, extra: Record<string, unknown> = {}) {
  return Response.json({ message: mensaje, ...extra }, { status });
}

async function recargaPorId(db: D1Database, qrId: string): Promise<Recarga | null> {
  return db.prepare("SELECT * FROM recargas_qr WHERE qr_id = ?").bind(qrId).first<Recarga>();
}

async function acreditarPago(
  db: D1Database,
  recarga: Recarga,
  pago: PagoQr,
  ahora: Date,
): Promise<{ recarga: Recarga; acreditadoAhora: boolean }> {
  if (pago.amount == null || !montosIguales(pago.amount, recarga.monto)) {
    throw new ErrorBaneco("El monto pagado no coincide con el QR.", 409);
  }
  if (pago.currency && pago.currency !== recarga.moneda) {
    throw new ErrorBaneco("La moneda pagada no coincide con el QR.", 409);
  }
  const pagadoEn = ahoraIso(ahora);
  const resultado = await db
    .prepare(
      `UPDATE recargas_qr
       SET estado = 1,
           acreditado = 1,
           sender_bank_code = COALESCE(?, sender_bank_code),
           sender_name = COALESCE(?, sender_name),
           sender_account = COALESCE(?, sender_account),
           payment_date = COALESCE(?, payment_date),
           payment_time = COALESCE(?, payment_time),
           bank_transaction_id = COALESCE(?, bank_transaction_id),
           pagado_en = COALESCE(pagado_en, ?)
       WHERE qr_id = ? AND acreditado = 0 AND estado != 9`,
    )
    .bind(
      pago.senderBankCode ?? null,
      pago.senderName ?? null,
      pago.senderAccount ?? null,
      pago.paymentDate ?? null,
      pago.paymentTime ?? null,
      pago.transactionId ?? null,
      pagadoEn,
      recarga.qr_id,
    )
    .run();
  const actual = await recargaPorId(db, recarga.qr_id);
  if (!actual) throw new ErrorBaneco("El QR no está registrado.", 404);
  const cambios = resultado.meta.changes ?? 0;
  return { recarga: actual, acreditadoAhora: cambios > 0 };
}

function cuerpoEstado(recarga: Recarga) {
  return {
    qrId: recarga.qr_id,
    transactionId: recarga.transaction_id,
    statusQrCode: recarga.estado,
    monto: recarga.monto,
    amount: recarga.monto,
    moneda: recarga.moneda,
    banco: recarga.sender_bank_code,
    senderBankCode: recarga.sender_bank_code,
    nombre: recarga.sender_name,
    senderName: recarga.sender_name,
    hora: recarga.payment_time
      ? `${(recarga.payment_date ?? "").split("T")[0]} ${recarga.payment_time}`.trim()
      : recarga.payment_date,
    paymentTime: recarga.payment_time,
    acreditado: recarga.acreditado === 1,
    responseCode: 0,
    message: "",
  };
}

export function crearApp(opciones: CrearAppOpciones = {}) {
  const app = new Hono<{ Bindings: Env; Variables: { sesion: SesionSubi } }>();
  const fetchImpl = opciones.fetchImpl ?? fetch;
  const ahoraFn = opciones.ahora ?? (() => new Date());

  app.use("*", cors());

  app.get("/api/health", (c) =>
    c.json({
      ok: true,
      servicio: "subi-qr-bridge",
      fase: 1,
    }),
  );

  app.post("/api/auth/sesion", async (c) => {
    const clave = appKeyDe(c.req.raw);
    if (!clave || !(await igualesSeguros(clave, c.env.SUBI_APP_KEY))) {
      return jsonError("No autorizado.", 401);
    }
    const cuerpo = (await c.req.json().catch(() => null)) as
      | { cuentaId?: unknown; telefono?: unknown }
      | null;
    const cuentaId = typeof cuerpo?.cuentaId === "string" ? cuerpo.cuentaId.trim() : "";
    if (!cuentaId) return jsonError("Falta cuentaId.", 400);
    const telefono = typeof cuerpo?.telefono === "string" ? cuerpo.telefono.trim() : undefined;
    const ahora = ahoraIso(ahoraFn());
    await c.env.DB.prepare(
      `INSERT INTO cuentas_sesion (cuenta_id, telefono, creado_en, visto_en)
       VALUES (?, ?, ?, ?)
       ON CONFLICT(cuenta_id) DO UPDATE SET
         telefono = COALESCE(excluded.telefono, cuentas_sesion.telefono),
         visto_en = excluded.visto_en`,
    )
      .bind(cuentaId, telefono ?? null, ahora, ahora)
      .run();
    const token = await firmarSesion(c.env.SUBI_SESSION_SECRET, cuentaId, telefono);
    return c.json({ token, expiresIn: 60 * 60 * 12 });
  });

  app.use("/api/qr/*", async (c, next) => {
    if (c.req.path.startsWith("/api/qr/conciliar/")) {
      await next();
      return;
    }
    const token = bearerDe(c.req.raw);
    if (!token) return jsonError("Hace falta una sesión.", 401);
    const sesion = await leerSesion(c.env.SUBI_SESSION_SECRET, token);
    if (!sesion) return jsonError("La sesión venció o no es válida.", 401);
    c.set("sesion", sesion);
    await next();
  });

  app.post("/api/qr/generar", async (c) => {
    const sesion = c.get("sesion");
    const cuerpo = (await c.req.json().catch(() => null)) as
      | { monto?: unknown; descripcion?: unknown; moneda?: unknown; cuentaId?: unknown }
      | null;
    if (!cuerpo || !montoValido(cuerpo.monto)) {
      return jsonError("El monto tiene que estar entre Bs 1,00 y Bs 2.000,00.", 400);
    }
    const monto = montoParaBaneco(cuerpo.monto);
    const moneda = cuerpo.moneda === "USD" ? "USD" : "BOB";
    const descripcion =
      typeof cuerpo.descripcion === "string" && cuerpo.descripcion.trim()
        ? cuerpo.descripcion.trim().slice(0, 100)
        : "Recarga Subí";
    const ahora = ahoraFn();
    const { dueDate, vence } = fechaVence(ahora);
    const transactionId = transactionIdNuevo(ahora);
    const baneco = new ClienteBaneco(c.env, fetchImpl);
    try {
      const accountCredit = await cifrarBaneco(c.env.BANECO_CUENTA_ABONO, c.env.BANECO_AES_KEY);
      const { respuesta, json } = await baneco.pedir("api/qrsimple/generateQR", {
        method: "POST",
        body: JSON.stringify({
          transactionId,
          accountCredit,
          currency: moneda,
          amount: monto,
          description: descripcion,
          dueDate,
          singleUse: true,
          modifyAmount: false,
        }),
      });
      baneco.exigirExito(json, respuesta.status, "El banco no generó el QR.");
      const qrId = typeof json.qrId === "string" ? json.qrId : "";
      if (!qrId) return jsonError(mensajeDe(json, "El banco no generó el QR."), 502);
      await c.env.DB.prepare(
        `INSERT INTO recargas_qr (
           qr_id, transaction_id, cuenta_id, monto, moneda, estado, acreditado,
           descripcion, creado_en, vence_en
         ) VALUES (?, ?, ?, ?, ?, 0, 0, ?, ?, ?)`,
      )
        .bind(
          qrId,
          transactionId,
          sesion.sub,
          monto,
          moneda,
          descripcion,
          ahoraIso(ahora),
          ahoraIso(vence),
        )
        .run();
      console.log(JSON.stringify({ message: "qr generado", qrId, cuentaId: sesion.sub, monto }));
      return c.json({
        qrId,
        qrImage: json.qrImage ?? "",
        transactionId,
        monto,
        vence: ahoraIso(vence),
        responseCode: 0,
        message: "",
      });
    } catch (error) {
      return errorBaneco(error);
    }
  });

  app.get("/api/qr/estado/:qrId", async (c) => {
    const sesion = c.get("sesion");
    const qrId = c.req.param("qrId");
    const recarga = await recargaPorId(c.env.DB, qrId);
    if (!recarga || recarga.cuenta_id !== sesion.sub) {
      return jsonError("El QR no pertenece a esta cuenta.", 404);
    }
    if (recarga.estado === 1 || recarga.estado === 9) {
      return c.json(cuerpoEstado(recarga));
    }
    const baneco = new ClienteBaneco(c.env, fetchImpl);
    try {
      const { respuesta, json } = await baneco.pedir(`api/qrsimple/v2/statusQR/${qrId}`, {
        method: "GET",
      });
      baneco.exigirExito(json, respuesta.status, "No se pudo consultar el QR.");
      const status = statusQrDe(json);
      if (status === 9) {
        await c.env.DB.prepare(
          `UPDATE recargas_qr SET estado = 9, anulado_en = COALESCE(anulado_en, ?)
           WHERE qr_id = ? AND estado = 0`,
        )
          .bind(ahoraIso(ahoraFn()), qrId)
          .run();
        const actual = await recargaPorId(c.env.DB, qrId);
        return c.json(cuerpoEstado(actual ?? recarga));
      }
      if (status === 1) {
        const pago = pagoDesde(json.payment);
        if (!pago) return jsonError("El banco marcó el QR pagado sin detalle.", 502);
        const { recarga: actual } = await acreditarPago(c.env.DB, recarga, pago, ahoraFn());
        return c.json(cuerpoEstado(actual));
      }
      return c.json(cuerpoEstado(recarga));
    } catch (error) {
      return errorBaneco(error);
    }
  });

  app.delete("/api/qr/cancelar/:qrId", async (c) => {
    const sesion = c.get("sesion");
    const qrId = c.req.param("qrId");
    const recarga = await recargaPorId(c.env.DB, qrId);
    if (!recarga || recarga.cuenta_id !== sesion.sub) {
      return jsonError("El QR no pertenece a esta cuenta.", 404);
    }
    if (recarga.estado === 1) return jsonError("El QR ya está pagado.", 409);
    if (recarga.estado === 9) return c.json({ ok: true, statusQrCode: 9, responseCode: 0, message: "" });
    const baneco = new ClienteBaneco(c.env, fetchImpl);
    try {
      const { respuesta, json } = await baneco.pedir("api/qrsimple/cancelQR", {
        method: "DELETE",
        body: JSON.stringify({ qrId }),
      });
      baneco.exigirExito(json, respuesta.status, "No se pudo anular el QR.");
      await c.env.DB.prepare(
        `UPDATE recargas_qr SET estado = 9, anulado_en = ?
         WHERE qr_id = ? AND estado = 0 AND acreditado = 0`,
      )
        .bind(ahoraIso(ahoraFn()), qrId)
        .run();
      return c.json({ ok: true, statusQrCode: 9, responseCode: 0, message: "" });
    } catch (error) {
      return errorBaneco(error);
    }
  });

  app.post("/api/qrsimple/notifyPaymentQR", async (c) => {
    const cuerpo = (await c.req.json().catch(() => null)) as { payment?: unknown } | null;
    const pago = pagoDesde(cuerpo?.payment);
    if (!pago?.qrId) {
      return c.json({ responseCode: 1, message: "Falta el pago o el qrId." }, 400);
    }
    const recarga = await recargaPorId(c.env.DB, pago.qrId);
    if (!recarga) {
      return c.json({ responseCode: 1, message: "El QR no está registrado." }, 404);
    }
    if (recarga.estado === 9) {
      return c.json({ responseCode: 1, message: "El QR está anulado." }, 409);
    }
    try {
      await acreditarPago(c.env.DB, recarga, pago, ahoraFn());
      console.log(JSON.stringify({ message: "webhook pago", qrId: pago.qrId }));
      return c.json({ responseCode: 0, message: "" });
    } catch (error) {
      const mensaje = error instanceof Error ? error.message : "No se pudo registrar el pago.";
      console.error(JSON.stringify({ message: "webhook rechazado", error: mensaje, qrId: pago.qrId }));
      return c.json({ responseCode: 1, message: mensaje }, 409);
    }
  });

  app.get("/api/qr/conciliar/:fecha", async (c) => {
    const token = bearerDe(c.req.raw);
    if (!token || !(await igualesSeguros(token, c.env.ADMIN_TOKEN))) {
      return jsonError("No autorizado.", 401);
    }
    const fecha = c.req.param("fecha");
    if (!/^\d{8}$/.test(fecha)) {
      return jsonError("La fecha tiene que ser yyyyMMdd.", 400);
    }
    const baneco = new ClienteBaneco(c.env, fetchImpl);
    try {
      const { respuesta, json } = await baneco.pedir(`api/qrsimple/v2/paidQR/${fecha}`, {
        method: "GET",
      });
      baneco.exigirExito(json, respuesta.status, "No se pudo conciliar.");
      const lista = Array.isArray(json.paymentList) ? json.paymentList : [];
      const pagosBanco = lista
        .map((item) => pagoDesde(item))
        .filter((item): item is PagoQr => item != null && !!item.qrId);
      const yyyy = fecha.slice(0, 4);
      const mm = fecha.slice(4, 6);
      const dd = fecha.slice(6, 8);
      const dia = `${yyyy}-${mm}-${dd}`;
      const locales = await c.env.DB.prepare(
        `SELECT * FROM recargas_qr
         WHERE creado_en LIKE ? OR pagado_en LIKE ? OR payment_date LIKE ?`,
      )
        .bind(`${dia}%`, `${dia}%`, `${dia}%`)
        .all<Recarga>();
      const porId = new Map((locales.results ?? []).map((fila) => [fila.qr_id, fila]));
      const coinciden: string[] = [];
      const montoDistinto: Array<{ qrId: string; banco: number | undefined; local: number }> = [];
      const soloBanco: string[] = [];
      const acreditadosAhora: string[] = [];
      for (const pago of pagosBanco) {
        const qrId = pago.qrId!;
        const local = porId.get(qrId) ?? (await recargaPorId(c.env.DB, qrId));
        if (!local) {
          soloBanco.push(qrId);
          continue;
        }
        if (pago.amount != null && !montosIguales(pago.amount, local.monto)) {
          montoDistinto.push({ qrId, banco: pago.amount, local: local.monto });
          continue;
        }
        coinciden.push(qrId);
        if (local.acreditado === 0 && local.estado !== 9) {
          const resultado = await acreditarPago(c.env.DB, local, pago, ahoraFn());
          if (resultado.acreditadoAhora) acreditadosAhora.push(qrId);
        }
      }
      const idsBanco = new Set(pagosBanco.map((p) => p.qrId));
      const soloLocal = (locales.results ?? [])
        .filter((fila) => fila.estado === 1 && !idsBanco.has(fila.qr_id))
        .map((fila) => fila.qr_id);
      return c.json({
        fecha,
        coinciden,
        acreditadosAhora,
        montoDistinto,
        soloBanco,
        soloLocal,
        responseCode: 0,
        message: "",
      });
    } catch (error) {
      return errorBaneco(error);
    }
  });

  app.notFound(() => jsonError("No encontrado.", 404));
  app.onError((error) => {
    console.error(JSON.stringify({ message: "error no controlado", error: error.message }));
    return jsonError("Error interno.", 500);
  });

  return app;
}

function errorBaneco(error: unknown): Response {
  if (error instanceof ErrorBaneco) {
    const status = error.codigoHttp && error.codigoHttp >= 400 ? error.codigoHttp : 502;
    return jsonError(error.message, status, {
      responseCode: error.responseCode ?? 1,
    });
  }
  const mensaje = error instanceof Error ? error.message : "Error interno.";
  console.error(JSON.stringify({ message: "fallo baneco", error: mensaje }));
  return jsonError(mensaje, 500);
}
